import CoreImage
import CoreImage.CIFilterBuiltins
import TsubomiCore

extension Layer {
    /// Enough that between two of them a curve is as good as straight.
    private static let steps = 256
    private static let colors = [Curve.Channel.red, .green, .blue]

    /// Each color's own curve, then the one for all three.
    private func tones(at tone: Double) -> [Double] { Self.colors.map { self[.all].value(at: self[$0].value(at: tone)) } }

    /// What white becomes.
    var white: CIVector { let white = tones(at: 1); return CIVector(x: white[0], y: white[1], z: white[2]) }

    /// On the colors as they're written in a photo, which is near enough to
    /// how light they look. Only between black and white.
    func applyCurves(to image: CIImage) -> CIImage {
        let filter = CIFilter.colorCurves(), tones = (0..<Self.steps).flatMap { tones(at: Double($0) / Double(Self.steps - 1)).map(Float.init) }
        filter.inputImage = image
        filter.curvesData = tones.withUnsafeBufferPointer { Data(buffer: $0) }
        filter.curvesDomain = CIVector(x: 0, y: 1)
        filter.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        return filter.outputImage ?? image
    }
}
