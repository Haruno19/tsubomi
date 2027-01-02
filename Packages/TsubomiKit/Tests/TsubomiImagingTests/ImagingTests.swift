import CoreImage
import Foundation
import ImageIO
import Testing
import TsubomiCore
@testable import TsubomiImaging

struct ImagingTests {
    private let corners = [(0.25, 0.25), (0.75, 0.25), (0.75, 0.75), (0.25, 0.75)]

    private func photo(_ name: String = "a.png", _ width: Int = 600, _ height: Int = 400, orientation: Int = 1) throws -> Photo {
        try Photo(url: Samples.write(Samples.quarters(width, height), name, orientation: orientation, in: Samples.folder()))
    }

    private func print(_ photo: Photo, _ layers: [Layer], _ change: (inout Darkroom.Request) -> Void = { _ in }) async throws -> Pixels {
        var request = Darkroom.Request(Edits(layers))
        change(&request)
        return Pixels(try await Darkroom().print(photo, request).image)
    }

    @Test func withNoEditsNothingChanges() async throws {
        let photo = try photo(), before = try Pixels(photo.url), after = try await print(photo, [])
        #expect(after.width == 600 && after.height == 400)
        for (x, y) in corners { #expect(Pixels.far(before[x, y], after[x, y]) <= 1) }
    }

    /// Every tool, open and not touched yet.
    @Test(arguments: Tool.allCases) func atRestAToolDoesNothing(_ tool: Tool) async throws {
        let photo = try photo(), before = try Pixels(photo.url), after = try await print(photo, [Layer(tool)])
        for (x, y) in corners { #expect(Pixels.far(before[x, y], after[x, y]) <= 1, "\(tool)") }
    }

    /// Every dial that does something by itself, at both ends: it changes
    /// the picture, and leaves no hole in it.
    @Test func everyDialDoesSomething() async throws {
        let photo = try photo()
        for tool in [Tool.adjust, .details, .film, .vignette, .crop] {
            for case .dial(let dial) in tool.items where ![.strength, .grainSize, .grainTexture, .vignetteSize].contains(dial) {
                for value in [dial.range.lowerBound, dial.range.upperBound] where value != dial.rest {
                    let after = try await print(photo, [Layer(tool, [dial: value])]), before = try Pixels(photo.url)
                    var changed = 0
                    for x in stride(from: 0.02, to: 1, by: 0.016) { for y in stride(from: 0.02, to: 1, by: 0.024) where Pixels.far(before[x, y], after[x, y]) > 2 { changed += 1 } }
                    #expect(changed > 10, "\(dial) at \(value)")
                }
            }
        }
    }

    /// A color beyond sRGB has less than nothing of the others. Contrast leaves
    /// that as it is, or the most vivid colors would be the ones it dulls.
    @Test func contrastKeepsVividColors() throws {
        let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, context = CIContext(options: [.workingFormat: CIFormat.RGBAf])
        func light(_ image: CIImage) -> [Float] {
            var pixel = [Float](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 32, y: 32, width: 1, height: 1), format: .RGBAf, colorSpace: space)
            return pixel
        }
        // Display P3's own green.
        let green = CIImage(color: CIColor(red: 0, green: 0.8, blue: 0, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!)!).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64)), before = light(green)
        #expect(before[0] < -0.1 && before[2] < -0.03)
        for contrast in [30.0, 100] {
            let after = light(Kernels.shared.apply(Layer(.adjust, [.contrast: contrast]), to: green))
            #expect(abs(after[0] - before[0]) < 0.002 && abs(after[2] - before[2]) < 0.002, "\(contrast): \(before) \(after)")
            #expect(after[1] > before[1] + 0.02)
        }
    }

    /// Greys, and what a curve through these points makes of them.
    @Test func aCurveSaysHowLight() async throws {
        let greys = [13, 64, 128, 191, 242], photo = try Photo(url: Samples.write(Samples.stripes(greys.map { [$0, $0, $0] }), "greys.png", in: Samples.folder()))
        for points in [[(0, 0), (0.5, 0.7), (1, 1)], [(0, 0.15), (1, 0.85)], [(0, 1), (1, 0)], [(0.2, 0), (0.45, 0.3), (0.8, 1)]] {
            var layer = Layer(.curves)
            layer[.all] = try #require(Curve(points.map { CGPoint(x: $0.0, y: $0.1) }))
            let after = try await print(photo, [layer])
            for (index, grey) in greys.enumerated() {
                let wanted = Int((layer[.all].value(at: Double(grey) / 255) * 255).rounded()), there = after[(Double(index) + 0.5) / 5, 0.5]
                #expect(Pixels.far(there, [wanted, wanted, wanted]) <= 2, "\(grey) through \(points): \(there) and not \(wanted)")
            }
        }
    }

    /// Each color's own curve changes only that color, by as much as it says,
    /// and the one for all goes over what they made.
    @Test func aColorsCurveIsOnlyIts() async throws {
        let colors = [[60, 120, 200], [128, 128, 128], [220, 90, 30]], photo = try Photo(url: Samples.write(Samples.stripes(colors), "colors.png", in: Samples.folder()))
        var layer = Layer(.curves)
        layer[.red] = Curve([CGPoint(x: 0, y: 0.1), CGPoint(x: 0.5, y: 0.65), CGPoint(x: 1, y: 1)])!
        layer[.blue] = Curve([CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0.7)])!
        func check(_ after: Pixels, _ all: Curve) {
            for (index, color) in colors.enumerated() {
                let wanted = zip([Curve.Channel.red, .green, .blue], color).map { Int((all.value(at: layer[$0].value(at: Double($1) / 255)) * 255).rounded()) }, there = after[(Double(index) + 0.5) / 3, 0.5]
                #expect(Pixels.far(there, wanted) <= 2, "\(color): \(there) and not \(wanted)")
            }
        }
        check(try await print(photo, [layer]), Curve())
        layer[.all] = Curve([CGPoint(x: 0, y: 0.05), CGPoint(x: 0.4, y: 0.3), CGPoint(x: 1, y: 0.95)])!
        check(try await print(photo, [layer]), layer[.all])
    }

    /// It makes a color lighter or darker without making it another one: red,
    /// green and blue stay as far from each other as they were.
    @Test func theLuminancesCurveKeepsColors() async throws {
        let colors = [[60, 120, 200], [128, 128, 128], [170, 90, 60], [250, 30, 40], [6, 6, 40]], photo = try Photo(url: Samples.write(Samples.stripes(colors), "colors.png", in: Samples.folder()))
        func luma(_ color: [Int]) -> Double { (0.2126 * Double(color[0]) + 0.7152 * Double(color[1]) + 0.0722 * Double(color[2])) / 255 }
        var layer = Layer(.curves)
        layer[.luminance] = Curve([CGPoint(x: 0, y: 0), CGPoint(x: 0.45, y: 0.57), CGPoint(x: 1, y: 1)])!
        let lighter = try await print(photo, [layer])
        for (index, color) in colors.enumerated() {
            let there = lighter[(Double(index) + 0.5) / 5, 0.5], next = layer[.luminance].value(at: luma(color))
            #expect(abs(luma(there) - next) <= 2.0 / 255, "\(color): \(there)")
            // The vivid red has no room above it, so it's less red instead.
            if index != 3 { #expect(Pixels.far(there, color.map { Int((Double($0) + (next - luma(color)) * 255).rounded()) }) <= 2, "\(color): \(there)") }
        }
        layer[.luminance] = Curve([CGPoint(x: 0.1, y: 0), CGPoint(x: 1, y: 1)])!
        let darker = try await print(photo, [layer])
        #expect(Pixels.far(darker[0.9, 0.5], [0, 0, 0]) <= 1, "what's too dark is black, and not blue")
    }

    private func far(_ tone: Darkroom.Tone?, _ color: [Int]) -> Double {
        guard let tone else { return .infinity }
        let c = color.map { Double($0) / 255 }, wanted = [Curve.Channel.red: c[0], .green: c[1], .blue: c[2], .luminance: 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]]
        return wanted.map { abs(tone[$0] - $1) }.max()!
    }

    /// Flat colors, read wherever the crop, a turn and the frame leave them.
    @Test func aToneIsReadWhereItsSeen() async throws {
        let colors = [[60, 120, 200], [128, 128, 128], [220, 90, 30]], photo = try Photo(url: Samples.write(Samples.stripes(colors), "colors.png", in: Samples.folder())), darkroom = Darkroom()
        var curves = Layer(.curves), turned = Layer(.crop), cut = Layer(.crop)
        curves[.all] = Curve([CGPoint(x: 0, y: 0.3), CGPoint(x: 1, y: 0.6)])!
        turned.crop.turn(clockwise: true)
        cut.crop.rect = CGRect(x: 1 / 3.0, y: 0, width: 2 / 3.0, height: 1)
        func read(_ layers: [Layer], _ x: Double, _ y: Double) async throws -> Darkroom.Tone? { try await darkroom.tone(of: photo, Edits([curves] + layers), under: curves.id, at: CGPoint(x: x, y: y)) }
        for (index, color) in colors.enumerated() {
            let along = (Double(index) + 0.5) / 3
            #expect(far(try await read([], along, 0.5), color) < 0.006)
            // With the clock, the left goes to the top.
            #expect(far(try await read([turned], 0.5, along), color) < 0.006)
            // A tenth of the long side all around: 30 pixels of 360 by 160.
            #expect(far(try await read([Layer(.frame, [.width: 40], choice: 1)], (30 + along * 300) / 360, 0.5), color) < 0.006)
        }
        for (x, index) in [(0.25, 1), (0.75, 2)] { #expect(far(try await read([cut], x, 0.5), colors[index]) < 0.006) }
        // What was cut away goes on under the frame, and isn't read there.
        let frame = Layer(.frame, [.width: 40], choice: 2)
        for (x, y) in [(0.03, 0.5), (0.5, 0.05), (0.97, 0.5), (0.5, 0.95)] { #expect(try await read([cut, frame], x, y) == nil) }
        for (x, y) in [(-0.1, 0.5), (1.1, 0.5), (0.5, 1.2)] { #expect(try await read([], x, y) == nil) }
    }

    /// The layers below are in it, and neither the curve itself nor those above.
    @Test func aToneIsWhatTheCurveIsGiven() async throws {
        let photo = try Photo(url: Samples.write(Samples.stripes([[90, 110, 130]]), "flat.png", in: Samples.folder())), darkroom = Darkroom(), middle = CGPoint(x: 0.5, y: 0.5)
        var below = Layer(.curves), curves = Layer(.curves)
        below[.all] = Curve([CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0.8), CGPoint(x: 1, y: 1)])!
        curves[.red] = Curve([CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0)])!
        let above = [Layer(.adjust, [.brightness: 70]), Layer(.vignette, [.vignette: -100, .vignetteSize: 0])]
        #expect(far(try await darkroom.tone(of: photo, Edits([curves] + above), under: curves.id, at: middle), [90, 110, 130]) < 0.006)
        let changed = [90, 110, 130].map { Int((below[.all].value(at: Double($0) / 255) * 255).rounded()) }
        #expect(far(try await darkroom.tone(of: photo, Edits([below, curves] + above), under: curves.id, at: middle), changed) < 0.008)
        below.isHidden = true
        #expect(far(try await darkroom.tone(of: photo, Edits([below, curves]), under: curves.id, at: middle), [90, 110, 130]) < 0.006)
    }

    /// Every pixel as far from the next as strong grain would have it.
    @Test func aToneDoesntJumpWithNoise() async throws {
        let canvas = CGContext(data: nil, width: 1200, height: 800, bitsPerComponent: 8, bytesPerRow: 1200, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        let bytes = canvas.data!.assumingMemoryBound(to: UInt8.self)
        var random = SystemRandomNumberGenerator()
        for index in 0..<(1200 * 800) { bytes[index] = UInt8.random(in: 88...168, using: &random) }
        let photo = try Photo(url: Samples.write(canvas.makeImage()!, "noise.png", in: Samples.folder())), curves = Layer(.curves), darkroom = Darkroom()
        var levels: [Double] = []
        for step in 0..<60 { levels.append(try #require(try await darkroom.tone(of: photo, Edits([curves]), under: curves.id, at: CGPoint(x: 0.1 + Double(step) * 0.013, y: 0.5)))[.luminance]) }
        // Of the 0.31 there are between one pixel and another.
        #expect(levels.max()! - levels.min()! < 0.12, "\(levels.min()!) to \(levels.max()!)")
    }

    /// A hill for every stripe, as high as the stripe is wide, where its tone is
    /// on the curve's line: only of the layers below.
    @Test func aHistogramCountsTones() async throws {
        let greys = [[51, 51, 51], [51, 51, 51], [153, 153, 153], [204, 102, 153]], photo = try Photo(url: Samples.write(Samples.stripes(greys), "greys.png", in: Samples.folder())), darkroom = Darkroom()
        var below = Layer(.curves), curves = Layer(.curves)
        curves[.all] = Curve([CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0)])!
        let above = Layer(.adjust, [.brightness: 60])
        func hills(_ layers: [Layer], _ channel: Curve.Channel) async throws -> [[Int: Double]] {
            try await darkroom.histogram(of: photo, Edits(layers), under: curves.id).heights(for: channel).map { _, heights in
                #expect(heights.count == 128)
                // By tone, of 255. Between two stripes a few pixels are of neither.
                return Dictionary(uniqueKeysWithValues: heights.enumerated().filter { $1 > 0.05 }.map { ($0 * 2, $1) })
            }
        }
        func check(_ hills: [Int: Double], _ wanted: [Int: Double]) {
            for (tone, height) in wanted { #expect(hills.contains { abs($0 - tone) <= 2 && abs($1 - height) < 0.05 }, "\(tone) in \(hills)") }
            #expect(hills.count == wanted.count, "\(hills)")
        }
        let all = try await hills([curves, above], .all)
        #expect(all.count == 3)
        check(all[0], [51: 1, 153: 0.5, 204: 0.5]); check(all[1], [51: 1, 102: 0.5, 153: 0.5]); check(all[2], [51: 1, 153: 1])
        // 0.2126, 0.7152 and 0.0722 of the last one's colors.
        check(try await hills([curves, above], .luminance)[0], [51: 1, 153: 0.5, 127: 0.5])
        below[.green] = Curve([CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)])!
        check(try await hills([below, curves, above], .green)[0], [128: 1])
    }

    /// Lighter than white there's still something, for a later layer to bring
    /// back. But where white is made darker, nothing is left lighter than it.
    @Test(arguments: [Curve.Channel.all, .luminance]) func aCurveKeepsWhatsPastWhite(_ channel: Curve.Channel) async throws {
        let photo = try Photo(url: Samples.write(Samples.stripes([[215, 215, 215], [250, 250, 250]]), "light.png", in: Samples.folder()))
        let lighter = Layer(.adjust, [.highlights: 100]), darker = Layer(.adjust, [.brightness: -100])
        var middle = Layer(.curves), white = Layer(.curves)
        middle[channel] = Curve([CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0.6), CGPoint(x: 1, y: 1)])!
        white[channel] = Curve([CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0.8)])!
        let without = try await print(photo, [lighter, darker]), with = try await print(photo, [lighter, middle, darker]), capped = try await print(photo, [lighter, white])
        #expect(try await print(photo, [lighter]).light(0.25, 0.5) == 765)
        #expect(Pixels.far(without[0.25, 0.5], with[0.25, 0.5]) <= 2 && Pixels.far(without[0.75, 0.5], with[0.75, 0.5]) <= 2)
        for x in [0.25, 0.75] { #expect(Pixels.far(capped[x, 0.5], [204, 204, 204]) <= 2) }
        // With one color's white made darker, it all has the tint white has.
        var red = Layer(.curves)
        red[.red] = white[channel]
        let tinted = try await print(photo, [lighter, red])
        for x in [0.25, 0.75] { #expect(Pixels.far(tinted[x, 0.5], [204, 255, 255]) <= 2) }
    }

    /// Teal, clay, wood and wall, and what Snapseed made of them in a photo.
    /// The films were matched to a chart, so this is something they weren't shown.
    @Test(arguments: [
        (Film.kp1, [[45, 99, 92], [132, 42, 4], [195, 180, 170], [203, 194, 189]]), (.kp2, [[70, 104, 82], [124, 56, 2], [201, 190, 170], [212, 208, 195]]),
        (.ke1, [[73, 100, 99], [143, 29, 1], [206, 193, 179], [217, 212, 204]]), (.fs1, [[46, 82, 81], [130, 40, 5], [206, 187, 179], [220, 210, 206]]),
        (.fs2, [[60, 93, 94], [110, 29, 1], [203, 186, 169], [215, 208, 190]]), (.fp1, [[32, 97, 101], [129, 38, 2], [194, 178, 169], [206, 199, 195]]),
        (.tc1, [[46, 91, 101], [120, 44, 10], [206, 184, 173], [222, 209, 201]]),
    ]) func filmsAreSnapseeds(_ film: Film, _ filmed: [[Int]]) async throws {
        let before = [[59, 91, 94], [120, 48, 0], [196, 177, 161], [213, 203, 190]]
        let photo = try Photo(url: Samples.write(Samples.stripes(before), "stripes.png", in: Samples.folder())), choice = Film.allCases.firstIndex(of: film)! + 1
        let whole = try await print(photo, [Layer(.film, choice: choice)]), half = try await print(photo, [Layer(.film, [.strength: 50], choice: choice)]), none = try await print(photo, [Layer(.film, [.strength: 0], choice: choice)])
        // Read back the same way, so only the film is between them.
        let wanted = try Pixels(Samples.write(Samples.stripes(filmed), "wanted.png", in: Samples.folder())), start = try Pixels(photo.url)
        for x in [0.125, 0.375, 0.625, 0.875] {
            #expect(Pixels.far(whole[x, 0.5], wanted[x, 0.5]) <= 4, "\(film) at \(x)")
            #expect(Pixels.far(none[x, 0.5], start[x, 0.5]) <= 1)
            let middle = zip(start[x, 0.5], wanted[x, 0.5]).map { (Double($0) + Double($1)) / 2 }
            #expect(zip(half[x, 0.5], middle).allSatisfy { abs(Double($0) - $1) <= 3 }, "\(film) half way at \(x)")
        }
    }

    @Test func aPhotoLyingOnItsSideStandsUp() async throws {
        let photo = try photo("a.jpg", orientation: 6), after = try await print(photo, [])
        #expect(photo.size == CGSize(width: 400, height: 600) && after.width == 400 && after.height == 600)
        // Turned with the clock: what was at the bottom left is at the top left.
        #expect(Pixels.far(after[0.25, 0.25], [128, 128, 128]) < 12)
    }

    @Test func turnsAndCuts() async throws {
        let photo = try photo()
        var turned = Layer(.crop)
        turned.crop.turn(clockwise: true)
        let after = try await print(photo, [turned])
        #expect(after.width == 400 && after.height == 600 && after[0.25, 0.25][0] == after[0.25, 0.25][2] && after[0.75, 0.25][0] > 150)
        var cut = Layer(.crop)
        cut.crop.rect = CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        let green = try await print(photo, [cut])
        #expect(green.width == 300 && green.height == 200)
        for (x, y) in corners { #expect(green[x, y][1] > green[x, y][0] + 60) }
        // While choosing it's all there.
        #expect(try await print(photo, [cut]) { $0.isCropping = true }.width == 600)
    }

    /// Whichever way it's turned and tilted, no corner is empty.
    @Test func neverLeavesEmptyCorners() async throws {
        let photo = try photo()
        for (straighten, vertical, horizontal) in [(12.0, 0.0, 0.0), (-45, 0, 0), (0, 100, -100), (30, -100, 60), (0.1, 0, 0)] {
            let after = try await print(photo, [Layer(.crop, [.straighten: straighten, .vertical: vertical, .horizontal: horizontal])])
            #expect(after.width == 600 && after.height == 400)
            for (x, y) in [(0.002, 0.002), (0.998, 0.002), (0.002, 0.998), (0.998, 0.998)] { #expect(after.light(x, y) > 150, "\(straighten) \(vertical) \(horizontal)") }
        }
    }

    @Test func aVignetteGoesAroundItsCenter() async throws {
        let photo = try photo(), before = try Pixels(photo.url)
        var layer = Layer(.vignette, [.vignette: -80, .vignetteSize: 20])
        func lost(_ x: Double, _ y: Double, _ after: Pixels) -> Int { Pixels.far(before[x, y], after[x, y]) }
        let even = try await print(photo, [layer])
        #expect(abs(lost(0.1, 0.1, even) - lost(0.1, 0.9, even)) < 60 && lost(0.52, 0.52, even) <= 1)
        layer.center = CGPoint(x: 0.1, y: 0.1)
        let moved = try await print(photo, [layer])
        #expect(lost(0.1, 0.1, moved) <= 1 && lost(0.1, 0.1, even) > 20 && lost(0.9, 0.9, moved) > lost(0.9, 0.9, even))
    }

    /// The geometry the interface goes by is the one photos are drawn with: a
    /// dot in the photo is shown where it says.
    @Test func aPointIsWhereItsSaidToBe() async throws {
        let dot = CGPoint(x: 0.62, y: 0.41), canvas = CGContext(data: nil, width: 1200, height: 800, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        canvas.setFillColor(CGColor(gray: 1, alpha: 1)); canvas.fillEllipse(in: CGRect(x: dot.x * 1200 - 9, y: (1 - dot.y) * 800 - 9, width: 18, height: 18))
        let photo = try Photo(url: Samples.write(canvas.makeImage()!, "dot.png", in: Samples.folder()))
        func crop(_ turns: Int = 0, _ values: [Dial: Double] = [:], _ rect: CGRect = Crop.whole) -> Layer { var layer = Layer(.crop, values); (layer.crop.turns, layer.crop.rect) = (turns, rect); return layer }
        let part = CGRect(x: 0.2, y: 0.15, width: 0.7, height: 0.6), frame = Layer(.frame, [.width: 40], choice: 1)
        for layers in [[], [crop(1)], [crop(2)], [crop(3)], [crop(0, [.straighten: 12])], [crop(0, [.vertical: 60])], [crop(0, [.horizontal: -45])], [crop(0, [:], part)], [frame],
                       [crop(1, [.straighten: -7, .vertical: -30, .horizontal: 25], part), frame], [crop(3, [.straighten: 4, .vertical: 50], part), frame]] {
            let placement = Placement(Edits(layers), aspect: 1.5), said = placement.shown(dot), pixels = try await print(photo, layers)
            var sum = (x: 0.0, y: 0.0, of: 0.0)
            for y in stride(from: 0, to: pixels.height, by: 2) { for x in stride(from: 0, to: pixels.width, by: 2) {
                let at = ((Double(x) + 0.5) / Double(pixels.width), (Double(y) + 0.5) / Double(pixels.height)), light = Double(pixels[at.0, at.1][0])
                if light > 60 { sum = (sum.x + at.0 * light, sum.y + at.1 * light, sum.of + light) }
            } }
            #expect(abs(sum.x / sum.of - said.x) < 0.004 && abs(sum.y / sum.of - said.y) < 0.004, "\(layers.map(\.summary)): \(sum.x / sum.of), \(sum.y / sum.of) and not \(said)")
            let there = placement.photo(said)
            #expect(abs(there.x - dot.x) < 1e-9 && abs(there.y - dot.y) < 1e-9)
        }
    }

    @Test func framesAreOutside() async throws {
        let photo = try photo(), after = try await print(photo, [Layer(.frame, [.width: 40], choice: 2)])
        #expect(after.width == 720 && after.height == 520 && after[0.02, 0.5] == [255, 255, 255] && after[0.25, 0.3][0] > 150)
    }

    @Test func aHiddenLayerIsntThere() async throws {
        let photo = try photo()
        var adjust = Layer(.adjust, [.brightness: 80]), crop = Layer(.crop), frame = Layer(.frame, [.width: 40], choice: 2)
        crop.crop.rect = CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        adjust.mask = Mask(.linear(Mask.Linear(from: CGPoint(x: 0.5, y: 0), to: CGPoint(x: 0.5, y: 1))))
        (adjust.isHidden, crop.isHidden, frame.isHidden) = (true, true, true)
        let before = try Pixels(photo.url), after = try await print(photo, [adjust, crop, frame])
        #expect(after.width == before.width && after.height == before.height)
        for x in [0.1, 0.5, 0.9] { for y in [0.1, 0.5, 0.9] { #expect(Pixels.far(after[x, y], before[x, y]) <= 1) } }
        // While its mask is made it shows, or there'd be nothing to go by.
        var request = Darkroom.Request(Edits([adjust, crop, frame]))
        request.painting = adjust.id
        #expect(Pixels.far(Pixels(try await Darkroom().print(photo, request).image)[0.5, 0.05], before[0.5, 0.05]) > 20)
    }

    /// Held aside, one layer is gone and the rest are as they were, whichever
    /// it is and even while it's being masked.
    @Test func oneLayerCanBeHeldAside() async throws {
        let photo = try photo()
        var adjust = Layer(.adjust, [.brightness: 60]), crop = Layer(.crop)
        adjust.mask = Mask(.circle(Mask.Circle(center: CGPoint(x: 0.5, y: 0.5), radius: 0.3)))
        crop.crop.rect = CGRect(x: 0.25, y: 0, width: 0.75, height: 1)
        let layers = [adjust, Layer(.vignette, [.vignette: -70]), crop, Layer(.frame, [.width: 40], choice: 2)]
        for aside in layers {
            let held = try await print(photo, layers) { $0.look = .without(aside.id) }, without = try await print(photo, layers.filter { $0.id != aside.id })
            #expect(held.width == without.width && held.height == without.height, "\(aside.tool)")
            for x in stride(from: 0.05, to: 1, by: 0.1) { for y in stride(from: 0.05, to: 1, by: 0.1) { #expect(Pixels.far(held[x, y], without[x, y]) <= 1, "\(aside.tool)") } }
        }
        let masked = try await print(photo, [adjust]) { ($0.look, $0.painting) = (.without(adjust.id), adjust.id) }, before = try Pixels(photo.url)
        for (x, y) in corners { #expect(Pixels.far(masked[x, y], before[x, y]) <= 1) }
    }

    @Test func aMaskSaysWhere() async throws {
        let photo = try photo()
        var layer = Layer(.adjust, [.brightness: 80])
        layer.mask.strokes = [Stroke(points: [CGPoint(x: 0.25, y: 0.1), CGPoint(x: 0.25, y: 0.9)], radius: 0.1, softness: 0.3, strength: 1, isErasing: false)]
        let before = try Pixels(photo.url), after = try await print(photo, [layer])
        #expect(after.light(0.25, 0.75) > before.light(0.25, 0.75) + 60)
        #expect(Pixels.far(after[0.75, 0.25], before[0.75, 0.25]) <= 1)
        layer.mask.strokes.append(Stroke(points: [CGPoint(x: 0.25, y: 0.75)], radius: 0.1, softness: 0, strength: 1, isErasing: true))
        let erased = try await print(photo, [layer])
        #expect(Pixels.far(erased[0.25, 0.75], before[0.25, 0.75]) <= 1 && erased.light(0.25, 0.25) > before.light(0.25, 0.25) + 60)
    }

    /// One darkroom draws everything in turn and keeps what it compiled. Each
    /// way of drawing comes here after every other, and looks as it does alone:
    /// Core Image has taken one kernel for another, and drawn nothing.
    @Test func whatWasDrawnBeforeDoesntMatter() async throws {
        let photo = try photo("a.png", 240, 160)
        let line = Curve([CGPoint(x: 0, y: 0.1), CGPoint(x: 0.4, y: 0.6), CGPoint(x: 1, y: 0.95)])!
        var color = Layer(.color), curves = Layer(.curves), luminance = Layer(.curves)
        color[.shadows] = CGPoint(x: -0.6, y: 0.4)
        (curves[.all], curves[.blue], luminance[.luminance]) = (line, line, line)
        let layers = [Layer(.adjust, [.brightness: 50, .shadows: 30]), Layer(.details, [.structure: 60]), color, curves, luminance, Layer(.film, [.grainOpacity: 40], choice: 2), Layer(.film, [.grainOpacity: 40]), Layer(.vignette, [.vignette: -70])]
        let linear = Mask.Shape.linear(Mask.Linear(from: CGPoint(x: 0.3, y: 0.3), to: CGPoint(x: 0.6, y: 0.7))), circle = Mask.Shape.circle(Mask.Circle(center: CGPoint(x: 0.4, y: 0.4), radius: 0.25))
        let stroke = Stroke(points: [CGPoint(x: 0.2, y: 0.6), CGPoint(x: 0.8, y: 0.6)], radius: 0.1, softness: 0.5, strength: 1, isErasing: false)
        var requests: [Darkroom.Request] = []
        for layer in layers {
            for mask in [Mask(), Mask(linear), Mask(circle), Mask(strokes: [stroke]), Mask(linear, strokes: [stroke]), Mask(circle, strokes: [stroke]),
                         Mask(linear, linear.flipped), Mask(linear, circle, strokes: [stroke])] {
                for shows in mask.isEmpty ? [false] : [false, true] {
                    var layer = layer
                    layer.mask = mask
                    var request = Darkroom.Request(Edits([layer]))
                    if shows { request.painting = layer.id }
                    requests.append(request)
                }
            }
        }
        let alone = try await withThrowingTaskGroup(of: (Int, Pixels).self) { group in
            for (index, request) in requests.enumerated() { group.addTask { (index, Pixels(try await Darkroom().print(photo, request).image)) } }
            return try await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
        for order in [Array(requests.indices), requests.indices.reversed()] {
            let darkroom = Darkroom()
            for index in order {
                let there = Pixels(try await darkroom.print(photo, requests[index]).image), layer = requests[index].edits.layers[0], wanted = try #require(alone[index])
                var far = 0
                for x in stride(from: 0.05, to: 1, by: 0.1) { for y in stride(from: 0.05, to: 1, by: 0.1) { far = max(far, Pixels.far(there[x, y], wanted[x, y])) } }
                #expect(far <= 1, "\(layer.tool), \(layer.mask), \(requests[index].painting == nil ? "" : "shown")")
            }
        }
    }

    /// How much of the layer there is at a few places, from 0 to 1.
    private func amounts(_ mask: Mask, _ places: [(Double, Double)]) throws -> [Double] {
        var layer = Layer(.adjust), painter = MaskPainter()
        layer.mask = mask
        let size = CGSize(width: 600, height: 400), extent = CGRect(origin: .zero, size: size)
        let grown = painter.mask(for: layer, of: size, over: extent), drawn = try #require(grown), context = CIContext(options: [.workingColorSpace: NSNull()])
        return places.map { x, y in
            var grey = [Float](repeating: 0, count: 4)
            context.render(drawn, toBitmap: &grey, rowBytes: 16, bounds: CGRect(x: (x * 600).rounded(.down), y: ((1 - y) * 400).rounded(.down), width: 1, height: 1), format: .RGBAf, colorSpace: nil)
            return Double(grey[0])
        }
    }

    @Test func aLinearMaskFadesAcross() throws {
        let linear = Mask.Shape.linear(Mask.Linear(from: CGPoint(x: 0.5, y: 0.25), to: CGPoint(x: 0.5, y: 0.75)))
        let places = [(0.1, 0.1), (0.9, 0.2), (0.2, 0.5), (0.8, 0.5), (0.5, 0.8), (0.1, 0.95)]
        for (there, wanted) in zip(try amounts(Mask(linear), places), [1, 1, 0.5, 0.5, 0, 0]) { #expect(abs(there - wanted) < 0.01) }
        for (there, wanted) in zip(try amounts(Mask(linear.flipped), places), [0, 0, 0.5, 0.5, 1, 1]) { #expect(abs(there - wanted) < 0.01) }
        // Aslant, it's square to its line on the photo, which isn't square itself.
        let aslant = try amounts(Mask(.linear(Mask.Linear(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 1, y: 1)))), [(0.5, 0.5), (0.5 + 80.0 / 600, 0.5 - 120.0 / 400)])
        #expect(abs(aslant[0] - 0.5) < 0.01 && abs(aslant[1] - 0.5) < 0.01)
    }

    @Test func aCircularMaskIsRound() throws {
        let circle = Mask.Circle(center: CGPoint(x: 0.5, y: 0.5), radius: 0.2, softness: 0.5), shape = Mask.Shape.circle(circle)
        // 120 pixels: past it in both directions, half way through its edge, and well inside.
        let places = [(0.5, 0.5), (0.5 + 50.0 / 600, 0.5), (0.5 + 90.0 / 600, 0.5), (0.5, 0.5 + 90.0 / 400), (0.5 + 125.0 / 600, 0.5), (0.5, 0.5 - 125.0 / 400)]
        for (there, wanted) in zip(try amounts(Mask(shape), places), [1, 1, 0.5, 0.5, 0, 0]) { #expect(abs(there - wanted) < 0.02) }
        for (there, wanted) in zip(try amounts(Mask(shape.flipped), places), [0, 0, 0.5, 0.5, 1, 1]) { #expect(abs(there - wanted) < 0.02) }
    }

    /// Down from the top and up from the bottom, with a circle between them:
    /// it's all of them, and none takes another's place.
    @Test func shapesAddUp() throws {
        func linear(_ from: Double, _ to: Double) -> Mask.Shape { .linear(Mask.Linear(from: CGPoint(x: 0.5, y: from), to: CGPoint(x: 0.5, y: to))) }
        let top = linear(0.1, 0.4), bottom = linear(0.9, 0.6), circle = Mask.Shape.circle(Mask.Circle(center: CGPoint(x: 0.5, y: 0.5), radius: 0.05, softness: 0))
        let places = [(0.5, 0.05), (0.5, 0.25), (0.1, 0.5), (0.5, 0.5), (0.5, 0.75), (0.5, 0.95)]
        for (there, wanted) in zip(try amounts(Mask(top, bottom), places), [1, 0.5, 0, 0, 0.5, 1]) { #expect(abs(there - wanted) < 0.02) }
        for (there, wanted) in zip(try amounts(Mask(top, circle, bottom), places), [1, 0.5, 0, 1, 0.5, 1]) { #expect(abs(there - wanted) < 0.02) }
        // Half and half are more than half, in whichever order, and never more than all.
        for mask in [Mask(linear(0.25, 0.75), linear(0.75, 0.25)), Mask(linear(0.75, 0.25), linear(0.25, 0.75))] {
            for (there, wanted) in zip(try amounts(mask, [(0.5, 0.1), (0.5, 0.5), (0.5, 0.9)]), [1, 0.75, 1]) { #expect(abs(there - wanted) < 0.02) }
        }
        // The brush erases from them all.
        let erased = Mask(top, bottom, strokes: [Stroke(points: [CGPoint(x: 0.5, y: 0.05), CGPoint(x: 0.5, y: 0.95)], radius: 0.05, softness: 0.2, strength: 1, isErasing: true)])
        for (there, wanted) in zip(try amounts(erased, [(0.5, 0.05), (0.5, 0.95), (0.1, 0.05), (0.1, 0.95)]), [0.0, 0, 1, 1]) { #expect(abs(there - wanted) < 0.02) }
    }

    /// The brush adds to a shape and erases from it, whichever was first.
    @Test func aBrushGoesOverAShape() throws {
        func dab(_ x: Double, _ strength: Double, isErasing: Bool) -> Stroke { Stroke(points: [CGPoint(x: x, y: 0.5)], radius: 0.05, softness: 0.2, strength: strength, isErasing: isErasing) }
        let left = Mask.Shape.linear(Mask.Linear(from: CGPoint(x: 0.45, y: 0.5), to: CGPoint(x: 0.55, y: 0.5)))
        let mask = Mask(left, strokes: [dab(0.2, 1, isErasing: true), dab(0.8, 0.6, isErasing: false), dab(0.3, 0.5, isErasing: true), dab(0.3, 0.8, isErasing: false)])
        let there = try amounts(mask, [(0.2, 0.5), (0.05, 0.5), (0.95, 0.5), (0.8, 0.5), (0.3, 0.5)])
        // Where the brush was last, there's as much as it leaves by itself.
        let alone = try amounts(Mask(strokes: [dab(0.8, 0.6, isErasing: false), dab(0.3, 0.8, isErasing: false)]), [(0.8, 0.5), (0.3, 0.5)])
        for (there, wanted) in zip(there, [0, 1, 0] + alone) { #expect(abs(there - wanted) < 0.01) }
        #expect(alone[0] > 0.3 && alone[0] < alone[1] && alone[1] < 0.9)
    }

    /// A shape is where it was however closely it's looked at.
    @Test func aShapeIsTheSameCloseUp() async throws {
        let photo = try photo("large.png", 3600, 2400)
        var layer = Layer(.adjust, [.brightness: 80])
        layer.mask.shapes = [.circle(Mask.Circle(center: CGPoint(x: 0.3, y: 0.3), radius: 0.15))]
        var request = Darkroom.Request(Edits([layer]))
        request.closeUp = .init(region: CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2), scale: 1)
        let print = try await Darkroom().print(photo, request), close = try #require(print.closeUp), part = Pixels(close.image), whole = Pixels(print.image)
        for at in stride(from: 0.03, to: 1, by: 0.05) {
            #expect(Pixels.far(part[at, 0.5], whole[close.region.minX + at * close.region.width, close.region.minY + 0.5 * close.region.height]) <= 3)
        }
    }

    /// Drawn as the brush moves, it's what it is drawn all at once.
    @Test func aStrokeGrowsIntoItself() throws {
        let points = (0..<60).map { CGPoint(x: 0.1 + Double($0) * 0.013, y: 0.5 + sin(Double($0) / 6) * 0.3) }
        var growing = MaskPainter(), layer = Layer(.adjust)
        let size = CGSize(width: 600, height: 400)
        layer.mask.strokes = [Stroke(radius: 0.06, softness: 0.6, strength: 0.7, isErasing: false)]
        for point in points {
            layer.mask.strokes[0].points.append(point)
            _ = growing.mask(for: layer, of: size, over: CGRect(origin: .zero, size: size))
        }
        var fresh = MaskPainter()
        let context = CIContext(), extent = CGRect(origin: .zero, size: size)
        let a = Pixels(context.createCGImage(growing.mask(for: layer, of: size, over: extent)!, from: extent)!), b = Pixels(context.createCGImage(fresh.mask(for: layer, of: size, over: extent)!, from: extent)!)
        for x in stride(from: 0.0, to: 1, by: 0.02) { for y in stride(from: 0.0, to: 1, by: 0.02) { #expect(Pixels.far(a[x, y], b[x, y]) <= 1) } }
    }

    /// Close up, from the file's own pixels, it's the same picture.
    @Test func closeUpIsWhatsExported() async throws {
        let photo = try photo("large.png", 3600, 2400), darkroom = Darkroom()
        var crop = Layer(.crop, [.straighten: 3])
        crop.crop.rect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.7)
        var request = Darkroom.Request(Edits([Layer(.adjust, [.shadows: 60, .contrast: 20]), Layer(.details, [.structure: 50]), Layer(.vignette, [.vignette: -50]), crop, Layer(.frame, [.width: 10], choice: 2)]))
        request.closeUp = .init(region: CGRect(x: 0.4, y: 0.35, width: 0.2, height: 0.3), scale: 1)
        let print = try await darkroom.print(photo, request), close = try #require(print.closeUp)
        let url = photo.url.deletingLastPathComponent().appending(path: "out.png")
        try await darkroom.export(photo, request.edits, to: url, as: .png)
        let whole = try Pixels(url), part = Pixels(close.image), small = Pixels(print.image)
        #expect(abs(Double(whole.width) - print.size.width) <= 2)
        for x in stride(from: 0.03, to: 1, by: 0.07) {
            for y in stride(from: 0.03, to: 1, by: 0.07) {
                let at = (close.region.minX + x * close.region.width, close.region.minY + y * close.region.height)
                // Near the lines between the colors a pixel makes a difference.
                // The crop's middle isn't the photo's: they cross lower down.
                guard abs(at.0 - 0.5) > 0.03, abs(at.1 - 0.56) > 0.05 else { continue }
                #expect(Pixels.far(part[x, y], whole[at.0, at.1]) <= 2)
                #expect(Pixels.far(small[at.0, at.1], whole[at.0, at.1]) <= 5, "\(at) \(small[at.0, at.1]) \(whole[at.0, at.1])")
            }
        }
    }

    // MARK: Exporting

    @Test(arguments: ["jpg", "png"]) func exportsWithoutTouchingThePhoto(_ kind: String) async throws {
        let photo = try photo("a.jpg", orientation: 6), before = try Data(contentsOf: photo.url)
        let url = photo.url.deletingLastPathComponent().appending(path: "b.\(kind)")
        try await Darkroom().export(photo, Edits([Layer(.adjust, [.contrast: 20])]), to: url, as: kind == "jpg" ? .jpeg : .png)
        #expect(try Data(contentsOf: photo.url) == before)
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == (kind == "jpg" ? "public.jpeg" : "public.png"))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 400 && properties[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2026:12:23 10:00:00")
    }

    @Test func neverExportsOverThePhoto() async throws {
        let photo = try photo("a.jpg"), before = try Data(contentsOf: photo.url), folder = photo.url.deletingLastPathComponent()
        let link = folder.appending(path: "link.jpg"), twin = folder.appending(path: "twin.jpg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: photo.url)
        try FileManager.default.linkItem(at: photo.url, to: twin)
        for url in [photo.url, link, twin] {
            await #expect(throws: TsubomiError.overOriginal(file: "a.jpg")) { try await Darkroom().export(photo, Edits(), to: url, as: .jpeg) }
        }
        #expect(try Data(contentsOf: photo.url) == before)
    }

    @Test func whatIsntAPhotoIsAnError() throws {
        let url = try Samples.folder().appending(path: "a.jpg")
        try Data("not a photo".utf8).write(to: url)
        #expect(throws: TsubomiError.notAPhoto(file: "a.jpg")) { try Photo(url: url) }
    }

    // MARK: RAW

    @Test func developsRaw() async throws {
        let photo = try Photo(url: Samples.dng(in: Samples.folder())), darkroom = Darkroom()
        #expect(photo.isRaw && photo.size.width > 600 && photo.rests[.kelvin] != nil)
        func pixels(_ values: [Dial: Double], _ look: Darkroom.Look = .edited) async throws -> Pixels {
            var request = Darkroom.Request(Edits([Layer(.raw, values)]))
            request.look = look
            return Pixels(try await darkroom.print(photo, request).image)
        }
        let plain = try await pixels([:]), lighter = try await pixels([.exposure: 1]), again = try await pixels([:])
        Swift.print("raw rests", photo.rests, photo.size, "ramp", stride(from: 0.1, to: 1, by: 0.1).map { plain[$0, 0.5] })
        #expect(plain.light(0.8, 0.5) > plain.light(0.2, 0.5))
        #expect(lighter.light(0.4, 0.5) > plain.light(0.4, 0.5) + 30)
        // The filter is used again: nothing set once may stay set.
        #expect(Pixels.far(plain[0.4, 0.5], again[0.4, 0.5]) <= 1)
        #expect(Pixels.far(try await pixels([.exposure: 2, .noise: 100], .sameCrop)[0.4, 0.5], plain[0.4, 0.5]) <= 1)
        let warm = try await pixels([.kelvin: 9000]), cool = try await pixels([.kelvin: 3000])
        #expect(warm[0.4, 0.5][0] - warm[0.4, 0.5][2] > cool[0.4, 0.5][0] - cool[0.4, 0.5][2] + 20)
        let bright = try await pixels([.exposure: 1.5]), recovered = try await pixels([.exposure: 1.5, .recovery: 100])
        Swift.print("bright", stride(from: 0.4, to: 1, by: 0.1).map { bright[$0, 0.5] }, "recovered", stride(from: 0.4, to: 1, by: 0.1).map { recovered[$0, 0.5] })
        #expect(recovered.light(0.55, 0.5) < bright.light(0.55, 0.5) - 6)
    }

    /// A camera with a decoder of its own starts with it, and has macOS's when
    /// that's chosen or nothing is said, as every other camera always does.
    @Test func aCameraHasItsDecoder() async throws {
        let other = try Photo(url: Samples.dng(in: Samples.folder())), lx5 = try Photo(url: Samples.dng(camera: "DMC-LX5", in: Samples.folder()))
        #expect(other.start.decoder == nil && lx5.start.decoder == "LX5" && lx5.start.layers.isEmpty)
        #expect(lx5.canBeDeveloped(with: lx5.start) && lx5.canBeDeveloped(with: Edits()) && !lx5.canBeDeveloped(with: Edits(decoder: "LX9")) && !other.canBeDeveloped(with: lx5.start))
        // The same in every other way, and the last look of one darkroom at a time.
        let darkrooms = [Darkroom(), Darkroom()]
        func dark(_ index: Int, _ photo: Photo, _ layer: Layer, _ decoder: String?) async throws -> [Double] {
            let curves = Layer(.curves), tone = try await darkrooms[index].tone(of: photo, Edits([layer, curves], decoder: decoder), under: curves.id, at: CGPoint(x: 0.12, y: 0.5))
            return try [Curve.Channel.red, .green, .blue].map { try #require(tone)[$0] }
        }
        func far(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { abs($0 - $1) }.max()! }
        for exposure in [0.0, 1] {
            let raw = Layer(.raw, [.exposure: exposure])
            let plain = try await dark(0, other, raw, nil), better = try await dark(1, lx5, raw, "LX5")
            #expect(better[1] > plain[1] + 0.01, "\(plain) \(better)")
            #expect(far(try await dark(1, lx5, raw, nil), plain) < 0.002)
            // The filter is used again: nothing set once may stay set.
            #expect(far(try await dark(1, lx5, raw, "LX5"), better) < 0.002)
        }
    }

    /// Seen without its edits, or with Raw hidden or held aside, a photo is
    /// still read by the decoder that was chosen.
    @Test func comparingKeepsTheDecoder() async throws {
        let photo = try Photo(url: Samples.dng(camera: "DMC-LX5", in: Samples.folder()))
        var raw = Layer(.raw, [.exposure: 1])
        func dark(_ edits: Edits, _ look: Darkroom.Look = .edited) async throws -> [Int] {
            var request = Darkroom.Request(edits)
            request.look = look
            return Pixels(try await Darkroom().print(photo, request).image)[0.12, 0.5]
        }
        let own = try await dark(Edits(decoder: "LX5")), macs = try await dark(Edits())
        #expect(Pixels.far(own, macs) > 2, "\(own) \(macs)")
        for (decoder, plain) in [("LX5", own), (nil, macs)] {
            for look in [Darkroom.Look.original, .sameCrop, .without(raw.id)] { #expect(try await dark(Edits([raw], decoder: decoder), look) == plain) }
            raw.isHidden = true
            #expect(try await dark(Edits([raw], decoder: decoder)) == plain)
            raw.isHidden = false
        }
    }
}
