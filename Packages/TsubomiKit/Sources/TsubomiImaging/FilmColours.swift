import CoreImage
import CoreImage.CIFilterBuiltins
import TsubomiCore

/// What each film makes of every colour, at its strongest: a cube of 17 steps
/// of red, green and blue, matched to Snapseed's by `Films/match.swift`.
enum FilmColours {
    static let side = 17

    /// All of them on first use, which is when the app starts: see `warmUp`.
    static let cubes: [Film: Data] = Dictionary(uniqueKeysWithValues: Film.allCases.map { ($0, read($0)) })

    static func apply(_ film: Film, to image: CIImage) -> CIImage {
        let cube = CIFilter.colorCubeWithColorSpace()
        cube.inputImage = image
        cube.cubeDimension = Float(side)
        cube.cubeData = cubes[film] ?? Data()
        cube.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        return cube.outputImage ?? image
    }

    /// A .cube file has a colour a line after a few lines about itself, with
    /// red changing fastest, just as Core Image wants them.
    private static func read(_ film: Film) -> Data {
        guard let url = Bundle.module.url(forResource: film.code, withExtension: "cube", subdirectory: "Films"), let text = try? String(contentsOf: url, encoding: .utf8) else {
            fatalError("\(film.code).cube isn't in the app.")
        }
        var numbers: [Float] = []
        numbers.reserveCapacity(side * side * side * 4)
        for line in text.utf8.split(separator: UInt8(ascii: "\n")) {
            let colour = line.split(separator: UInt8(ascii: " ")).compactMap { Float(Substring($0)) }
            if colour.count == 3 { numbers += colour + [1] }
        }
        precondition(numbers.count == side * side * side * 4, "\(film.code).cube isn't whole.")
        return numbers.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}
