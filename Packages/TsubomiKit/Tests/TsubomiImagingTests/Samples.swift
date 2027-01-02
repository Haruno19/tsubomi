import CoreGraphics
import Foundation
import ImageIO
@testable import TsubomiImaging
import UniformTypeIdentifiers

/// Photos made here: the author's never go in the repository.
enum Samples {
    static func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tsubomi-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Red, green, blue and grey quarters, from the top left and with the
    /// clock, each a little lighter downwards.
    static func quarters(_ width: Int = 600, _ height: Int = 400) -> CGImage {
        let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let colors: [(CGFloat, CGFloat, CGFloat)] = [(0.7, 0.2, 0.2), (0.2, 0.6, 0.2), (0.2, 0.2, 0.7), (0.5, 0.5, 0.5)]
        for (index, color) in colors.enumerated() {
            canvas.setFillColor(CGColor(srgbRed: color.0, green: color.1, blue: color.2, alpha: 1))
            canvas.fill(CGRect(x: index == 1 || index == 2 ? width / 2 : 0, y: index < 2 ? height / 2 : 0, width: width / 2, height: height / 2))
        }
        return canvas.makeImage()!
    }

    /// One color next to the other, from the left.
    static func stripes(_ colors: [[Int]]) -> CGImage {
        let canvas = CGContext(data: nil, width: colors.count * 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for (index, color) in colors.enumerated() {
            let c = color.map { CGFloat($0) / 255 }
            canvas.setFillColor(CGColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1))
            canvas.fill(CGRect(x: index * 100, y: 0, width: 100, height: 100))
        }
        return canvas.makeImage()!
    }

    static func write(_ image: CGImage, _ name: String, orientation: Int = 1, in folder: URL) throws -> URL {
        let url = folder.appending(path: name), type = UTType(filenameExtension: url.pathExtension)!
        let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: 0.95, kCGImagePropertyOrientation: orientation,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Test Camera"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:23 10:00:00"],
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    /// The smallest DNG macOS develops: a ramp from dark to light across, and
    /// past what the sensor holds at the right end.
    static func dng(_ width: Int = 640, _ height: Int = 480, camera: String = "Test Camera", in folder: URL) throws -> URL {
        var pixels = Data(capacity: width * height * 2)
        for y in 0..<height {
            for x in 0..<width {
                let light = pow(Double(x) / Double(width), 2) * 1.5
                // Green sees more than red and blue, as AsShotNeutral says.
                let seen = (x + y) % 2 == 1 ? light : light * 0.5
                let value = UInt16(min(max(256 + seen * (16383 - 256), 0), 16383))
                withUnsafeBytes(of: value.littleEndian) { pixels.append(contentsOf: $0) }
            }
        }
        func shorts(_ values: [UInt16]) -> Data { values.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } } }
        func longs(_ values: [UInt32]) -> Data { values.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } } }
        func rationals(_ values: [Double]) -> Data { longs(values.flatMap { [UInt32(bitPattern: Int32($0 * 10000)), 10000] }) }
        func text(_ text: String) -> Data { Data(text.utf8) + [0] }
        // XYZ to a camera that sees as sRGB does.
        let matrix = [3.2406, -1.5372, -0.4986, -0.9689, 1.8758, 0.0415, 0.0557, -0.2040, 1.0570]
        let fields: [(tag: UInt16, type: UInt16, count: Int, data: Data)] = [
            (254, 4, 1, longs([0])), (256, 4, 1, longs([UInt32(width)])), (257, 4, 1, longs([UInt32(height)])), (258, 3, 1, shorts([16])),
            (259, 3, 1, shorts([1])), (262, 3, 1, shorts([32803])), (271, 2, 5, text("Test")), (272, 2, camera.utf8.count + 1, text(camera)),
            (273, 4, 1, longs([0])), (274, 3, 1, shorts([1])), (277, 3, 1, shorts([1])), (278, 4, 1, longs([UInt32(height)])),
            (279, 4, 1, longs([UInt32(pixels.count)])), (284, 3, 1, shorts([1])), (33421, 3, 2, shorts([2, 2])), (33422, 1, 4, Data([0, 1, 1, 2])),
            (50706, 1, 4, Data([1, 4, 0, 0])), (50707, 1, 4, Data([1, 1, 0, 0])), (50708, 2, camera.utf8.count + 1, text(camera)),
            (50714, 3, 1, shorts([256])), (50717, 3, 1, shorts([16383])), (50721, 10, 9, rationals(matrix)), (50728, 5, 3, rationals([0.5, 1, 0.5])),
            (50778, 3, 1, shorts([21])),
        ]
        var after = Data(), entries = Data()
        let start = 8 + 2 + fields.count * 12 + 4
        let extra = fields.reduce(0) { $0 + ($1.data.count > 4 ? $1.data.count + $1.data.count % 2 : 0) }
        for field in fields {
            entries += shorts([field.tag, field.type]) + longs([UInt32(field.count)])
            if field.tag == 273 {
                entries += longs([UInt32(start + extra)])
            } else if field.data.count <= 4 {
                entries += field.data + Data(count: 4 - field.data.count)
            } else {
                entries += longs([UInt32(start + after.count)])
                after += field.data + Data(count: field.data.count % 2)
            }
        }
        let url = folder.appending(path: "ramp.dng")
        try (Data("II".utf8) + shorts([42]) + longs([8]) + shorts([UInt16(fields.count)]) + entries + longs([0]) + after + pixels).write(to: url)
        return url
    }
}

/// A picture's colors, to ask for by place.
struct Pixels {
    init(_ picture: Darkroom.Picture) {
        let surface = picture.surface
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        let canvas = CGContext(data: surface.baseAddress, width: surface.width, height: surface.height, bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        self.init(canvas.makeImage()!)
    }

    let width: Int, height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) {
        (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let canvas = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.bytes = bytes
    }

    init(_ url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw CocoaError(.fileReadCorruptFile) }
        self.init(image)
    }

    /// From 0 to 1, from the top left.
    subscript(x: Double, y: Double) -> [Int] {
        let index = (min(Int(y * Double(height)), height - 1) * width + min(Int(x * Double(width)), width - 1)) * 4
        return (0..<3).map { Int(bytes[index + $0]) }
    }

    func light(_ x: Double, _ y: Double) -> Int { self[x, y].reduce(0, +) }

    static func far(_ a: [Int], _ b: [Int]) -> Int { zip(a, b).map { abs($0 - $1) }.max() ?? 0 }
}
