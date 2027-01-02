import CoreImage
import ImageIO
import TsubomiCore

/// The photo as everything else starts from it: decoded, and developed if
/// it's RAW. Decoding is the slow part, so it's done once for each size and
/// set of Raw settings and kept as plain pixels.
struct Negative {
    private struct Key: Equatable {
        var url: URL
        var raw: [Dial: Double]
        var decoder: String?
    }

    private let context: CIContext
    /// At `Darkroom.previewSide`: the last two, since comparing goes back and
    /// forth between a RAW file's settings and none.
    private var small: [(key: Key, image: CIImage)] = []
    /// At the file's own size, once it's needed.
    private var full: (key: Key, image: CIImage)?
    /// Opening a RAW file costs more than developing it again.
    private var raw: Raw?

    private struct Raw {
        var url: URL
        var filter: CIRAWFilter
        /// As the file came, before anything was set.
        var tint: Float
        var colorNoise: Float
        var shadowBias: Float
    }

    init(context: CIContext) { self.context = context }

    mutating func image(of photo: Photo, raw: Layer?, decoder: String?, side: CGFloat?) throws -> CIImage {
        let isSmall = side.map { $0 < photo.longSide } ?? false
        let decoder = photo.decoder.flatMap { $0.name == decoder ? $0 : nil }
        let key = Key(url: photo.url, raw: photo.isRaw ? raw?.values ?? [:] : [:], decoder: decoder?.name)
        if let kept = isSmall ? small.first(where: { $0.key == key }) : full, kept.key == key { return kept.image }
        let scale = isSmall ? side! / photo.longSide : 1
        let image = photo.isRaw ? try develop(photo, raw, decoder, scale: scale) : try decode(photo, side: isSmall ? side : nil)
        if isSmall { small = small.suffix(1) + [(key, image)] } else { full = (key, image) }
        return image
    }

    /// Another photo's pixels are of no more use.
    mutating func forget() {
        (small, full, raw) = ([], nil, nil)
    }

    private func decode(_ photo: Photo, side: CGFloat?) throws -> CIImage {
        guard let source = CGImageSourceCreateWithURL(photo.url as CFURL, nil) else { throw TsubomiError.notAPhoto(file: photo.name) }
        // The small one while decoding: a JPEG can skip most of the work.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: Int((side ?? photo.longSide).rounded()),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw TsubomiError.notAPhoto(file: photo.name) }
        return CIImage(cgImage: image)
    }

    private mutating func develop(_ photo: Photo, _ layer: Layer?, _ decoder: Decoder?, scale: CGFloat) throws -> CIImage {
        if raw?.url != photo.url {
            guard let filter = CIRAWFilter(imageURL: photo.url) else { throw TsubomiError.notAPhoto(file: photo.name) }
            raw = Raw(url: photo.url, filter: filter, tint: filter.neutralTint, colorNoise: filter.colorNoiseReductionAmount, shadowBias: filter.shadowBias)
        }
        guard let raw else { throw TsubomiError.notAPhoto(file: photo.name) }
        let filter = raw.filter, layer = layer ?? Layer(.raw)
        func amount(_ dial: Dial) -> Float { Float((layer.values[dial] ?? photo.rest(of: dial)) / 100) }
        filter.scaleFactor = Float(scale)
        filter.isDraftModeEnabled = false
        filter.exposure = Float(layer[.exposure])
        if let shot = photo.rests[.kelvin] { filter.neutralTemperature = Float(layer.values[.kelvin] ?? shot) }
        // It isn't shown as a number of its own: 0 is as shot.
        filter.neutralTint = raw.tint + Float(layer[.tint])
        filter.luminanceNoiseReductionAmount = amount(.noise)
        // Color noise is never wanted: it follows the dial, but never goes
        // below what macOS advises.
        filter.colorNoiseReductionAmount = max(raw.colorNoise, amount(.noise))
        filter.sharpnessAmount = amount(.rawSharpness)
        filter.shadowBias = decoder?.shadowBias ?? raw.shadowBias
        filter.linearSpaceFilter = decoder?.lifted(exposure: layer[.exposure])
        // What's brighter than white, for the recovery to bring back.
        filter.extendedDynamicRangeAmount = layer[.recovery] > 0 ? 2 : 0
        guard var image = filter.outputImage else { throw TsubomiError.notAPhoto(file: photo.name) }
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        if layer[.recovery] > 0 { image = Kernels.shared.recover(image, by: layer.amount(.recovery)) }
        // Half floats, so the shadows have more than a screen's worth to lift.
        guard let pixels = context.createCGImage(image, from: image.extent.integral, format: .RGBAh, colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!) else {
            throw TsubomiError.notAPhoto(file: photo.name)
        }
        return CIImage(cgImage: pixels)
    }
}
