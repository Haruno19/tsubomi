import CoreImage
import CoreImage.CIFilterBuiltins
import TsubomiCore

extension Curve {
    /// Enough that between two of them the line is as good as straight.
    private static let steps = 256

    /// The same for red, green and blue, as they're written in a photo: that's
    /// near enough to how light they look. Only between black and white.
    func apply(to image: CIImage) -> CIImage {
        let filter = CIFilter.colorCurves(), tones = (0..<Self.steps).flatMap { step in Array(repeating: Float(value(at: Double(step) / Double(Self.steps - 1))), count: 3) }
        filter.inputImage = image
        filter.curvesData = tones.withUnsafeBufferPointer { Data(buffer: $0) }
        filter.curvesDomain = CIVector(x: 0, y: 1)
        filter.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        return filter.outputImage ?? image
    }
}
