import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import IOSurface
import TsubomiCore
import UniformTypeIdentifiers

/// Draws photos with their edits, off the main thread and one at a time.
///
/// A picture of the whole photo comes at `previewSide`, whatever the file's
/// size, so every change takes the same few milliseconds. Closer than that,
/// a second picture of only what's in view has the file's own pixels.
public actor Darkroom {
    /// More than a 14-inch window shows at once.
    public static let previewSide: CGFloat = 2400
    /// As large as the Finder shows a project for the space bar.
    private static let quickLookSide: CGFloat = 2048
    private static let maskTint = CIColor(red: 0.9, green: 0.22, blue: 0.16)

    private let context: CIContext
    private var negative: Negative
    private var painter = MaskPainter()
    private var photo: Photo?

    public init() {
        context = CIContext(options: [.workingFormat: CIFormat.RGBAh, .name: "Tsubomi"])
        negative = Negative(context: context)
    }

    // MARK: Asking

    public enum Look: Equatable, Sendable {
        case edited
        /// With all of its edits but one layer, to see what that does.
        case without(Layer.ID)
        /// Without its edits the photo keeps its shape, so nothing jumps.
        case sameCrop
        case original

        var hasEdits: Bool {
            switch self {
            case .edited, .without: true
            case .sameCrop, .original: false
            }
        }
    }

    public struct Request: Equatable, Sendable {
        public var edits: Edits
        public var look = Look.edited
        /// The layer whose mask shows, over the whole photo.
        public var painting: Layer.ID?
        /// Turned but not cut, for choosing what to keep.
        public var isCropping = false
        public var closeUp: CloseUp?

        public init(_ edits: Edits) { self.edits = edits }
    }

    /// What's in view when it's larger than the preview.
    public struct CloseUp: Equatable, Sendable {
        /// From 0 to 1, from the finished picture's top left.
        public var region: CGRect
        /// Of the file's pixels to the screen's: 1 is all of them.
        public var scale: Double

        public init(region: CGRect, scale: Double) {
            self.region = region
            self.scale = scale
        }
    }

    /// A picture in the graphics card's memory, ready for a layer to show. A
    /// `CGImage` there is converted to the screen's colors by the processor,
    /// on the main thread, which takes longer than drawing it did.
    public struct Picture: @unchecked Sendable {
        /// Not written to again once it's drawn, so it can go anywhere.
        public let surface: IOSurface
        public var width: Int { surface.width }
        public var height: Int { surface.height }
    }

    public struct Print: Sendable {
        public var image: Picture
        /// Of the finished picture, in the file's pixels.
        public var size: CGSize
        public var closeUp: (image: Picture, region: CGRect)?
    }

    // MARK: Drawing

    public func print(_ photo: Photo, _ request: Request) throws -> Print {
        turn(to: photo)
        let small = try finish(source(photo, request, side: Self.previewSide), request)
        let scale = max(1, photo.longSide / Self.previewSide)
        guard let image = draw(small, small.extent) else { throw TsubomiError.notAPhoto(file: photo.name) }
        var print = Print(image: image, size: CGSize(width: small.extent.width * scale, height: small.extent.height * scale))
        if let closeUp = request.closeUp, scale > 1 {
            var full = try source(photo, request, side: nil)
            if closeUp.scale < 0.999 { full = Self.scaled(full, by: closeUp.scale) }
            let finished = finish(full, request), extent = finished.extent
            // Whole pixels, a little more than asked: none is blended with nothing.
            let part = CGRect(x: extent.minX + closeUp.region.minX * extent.width, y: extent.maxY - closeUp.region.maxY * extent.height,
                              width: closeUp.region.width * extent.width, height: closeUp.region.height * extent.height).integral.intersection(extent)
            if !part.isEmpty, let image = draw(finished, part) {
                print.closeUp = (image, CGRect(x: (part.minX - extent.minX) / extent.width, y: (extent.maxY - part.maxY) / extent.height,
                                               width: part.width / extent.width, height: part.height / extent.height))
            }
        }
        return print
    }

    /// Compiles the kernels and wakes the GPU, which take most of a second the
    /// first time: better while a photo is being chosen.
    public func warmUp() {
        let grey = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        for tool in Tool.allCases where tool.isLayer { 
            let layer = tool == .film ? Layer(tool, [.grainOpacity: Layer.usualGrain], choice: 1) : Layer(tool)
            _ = draw(Kernels.shared.apply(layer, to: grey), grey.extent)
        }
    }

    private func turn(to photo: Photo) {
        guard photo != self.photo else { return }
        self.photo = photo
        negative.forget()
        painter.forget()
        context.clearCaches()
    }

    private func source(_ photo: Photo, _ request: Request, side: CGFloat?) throws -> CIImage {
        // The same decoder with the edits and without: what's compared is what
        // was done to the photo, and not two ways of reading it.
        try negative.image(of: photo, raw: request.look.hasEdits ? request.edits[.raw].flatMap { Self.shows($0, in: request) ? $0 : nil } : nil, decoder: request.edits.decoder, side: side)
    }

    /// A hidden layer is there only while it's being worked on: its mask made,
    /// or its crop pulled.
    private static func shows(_ layer: Layer, in request: Request) -> Bool {
        request.look != .without(layer.id) && (!layer.isHidden || layer.id == request.painting || layer.tool == .crop && request.isCropping)
    }

    private static func scaled(_ image: CIImage, by scale: Double) -> CIImage {
        let size = CGSize(width: (image.extent.width * scale).rounded(), height: (image.extent.height * scale).rounded())
        return image.clampedToExtent().transformed(by: CGAffineTransform(scaleX: size.width / image.extent.width, y: size.height / image.extent.height), highQualityDownsample: true)
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    private func draw(_ image: CIImage, _ part: CGRect) -> Picture? {
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        guard let surface = IOSurface(properties: [.width: Int(part.width), .height: Int(part.height), .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]) else { return nil }
        // Or it would be taken for the screen's own colors.
        IOSurfaceSetValue(surface, kIOSurfaceColorSpace, space.name ?? CGColorSpace.displayP3)
        let destination = CIRenderDestination(ioSurface: surface)
        destination.colorSpace = space
        guard let task = try? context.startTask(toRender: image, from: part, to: destination, at: .zero), (try? task.waitUntilCompleted()) != nil else { return nil }
        return Picture(surface: surface)
    }

    /// Everything after the negative, in order.
    private func finish(_ source: CIImage, _ request: Request) -> CIImage {
        guard request.look != .original else { return source }
        var image = source
        for layer in request.edits.layers where Self.shows(layer, in: request) {
            switch layer.tool {
            case .raw: break
            case .crop: if request.painting == nil { image = crop(image, layer, isCut: !request.isCropping) }
            case .frame: if request.painting == nil, !request.isCropping, request.look.hasEdits { image = frame(image, layer) }
            case .adjust, .curves, .details, .color, .film, .vignette: if request.look.hasEdits { image = apply(layer, to: image, showsMask: layer.id == request.painting) }
            }
        }
        return image
    }

    private func apply(_ layer: Layer, to image: CIImage, showsMask: Bool) -> CIImage {
        let done = Kernels.shared.apply(layer, to: image)
        guard !layer.mask.isEmpty, let photo, let mask = painter.mask(for: layer, of: photo.size, over: image.extent) else { return done }
        let blended = Self.blend(done, over: image, where: mask)
        guard showsMask else { return blended }
        let half = mask.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.42), "inputGVector": CIVector(x: 0.42), "inputBVector": CIVector(x: 0.42)])
        return Self.blend(CIImage(color: Self.maskTint).cropped(to: image.extent), over: blended, where: half)
    }

    private static func blend(_ image: CIImage, over back: CIImage, where mask: CIImage) -> CIImage {
        let blend = CIFilter.blendWithMask()
        (blend.inputImage, blend.backgroundImage, blend.maskImage) = (image, back, mask)
        return blend.outputImage?.cropped(to: back.extent) ?? image
    }

    // MARK: Reading

    /// Of a place in the photo: how much red, green and blue, and how light it
    /// is, from 0 to 1 as a curve's line has them.
    public struct Tone: Equatable, Sendable {
        private var levels: [Curve.Channel: Double]

        /// Written as in sRGB, and not yet cut off at black and white: how light
        /// it is comes from before that, as in the kernels.
        init(_ color: SIMD3<Double>) {
            func cut(_ level: Double) -> Double { min(max(level, 0), 1) }
            levels = [.red: cut(color.x), .green: cut(color.y), .blue: cut(color.z), .luminance: cut((color * SIMD3(0.2126, 0.7152, 0.0722)).sum())]
        }

        public subscript(channel: Curve.Channel) -> Double { levels[channel] ?? 0 }
    }

    /// Around a place, of the photo's long side: enough for noise and grain to
    /// even out. And in pixels, for a small photo.
    private static let toneReach: CGFloat = 0.002
    private static let leastToneReach: CGFloat = 2

    /// What a layer is given at a place in the finished picture, from 0 to 1
    /// from its top left. `nil` where there's no photo.
    public func tone(of photo: Photo, _ edits: Edits, under layer: Layer.ID, at place: CGPoint) throws -> Tone? {
        guard let point = Placement(edits, aspect: photo.size.width / photo.size.height).seen(at: place) else { return nil }
        let image = try given(to: layer, photo, edits), extent = image.extent
        let reach = max(Self.leastToneReach, max(extent.width, extent.height) * Self.toneReach)
        let center = CGPoint(x: extent.minX + point.x * extent.width, y: extent.maxY - point.y * extent.height)
        let colors = written(image, CGRect(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2).integral.intersection(extent))
        return colors.isEmpty ? nil : Tone(colors.reduce(.zero, +) / Double(colors.count))
    }

    /// How much there is of each tone, from black to white, for a curve to be
    /// drawn over.
    public struct Histogram: Equatable, Sendable {
        /// Two of a photo's 256 levels in each: any other number would give some
        /// more levels than others, and they'd stand out as a comb.
        static let steps = 128
        private var counts: [Curve.Channel: [Int]] = [:]

        init(_ colors: [SIMD3<Double>]) {
            var red = [Int](repeating: 0, count: Self.steps), green = red, blue = red, luminance = red
            for color in colors {
                let tone = Tone(color)
                func step(_ level: Double) -> Int { min(Int(level * Double(Self.steps)), Self.steps - 1) }
                red[step(tone[.red])] += 1
                green[step(tone[.green])] += 1
                blue[step(tone[.blue])] += 1
                luminance[step(tone[.luminance])] += 1
            }
            counts = [.red: red, .green: green, .blue: blue, .luminance: luminance]
        }

        /// What goes through a curve, as parts of the most there is of a tone,
        /// of any of them. Black and white aren't counted in that: with a lot
        /// cut off there, nothing else would be seen.
        public func heights(for channel: Curve.Channel) -> [(source: Curve.Channel, heights: [Double])] {
            let each = channel.sources.map { ($0, counts[$0] ?? []) }, most = each.flatMap { $1.dropFirst().dropLast() }.max() ?? 0
            return each.map { source, counts in (source, counts.map { most > 0 ? min(Double($0) / Double(most), 1) : min(Double($0), 1) }) }
        }
    }

    /// On the long side: as good as all of them, for how many there are of each.
    private static let histogramSide: CGFloat = 600

    /// Of all a layer is given.
    public func histogram(of photo: Photo, _ edits: Edits, under layer: Layer.ID) throws -> Histogram {
        let image = try given(to: layer, photo, edits)
        let small = Self.scaled(image, by: min(1, Self.histogramSide / max(image.extent.width, image.extent.height)))
        return Histogram(written(small, small.extent))
    }

    /// The photo with only the layers below one. The crop and the frame come
    /// after them all, so it's whole.
    private func given(to layer: Layer.ID, _ photo: Photo, _ edits: Edits) throws -> CIImage {
        turn(to: photo)
        let request = Request(edits.below(layer))
        return try finish(source(photo, request, side: Self.previewSide), request)
    }

    /// Every pixel's color as a curve takes it: see `encoded` in the kernels,
    /// which is what this color space does, past black and white too.
    private func written(_ image: CIImage, _ part: CGRect) -> [SIMD3<Double>] {
        guard part.width >= 1, part.height >= 1 else { return [] }
        let width = Int(part.width), height = Int(part.height)
        var pixels = [SIMD4<Float>](repeating: .zero, count: width * height)
        pixels.withUnsafeMutableBytes { context.render(image, toBitmap: $0.baseAddress!, rowBytes: width * MemoryLayout<SIMD4<Float>>.stride, bounds: part, format: .RGBAf, colorSpace: CGColorSpace(name: CGColorSpace.extendedSRGB)) }
        return pixels.map { SIMD3(Double($0.x), Double($0.y), Double($0.z)) }
    }

    // MARK: Placement

    /// Quarter turns, then perspective, then the small turn. The photo is
    /// made larger by as much as it takes to still cover its own place, so
    /// there are never empty corners to crop around.
    private func crop(_ image: CIImage, _ layer: Layer, isCut: Bool) -> CIImage {
        var image = image
        if let turn = [1: CGImagePropertyOrientation.right, 2: .down, 3: .left][layer.crop.turns] {
            image = image.oriented(turn)
            image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        }
        let extent = image.extent
        let tilt = layer.amount(.vertical) * Placement.furthestTilt * extent.width, swing = layer.amount(.horizontal) * Placement.furthestTilt * extent.height
        if tilt != 0 || swing != 0 {
            let warp = CIFilter.perspectiveTransform()
            warp.inputImage = image
            warp.topLeft = CGPoint(x: extent.minX - max(tilt, 0), y: extent.maxY + max(-swing, 0))
            warp.topRight = CGPoint(x: extent.maxX + max(tilt, 0), y: extent.maxY + max(swing, 0))
            warp.bottomLeft = CGPoint(x: extent.minX - max(-tilt, 0), y: extent.minY - max(-swing, 0))
            warp.bottomRight = CGPoint(x: extent.maxX + max(-tilt, 0), y: extent.minY - max(swing, 0))
            image = warp.outputImage?.cropped(to: extent) ?? image
        }
        let angle = -layer[.straighten] * .pi / 180
        if angle != 0 {
            let w = extent.width, h = extent.height, c = abs(cos(angle)), s = abs(sin(angle))
            let scale = max((w * c + h * s) / w, (w * s + h * c) / h)
            let around = CGAffineTransform(translationX: extent.midX, y: extent.midY).rotated(by: angle).scaledBy(x: scale, y: scale).translatedBy(x: -extent.midX, y: -extent.midY)
            image = image.transformed(by: around).cropped(to: extent)
        }
        guard isCut, layer.crop.rect != Crop.whole else { return image }
        let rect = layer.crop.rect
        let left = (rect.minX * extent.width).rounded(), right = (rect.maxX * extent.width).rounded()
        let top = (rect.minY * extent.height).rounded(), bottom = (rect.maxY * extent.height).rounded()
        let kept = CGRect(x: left, y: extent.height - bottom, width: max(1, right - left), height: max(1, bottom - top))
        return image.cropped(to: kept).transformed(by: CGAffineTransform(translationX: -kept.minX, y: -kept.minY))
    }

    private func frame(_ image: CIImage, _ layer: Layer) -> CIImage {
        let width = (max(image.extent.width, image.extent.height) * layer.amount(.width) * Placement.widestFrame).rounded()
        guard layer.choice > 0, width > 0 else { return image }
        let whole = image.extent.insetBy(dx: -width, dy: -width)
        return image.composited(over: CIImage(color: layer.choice == 1 ? .black : .white).cropped(to: whole))
            .transformed(by: CGAffineTransform(translationX: width, y: width))
    }

    // MARK: Exporting

    /// The finished photo as a project holds it, to be seen without opening it.
    public func preview(_ photo: Photo, _ edits: Edits) throws -> Data? {
        turn(to: photo)
        let request = Request(edits), image = try finish(source(photo, request, side: Self.previewSide), request)
        let small = Self.scaled(image, by: min(1, Self.quickLookSide / max(image.extent.width, image.extent.height)))
        return context.jpegRepresentation(of: small, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!)
    }

    /// JPEG's quality: as large as it takes for nobody to see a difference.
    private static let quality = 0.94
    public static let exportTypes: [UTType] = [.jpeg, .png]

    /// The finished photo as a new file, at the size it was taken. Never over
    /// the photo itself, by whatever name it's called.
    public func export(_ photo: Photo, _ edits: Edits, to url: URL, as type: UTType) throws {
        func identity(_ url: URL) -> (any NSObjectProtocol)? { try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier }
        if let original = identity(photo.url), let target = identity(url), original.isEqual(target) { throw TsubomiError.overOriginal(file: photo.name) }
        turn(to: photo)
        let request = Request(edits)
        let image = try finish(source(photo, request, side: nil), request)
        let file = CGImageSourceCreateWithURL(photo.url as CFURL, nil)
        var properties = file.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
        // In the photo's own colors, so what wasn't touched comes out the
        // same. RAW has none; Display P3 holds what the camera saw.
        var space = CGColorSpace(name: CGColorSpace.displayP3)!
        if !photo.isRaw, let own = file.flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) })?.colorSpace, own.model == .rgb, own.supportsOutput { space = own }
        guard let pixels = context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: space) else { throw TsubomiError.notExported(file: url.lastPathComponent) }
        // When and with what it was taken stays; how it lay and its size are new.
        for key in [kCGImagePropertyRawDictionary, kCGImagePropertyDNGDictionary, kCGImagePropertyMakerCanonDictionary, kCGImagePropertyMakerNikonDictionary,
                    kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyDepth, kCGImagePropertyProfileName, kCGImagePropertyJFIFDictionary] { properties[key] = nil }
        properties[kCGImagePropertyOrientation] = 1
        if var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            properties[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            (exif[kCGImagePropertyExifPixelXDimension], exif[kCGImagePropertyExifPixelYDimension]) = (pixels.width, pixels.height)
            properties[kCGImagePropertyExifDictionary] = exif
        }
        properties[kCGImageDestinationLossyCompressionQuality] = Self.quality
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { throw TsubomiError.notExported(file: url.lastPathComponent) }
        CGImageDestinationAddImage(destination, pixels, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw TsubomiError.notExported(file: url.lastPathComponent) }
        try data.write(to: url, options: .atomic)
    }
}
