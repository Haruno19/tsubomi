import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO

/// Enough rendering for the sliders to feel real. The app's own will be
/// measured and tuned; these are first guesses, and the films do nothing yet.
actor Darkroom {
    private let context = CIContext(options: [.workingFormat: CIFormat.RGBAh])
    /// Compiled from text when first needed: a package can't build Core
    /// Image's kernels ahead of time without flags SwiftPM won't take.
    private let kernels: [String: CIColorKernel] = {
        do {
            let all = try CIKernel.kernels(withMetalString: Darkroom.source)
            return Dictionary(uniqueKeysWithValues: all.compactMap { kernel in (kernel as? CIColorKernel).map { (kernel.name, $0) } })
        } catch {
            fatalError("The kernels don't compile: \(error)")
        }
    }()

    func render(_ photo: CGImage, _ layers: [Layer], compare: Model.Compare, painting: Layer.ID?, isRaw: Bool) -> CGImage? {
        let source = CIImage(cgImage: photo)
        var image = source
        for layer in layers where compare != .original {
            if layer.tool == .raw, !isRaw { continue }
            // Without its edits the photo keeps its shape, so nothing jumps.
            if compare == .sameCrop, layer.tool.place < 2 { continue }
            // The mask is painted on the whole photo.
            if painting != nil, !layer.tool.isLayer, layer.tool != .raw { continue }
            let done = apply(layer, to: image)
            guard layer.tool.isLayer, !layer.strokes.isEmpty, let mask = mask(layer.strokes, over: image.extent) else {
                image = done
                continue
            }
            let blend = CIFilter.blendWithMask()
            (blend.inputImage, blend.backgroundImage, blend.maskImage) = (done, image, mask)
            image = blend.outputImage?.cropped(to: image.extent) ?? done
            if layer.id == painting {
                let tint = CIImage(color: CIColor(red: 0.9, green: 0.35, blue: 0.5)).cropped(to: image.extent)
                let half = mask.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.42), "inputGVector": CIVector(x: 0.42), "inputBVector": CIVector(x: 0.42)])
                (blend.inputImage, blend.backgroundImage, blend.maskImage) = (tint, image, half)
                image = blend.outputImage?.cropped(to: image.extent) ?? image
            }
        }
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        return context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: space)
    }

    // MARK: Layers

    private func apply(_ layer: Layer, to image: CIImage) -> CIImage {
        let extent = image.extent, long = max(extent.width, extent.height)
        func run(_ name: String, _ arguments: [Any]) -> CIImage { kernels[name]?.apply(extent: extent, arguments: arguments)?.cropped(to: extent) ?? image }
        func blurred(_ radius: CGFloat) -> CIImage { image.clampedToExtent().applyingGaussianBlur(sigma: long * radius).cropped(to: extent) }

        switch layer.tool {
        case .raw:
            let warmth = (layer[.kelvin] - Dial.kelvin.rest) / 5000
            let exposed = run("adjust", [image, blurred(0.02), 0, 0, 0, 0, -layer.amount(.recovery), 0, warmth, layer[.exposure], layer.amount(.tint)])
            return exposed.applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": layer.amount(.noise) * 0.06, "inputSharpness": layer.amount(.rawSharpness)])
        case .adjust:
            return run("adjust", [image, blurred(0.02), layer.amount(.brightness), layer.amount(.contrast), layer.amount(.saturation), layer.amount(.ambiance),
                                  layer.amount(.highlights), layer.amount(.shadows), layer.amount(.temperature), 0, 0])
        case .details:
            return run("details", [image, blurred(0.012), blurred(0.0009), layer.amount(.structure), layer.amount(.sharpness)])
        case .colour:
            let tints = layer.tints.map { CIVector(x: $0.x, y: $0.y) }
            return run("grade", [image, tints[0], tints[1], tints[2], layer.amount(.balance)])
        case .film:
            return run("grain", [image, layer.amount(.grainOpacity), long / 1500 * (0.6 + layer.amount(.grainSize) * 2.4), layer.amount(.grainTexture)])
        case .vignette:
            let half = CIVector(x: extent.width / 2, y: extent.height / 2)
            return run("vignette", [image, CIVector(x: extent.midX, y: extent.midY), half, layer.amount(.vignette), layer.amount(.vignetteSize)])
        case .crop:
            return crop(image, layer)
        case .frame:
            guard layer.choice > 0 else { return image }
            let color = layer.choice == 1 ? CIColor.black : CIColor.white
            let width = (long * layer.amount(.width) * 0.25).rounded()
            return image.composited(over: CIImage(color: color).cropped(to: extent.insetBy(dx: -width, dy: -width)))
        }
    }

    private func crop(_ image: CIImage, _ layer: Layer) -> CIImage {
        let extent = image.extent
        var image = image
        let tilt = layer.amount(.vertical) * 0.22 * extent.width, turn = layer.amount(.horizontal) * 0.22 * extent.height
        if tilt != 0 || turn != 0 {
            // Corners only move outwards, so the photo still covers its place.
            let warp = CIFilter.perspectiveTransform()
            warp.inputImage = image
            warp.topLeft = CGPoint(x: extent.minX - max(tilt, 0), y: extent.maxY + max(-turn, 0))
            warp.topRight = CGPoint(x: extent.maxX + max(tilt, 0), y: extent.maxY + max(turn, 0))
            warp.bottomLeft = CGPoint(x: extent.minX - max(-tilt, 0), y: extent.minY - max(-turn, 0))
            warp.bottomRight = CGPoint(x: extent.maxX + max(-tilt, 0), y: extent.minY - max(turn, 0))
            image = warp.outputImage?.cropped(to: extent) ?? image
        }
        let angle = -layer[.straighten] * .pi / 180
        if angle != 0 {
            let w = extent.width, h = extent.height, c = abs(cos(angle)), s = abs(sin(angle))
            let scale = max((w * c + h * s) / w, (w * s + h * c) / h)
            let around = CGAffineTransform(translationX: extent.midX, y: extent.midY).rotated(by: angle).scaledBy(x: scale, y: scale).translatedBy(x: -extent.midX, y: -extent.midY)
            image = image.transformed(by: around).cropped(to: extent)
        }
        let ratios: [CGFloat] = [extent.width / extent.height, 1, 4 / 5, 3 / 2, 16 / 9]
        let ratio = ratios[layer.choice]
        let size = extent.width / extent.height > ratio ? CGSize(width: extent.height * ratio, height: extent.height) : CGSize(width: extent.width, height: extent.width / ratio)
        return image.cropped(to: CGRect(x: extent.midX - size.width / 2, y: extent.midY - size.height / 2, width: size.width, height: size.height).integral.intersection(extent))
    }

    // MARK: Masks

    /// Soft dabs along each stroke, at a size that's quick to draw.
    private func mask(_ strokes: [Stroke], over extent: CGRect) -> CIImage? {
        let scale = 640 / max(extent.width, extent.height)
        let size = CGSize(width: (extent.width * scale).rounded(), height: (extent.height * scale).rounded())
        guard let canvas = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.linearGray)!, bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        canvas.setFillColor(gray: 0, alpha: 1)
        canvas.fill(CGRect(origin: .zero, size: size))
        for stroke in strokes {
            let radius = 8 + stroke.size * 110
            let gray: CGFloat = stroke.isErasing ? 0 : 1
            let colors = [CGColor(gray: gray, alpha: stroke.strength), CGColor(gray: gray, alpha: 0)] as CFArray
            guard let dab = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.linearGray), colors: colors, locations: [min(1 - stroke.softness, 0.98), 1]) else { continue }
            var last: CGPoint?
            for point in stroke.points.map({ CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height) }) {
                // Close enough together to make a line.
                let steps = last.map { max(1, Int(hypot(point.x - $0.x, point.y - $0.y) / (radius * 0.25))) } ?? 1
                let from = last ?? point
                for step in 1...steps {
                    let t = CGFloat(step) / CGFloat(steps)
                    let center = CGPoint(x: from.x + (point.x - from.x) * t, y: from.y + (point.y - from.y) * t)
                    canvas.setBlendMode(stroke.isErasing ? .normal : .lighten)
                    canvas.drawRadialGradient(dab, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
                }
                last = point
            }
        }
        return canvas.makeImage().map {
            CIImage(cgImage: $0).transformed(by: CGAffineTransform(scaleX: extent.width / size.width, y: extent.height / size.height))
                .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY)).cropped(to: extent)
        }
    }

    // MARK: Photos

    /// Any picture macOS can read, at a size that keeps the sketch quick.
    nonisolated static func read(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2000,
        ] as CFDictionary)
    }

    nonisolated static func longSide(of url: URL) -> CGFloat {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return 0 }
        return max(properties[kCGImagePropertyPixelWidth] as? CGFloat ?? 0, properties[kCGImagePropertyPixelHeight] as? CGFloat ?? 0)
    }

    /// Hills at dusk, for when there's no photo.
    nonisolated static func madeUp() -> CGImage {
        let size = CGSize(width: 1500, height: 1000)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let canvas = CGContext(data: nil, width: 1500, height: 1000, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        }
        let sky = CGGradient(colorsSpace: space, colors: [color(0xF2C48D), color(0xD98F86), color(0x6F7FA3), color(0x33486B)] as CFArray, locations: [0, 0.3, 0.7, 1])!
        canvas.drawLinearGradient(sky, start: CGPoint(x: 0, y: 380), end: CGPoint(x: 0, y: size.height), options: [.drawsBeforeStartLocation])
        let glow = CGGradient(colorsSpace: space, colors: [color(0xFFF3D6), color(0xFFE2AE, 0.55), color(0xFFD9A0, 0)] as CFArray, locations: [0, 0.16, 1])!
        canvas.drawRadialGradient(glow, startCenter: CGPoint(x: 1010, y: 540), startRadius: 0, endCenter: CGPoint(x: 1010, y: 540), endRadius: 330, options: [])
        for (index, hex) in [UInt32(0x8C7C8F), 0x5F6480, 0x3D4A5C, 0x232F33, 0x12191A].enumerated() {
            let base = 470 - CGFloat(index) * 95, wave = CGFloat(index) * 1.7
            canvas.move(to: .zero)
            for x in stride(from: CGFloat(0), through: size.width, by: 4) {
                let ridge = sin(x / 210 + wave) * 48 + sin(x / 83 + wave * 2.3) * 20 + sin(x / 17 + wave * 5) * CGFloat(index) * 1.6
                canvas.addLine(to: CGPoint(x: x, y: base + ridge))
            }
            canvas.addLine(to: CGPoint(x: size.width, y: 0))
            canvas.setFillColor(color(hex))
            canvas.fillPath()
        }
        return canvas.makeImage()!
    }

    // MARK: Kernels

    private static let source = """
    #include <CoreImage/CoreImage.h>
    using namespace metal;

    // Working in what the eye sees rather than in light, and back.
    static float3 seen(float3 c) { return sign(c) * pow(abs(c), 1.0 / 2.2); }
    static float3 light(float3 c) { return sign(c) * pow(abs(c), 2.2); }
    static float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
    // Without a sine: those show as streaks over an even sky.
    static float speck(float2 p) {
        float3 q = fract(float3(p.xyx) * 0.1031);
        q += dot(q, q.yzx + 33.33);
        return fract((q.x + q.y) * q.z);
    }
    static float mist(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3 - 2 * f);
        return mix(mix(speck(i), speck(i + float2(1, 0)), f.x), mix(speck(i + float2(0, 1)), speck(i + float2(1, 1)), f.x), f.y);
    }
    // A point of the wheel as a push of the three colours that keeps the
    // brightness: red to the right, green and blue a third of the way round.
    static float3 push(float2 p) {
        float3 c = float3(p.x, dot(p, float2(-0.5, 0.866)), dot(p, float2(-0.5, -0.866)));
        return c - luma(c);
    }

    extern "C" { namespace coreimage {

    [[stitchable]] float4 adjust(sample_t s, sample_t blurred, float brightness, float contrast, float saturation, float ambiance,
                                 float highlights, float shadows, float warmth, float exposure, float tint) {
        float3 c = s.rgb * exp2(exposure);
        float l = luma(seen(blurred.rgb * exp2(exposure)));
        float stops = highlights * smoothstep(0.35, 1.0, l) * 1.3 + shadows * (1 - smoothstep(0.0, 0.6, l)) * 1.5 + ambiance * (0.5 - l) * 1.2;
        c *= exp2(stops);
        float3 warm = float3(1 + 0.30 * warmth, 1 - 0.16 * tint, 1 - 0.34 * warmth);
        c *= warm / luma(warm);
        c = seen(c);
        c = sign(c) * pow(abs(c), exp2(-brightness * 0.9));
        float3 curved = select(1 - 2 * (1 - c) * (1 - c), 2 * c * c, c < 0.5);
        curved = select(curved, c, c > 1);
        c = contrast > 0 ? mix(c, curved, contrast) : mix(c, float3(0.5), -contrast * 0.55);
        c = mix(float3(luma(c)), c, max(0.0, 1 + saturation + ambiance * 0.3));
        return float4(light(c), s.a);
    }

    [[stitchable]] float4 details(sample_t s, sample_t wide, sample_t fine, float structure, float sharpness) {
        float3 c = seen(s.rgb);
        float l = luma(c);
        float broad = l - luma(seen(wide.rgb)), edge = l - luma(seen(fine.rgb));
        // Less where there's no room left above or below.
        float room = 4 * saturate(l) * (1 - saturate(l)) * 0.75 + 0.25;
        c += broad * structure * 1.1 * room + edge * sharpness * 2.2;
        return float4(light(c), s.a);
    }

    [[stitchable]] float4 grade(sample_t s, float2 low, float2 mid, float2 high, float balance) {
        float3 c = seen(s.rgb);
        float l = saturate(luma(c) + balance * 0.3);
        float dark = 1 - smoothstep(0.0, 0.55, l), bright = smoothstep(0.45, 1.0, l);
        c += (push(low) * dark + push(mid) * (1 - dark - bright) + push(high) * bright) * 0.28;
        return float4(light(c), s.a);
    }

    [[stitchable]] float4 grain(sample_t s, float opacity, float size, float texture, destination dest) {
        float2 p = dest.coord() / size;
        float soft = mist(p) + mist(p * 2.1 + 17) * 0.5 - 0.75;
        float hard = speck(floor(p * 1.6)) - 0.5;
        float n = mix(soft, hard, texture);
        float3 c = seen(s.rgb);
        float l = saturate(luma(c));
        c += n * opacity * 0.42 * (0.35 + 2.6 * l * (1 - l));
        return float4(light(c), s.a);
    }

    [[stitchable]] float4 vignette(sample_t s, float2 center, float2 half_size, float strength, float size, destination dest) {
        float2 p = (dest.coord() - center) / half_size;
        float reach = 0.35 + size * 0.9;
        float edge = smoothstep(reach * 0.55, reach * 0.55 + 0.95, length(p));
        return float4(s.rgb * exp2(strength * 3.0 * edge), s.a);
    }

    } }
    """
}
