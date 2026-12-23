// Works out what a film does to colours, from photos exported without it and
// with it at its strongest, and writes it as a .cube file for the app.
//
//     swiftc -O Films/match.swift -o /tmp/match
//     /tmp/match chart Films/chart.png
//     /tmp/match film KP1 before.heic after.heic [chart.png chart-after.heic …] > KP1.cube
//
// The pictures of a pair must be the same size, and the film's own grain off.
// A film is only known for the colours in the pictures; beyond them it's
// carried on from its nearest ones, which is a guess. That's what the chart is
// for: it has all of them.
import CoreGraphics
import Foundation
import ImageIO

typealias Colour = SIMD3<Double>

/// Steps of red, green and blue in the file. Twice as many come no closer.
let side = 17
/// How far a colour may be from its neighbours, in levels, for its square of
/// 4 by 4 pixels to count: at an edge the two pictures don't line up well enough.
let flat = 5.0
/// How stiff the film is, and how much it would rather be plain. Both only
/// matter where there are no colours to go by.
let bend = 0.01, pull = 0.001

struct Sample { var before: Colour, after: Colour, weight: Double }

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

// MARK: Pictures

struct Picture {
    var width: Int, height: Int, bytes: [UInt8]

    /// In sRGB, which is what Snapseed works in.
    init(_ path: String) {
        guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fail("\(path) isn't a picture.") }
        (width, height) = (image.width, image.height)
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
}

/// One for each colour there is, whatever part of the picture it fills.
func samples(_ before: Picture, _ after: Picture) -> [Sample] {
    var cells: [Int: Sample] = [:]
    before.bytes.withUnsafeBufferPointer { p in
        after.bytes.withUnsafeBufferPointer { q in
            for top in stride(from: 0, to: before.height - 3, by: 4) {
                for left in stride(from: 0, to: before.width - 3, by: 4) {
                    var a = Colour.zero, squares = Colour.zero, b = Colour.zero
                    for y in top..<(top + 4) {
                        for x in left..<(left + 4) {
                            let k = (y * before.width + x) * 4, v = Colour(Double(p[k]), Double(p[k + 1]), Double(p[k + 2]))
                            a += v
                            squares += v * v
                            b += Colour(Double(q[k]), Double(q[k + 1]), Double(q[k + 2]))
                        }
                    }
                    a /= 16
                    b /= 16
                    guard (squares / 16 - a * a).max() <= flat * flat else { continue }
                    let key = Int(a.x / 5) << 16 | Int(a.y / 5) << 8 | Int(a.z / 5)
                    var cell = cells[key] ?? Sample(before: .zero, after: .zero, weight: 0)
                    cell.before += a
                    cell.after += b
                    cell.weight += 1
                    cells[key] = cell
                }
            }
        }
    }
    return cells.keys.sorted().compactMap { cells[$0] }.filter { $0.weight >= 3 }
        .map { Sample(before: $0.before / $0.weight / 255, after: $0.after / $0.weight / 255, weight: min($0.weight, 60).squareRoot()) }
}

// MARK: Fitting

/// Every colour mixed the same way: what's left once a film has no curves.
func plain(_ samples: [Sample]) -> (Colour) -> Colour {
    func terms(_ c: Colour) -> [Double] { [1, c.x, c.y, c.z] }
    var rows = [[Double]](repeating: [Double](repeating: 0, count: 7), count: 4)
    for sample in samples {
        let t = terms(sample.before)
        for i in 0..<4 {
            for j in 0..<4 { rows[i][j] += sample.weight * t[i] * t[j] }
            for c in 0..<3 { rows[i][4 + c] += sample.weight * t[i] * sample.after[c] }
        }
    }
    for i in 0..<4 {
        rows.swapAt(i, (i..<4).max { abs(rows[$0][i]) < abs(rows[$1][i]) }!)
        let lead = rows[i][i]
        for j in 0..<7 { rows[i][j] /= lead }
        for k in 0..<4 where k != i {
            let part = rows[k][i]
            for j in 0..<7 { rows[k][j] -= part * rows[i][j] }
        }
    }
    return { c in zip(terms(c), rows).reduce(.zero) { $0 + Colour($1.1[4], $1.1[5], $1.1[6]) * $1.0 } }
}

let count = side * side * side
func colour(at index: Int) -> Colour { Colour(Double(index % side), Double(index / side % side), Double(index / side / side)) / Double(side - 1) }

/// The eight steps around a colour, and how much of each it is.
func corners(_ c: Colour) -> [(index: Int, part: Double)] {
    let p = c.clamped(lowerBound: .zero, upperBound: .one) * Double(side - 1)
    let low = p.rounded(.down).clamped(lowerBound: .zero, upperBound: Colour(repeating: Double(side - 2))), f = p - low
    return (0..<8).map { k in
        let (a, b, c) = (k & 1, k >> 1 & 1, k >> 2)
        let part = (a == 1 ? f.x : 1 - f.x) * (b == 1 ? f.y : 1 - f.y) * (c == 1 ? f.z : 1 - f.z)
        return (Int(low.x) + a + side * (Int(low.y) + b + side * (Int(low.z) + c)), part)
    }
}

func look(up c: Colour, in cube: [Colour]) -> Colour { corners(c).reduce(.zero) { $0 + cube[$1.index] * $1.part } }

/// The plain film, and over it the smoothest cube that makes up for what it
/// misses, by conjugate gradients.
func fit(_ samples: [Sample]) -> [Colour] {
    let base = plain(samples), places = samples.map { corners($0.before) }
    let each = samples.reduce(0) { $0 + $1.weight } / Double(count), bend = bend * each, pull = pull * each
    let steps = [1, side, side * side]

    func apply(_ cube: [Colour]) -> [Colour] {
        var out = cube.map { $0 * pull }
        for (sample, place) in zip(samples, places) {
            let seen = place.reduce(Colour.zero) { $0 + cube[$1.index] * $1.part } * sample.weight
            for (index, part) in place { out[index] += seen * part }
        }
        for step in steps {
            for i in 0..<count where (1..<(side - 1)).contains(i / step % side) {
                let curve = (cube[i - step] - 2 * cube[i] + cube[i + step]) * bend
                out[i - step] += curve
                out[i] -= 2 * curve
                out[i + step] += curve
            }
        }
        for (a, b) in [(steps[0], steps[1]), (steps[1], steps[2]), (steps[0], steps[2])] {
            for i in 0..<count where i / a % side < side - 1 && i / b % side < side - 1 {
                let twist = (cube[i] - cube[i + a] - cube[i + b] + cube[i + a + b]) * bend * 2
                out[i] += twist
                out[i + a] -= twist
                out[i + b] -= twist
                out[i + a + b] += twist
            }
        }
        return out
    }
    func dot(_ a: [Colour], _ b: [Colour]) -> Colour { zip(a, b).reduce(.zero) { $0 + $1.0 * $1.1 } }
    func over(_ a: Colour, _ b: Colour) -> Colour { a / pointwiseMax(b, Colour(repeating: 1e-300)) }

    var cube = [Colour](repeating: .zero, count: count), left = cube
    for (sample, place) in zip(samples, places) {
        let missed = (sample.after - base(sample.before)) * sample.weight
        for (index, part) in place { left[index] += missed * part }
    }
    var way = left, size = dot(left, left)
    let start = size.sum()
    for _ in 0..<800 where size.sum() > start * 1e-12 {
        let moved = apply(way), length = over(size, dot(way, moved))
        for i in 0..<count {
            cube[i] += way[i] * length
            left[i] -= moved[i] * length
        }
        let next = dot(left, left), keep = over(next, size)
        for i in 0..<count { way[i] = left[i] + way[i] * keep }
        size = next
    }
    return cube.indices.map { (base(colour(at: $0)) + cube[$0]).clamped(lowerBound: .zero, upperBound: .one) }
}

/// In levels of 255.
func distance(_ samples: [Sample], _ film: (Colour) -> Colour) -> Double {
    let sum = samples.reduce(0) { let d = (film($1.before) - $1.after) * 255; return $0 + (d * d).sum() / 3 * $1.weight }
    return (sum / samples.reduce(0) { $0 + $1.weight }).squareRoot()
}

// MARK: Chart

/// Every step of the cube as a square of its own, on a picture the size of a
/// phone's. Neighbours are near in colour, so compression has little to do.
func chart(to path: String) {
    let square = 48, columns = 84, width = square * columns, height = 3024
    var bytes = [UInt8](repeating: 128, count: width * height * 4)
    for index in 0..<count {
        // There and back, row by row.
        let blue = index / side / side, g = index / side % side, green = blue % 2 == 0 ? g : side - 1 - g
        let r = index % side, red = (blue * side + g) % 2 == 0 ? r : side - 1 - r
        let row = index / columns, column = row % 2 == 0 ? index % columns : columns - 1 - index % columns
        let level = [red, green, blue].map { UInt8((Double($0) * 255 / Double(side - 1)).rounded()) }
        for y in (row * square)..<((row + 1) * square) {
            for x in (column * square)..<((column + 1) * square) { for c in 0..<3 { bytes[(y * width + x) * 4 + c] = level[c] } }
        }
    }
    let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    guard let file = CGImageDestinationCreateWithURL(URL(filePath: path) as CFURL, "public.png" as CFString, 1, nil) else { fail("Can't write \(path).") }
    CGImageDestinationAddImage(file, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(file) else { fail("Can't write \(path).") }
}

// MARK: Asking

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "chart" where arguments.count == 2:
    chart(to: arguments[1])
case "film" where arguments.count >= 4 && arguments.count % 2 == 0:
    let pictures = arguments.dropFirst(2).map(Picture.init)
    let all = stride(from: 0, to: pictures.count, by: 2).flatMap { i in
        guard (pictures[i].width, pictures[i].height) == (pictures[i + 1].width, pictures[i + 1].height) else { fail("\(arguments[i + 2]) and \(arguments[i + 3]) aren't the same size.") }
        return samples(pictures[i], pictures[i + 1])
    }
    let cube = fit(all)
    // One colour in five is kept aside, to see how well the others tell it.
    let told = fit(all.enumerated().filter { $0.offset % 5 != 0 }.map(\.element)), aside = all.enumerated().filter { $0.offset % 5 == 0 }.map(\.element)
    let report = [distance(all) { $0 }, distance(all) { look(up: $0, in: cube) }, distance(aside) { look(up: $0, in: told) }].map { String(format: "%.2f", $0) }
    FileHandle.standardError.write(Data("\(arguments[1]): \(all.count) colours, \(report[0]) levels from the original; off by \(report[1]), by \(report[2]) for colours it wasn't shown\n".utf8))
    print("TITLE \"\(arguments[1])\"\nLUT_3D_SIZE \(side)")
    for c in cube { print([c.x, c.y, c.z].map { String(format: "%.4f", $0) }.joined(separator: " ")) }
default:
    fail("match chart <png>, or match film <name> <before> <after> …")
}
