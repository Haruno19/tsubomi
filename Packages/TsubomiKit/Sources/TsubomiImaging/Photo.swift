import CoreImage
import ImageIO
import TsubomiCore
import UniformTypeIdentifiers

/// A photo's file, and what there is to know before it's drawn.
public struct Photo: Equatable, Sendable {
    public let url: URL
    public let isRaw: Bool
    /// In pixels, standing upright.
    public let size: CGSize
    /// Where a RAW file starts from, for the settings that have no zero: the
    /// white balance it was shot with, and what macOS advises for its camera.
    public let rests: [Dial: Double]
    /// For its camera, if there's one besides macOS's.
    public let decoder: Decoder?

    public var name: String { url.lastPathComponent }
    var longSide: CGFloat { max(size.width, size.height) }

    /// Reads from the drive: not for the main thread.
    public init(url: URL) throws {
        self.url = url
        let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
        isRaw = type?.conforms(to: .rawImage) == true || type?.conforms(to: .dng) == true
        if isRaw {
            guard let filter = CIRAWFilter(imageURL: url), let image = filter.outputImage, image.extent.width >= 1, !image.extent.isInfinite else { throw TsubomiError.notAPhoto(file: url.lastPathComponent) }
            size = image.extent.size
            decoder = Decoder.of(filter)
            rests = [
                .kelvin: Dial.kelvin.settled(Double(filter.neutralTemperature)),
                .noise: Dial.noise.settled(Double(filter.luminanceNoiseReductionAmount) * 100),
                .rawSharpness: Dial.rawSharpness.settled(Double(filter.sharpnessAmount) * 100),
            ]
        } else {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? CGFloat, let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
                  width >= 1, height >= 1 else { throw TsubomiError.notAPhoto(file: url.lastPathComponent) }
            let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
            size = orientation > 4 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
            (rests, decoder) = ([:], nil)
        }
    }

    public func rest(of dial: Dial) -> Double { rests[dial] ?? dial.rest }
}
