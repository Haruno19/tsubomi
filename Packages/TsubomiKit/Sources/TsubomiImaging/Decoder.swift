import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO

/// How a camera's RAW files are developed better than macOS does by itself:
/// with its decoder still, and what that gets wrong put right.
///
/// Only for the cameras it was measured on. What's right for one would take
/// the blacks of any other somewhere else.
public struct Decoder: Equatable, Sendable {
    /// As it's chosen in Raw, beside macOS's.
    public let name: String
    /// The camera's, as its files have it.
    let model: String
    /// Added to red, green and blue, as light, at the exposure it was shot with.
    let lift: SIMD3<Double>
    /// What's taken off the shadows of all three alike. macOS has one for every
    /// camera.
    let shadowBias: Float

    /// The Panasonic Lumix LX5. The sensor's black is at about 143 of 4095 in
    /// all three colors, whatever its files say. macOS takes it from there in
    /// red and blue, but from 146 in green, and then its shadow bias takes as
    /// much again off all three: a dark brown was left with only its red.
    /// Measured on a file at ISO 80, against what the sensor wrote.
    private static let lx5 = Decoder(name: "LX5", model: "DMC-LX5", lift: SIMD3(-0.0001, 0.0014, -0.0005), shadowBias: 0)

    private static let all = [lx5]

    /// `nil` for a camera there's only macOS's for.
    static func of(_ filter: CIRAWFilter) -> Decoder? {
        let model = (filter.properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any])?[kCGImagePropertyTIFFModel as String] as? String
        return all.first { $0.model == model }
    }

    /// The filter does this to the light, before its own curve but after the
    /// exposure, so there's as much more of it.
    func lifted(exposure: Double) -> CIFilter {
        let filter = CIFilter.colorMatrix(), lift = lift * exp2(exposure)
        filter.biasVector = CIVector(x: lift.x, y: lift.y, z: lift.z, w: 0)
        return filter
    }
}
