import CoreImage
import Synchronization
import TsubomiCore

/// What Core Image has no filter for.
///
/// Compiled from text when first used: a package can't build Core Image's
/// kernels ahead of time without flags SwiftPM won't take.
///
/// Each by itself. Core Image can mistake one kernel for another compiled from
/// the same text, and then draws nothing, without an error: a circular mask
/// after a linear one, or a vignette after a color. All at once they take a
/// second, the first time ever; from then on macOS has them.
struct Kernels: Sendable {
    static let shared = Kernels()

    private let all: [String: CIColorKernel]

    private init() {
        let texts = Self.kernels.components(separatedBy: "[[stitchable]]").dropFirst().map { "\(Self.helpers)\nextern \"C\" { namespace coreimage {\n[[stitchable]]\($0)\n} }" }
        let compiled = Mutex<[String: CIColorKernel]>([:])
        DispatchQueue.concurrentPerform(iterations: texts.count) { index in
            do {
                for case let kernel as CIColorKernel in try CIKernel.kernels(withMetalString: texts[index]) { compiled.withLock { $0[kernel.name] = kernel } }
            } catch {
                fatalError("A kernel doesn't compile: \(error)")
            }
        }
        all = compiled.withLock { $0 }
    }

    private func run(_ name: String, over image: CIImage, _ arguments: [Any]) -> CIImage {
        all[name]?.apply(extent: image.extent, arguments: [image] + arguments) ?? image
    }

    // MARK: The tools

    /// Every size is a part of the photo's long side, so a preview, a corner
    /// seen close up and the exported file all look the same.
    private func blurred(_ image: CIImage, _ part: CGFloat) -> CIImage {
        image.clampedToExtent().applyingGaussianBlur(sigma: max(image.extent.width, image.extent.height) * part).cropped(to: image.extent)
    }

    func apply(_ layer: Layer, to image: CIImage) -> CIImage {
        let extent = image.extent, long = max(extent.width, extent.height)
        switch layer.tool {
        case .adjust:
            return run("adjust", over: image, [blurred(image, 0.02), layer.amount(.brightness), layer.amount(.contrast), layer.amount(.saturation), layer.amount(.ambiance),
                                               layer.amount(.highlights), layer.amount(.shadows), layer.amount(.temperature)])
        case .curves:
            let done = run("curves", over: image, [image.curved(layer.tones), layer.white]), line = layer[.luminance]
            guard !line.isStraight else { return done }
            let greys = run("greys", over: done, []).curved { Array(repeating: line.value(at: $0), count: 3) }
            return run("luminance", over: done, [greys, line.value(at: 1)])
        case .details:
            return run("details", over: image, [blurred(image, 0.012), blurred(image, 0.0006), layer.amount(.structure), layer.amount(.sharpness)])
        case .color:
            let tints = [Zone.shadows, .midtones, .highlights].map { CIVector(cgPoint: layer[$0]) }
            return run("grade", over: image, [tints[0], tints[1], tints[2], layer.amount(.balance)])
        case .film:
            var image = image
            if let film = layer.film, layer[.strength] > 0 { image = run("film", over: image, [FilmColors.apply(film, to: image), layer.amount(.strength)]) }
            guard layer[.grainOpacity] > 0 else { return image }
            return run("grain", over: image, [layer.amount(.grainOpacity), long / 1500 * (0.6 + layer.amount(.grainSize) * 2.4), layer.amount(.grainTexture)])
        case .vignette:
            return run("vignette", over: image, [place(layer.center, in: extent), CIVector(x: extent.width / 2, y: extent.height / 2),
                                                 layer.amount(.vignette), layer.amount(.vignetteSize)])
        case .raw, .crop, .frame:
            return image
        }
    }

    // MARK: Masks

    /// All of them together.
    func mask(_ shapes: [Mask.Shape], over extent: CGRect) -> CIImage? {
        let each = shapes.compactMap { mask($0, over: extent) }
        return each.dropFirst().reduce(each.first) { all, next in all.map { run("joined_mask", over: $0, [next]) } }
    }

    /// Drawn here and not on a canvas: with only 256 greys a slow fade over an
    /// even sky would show its steps.
    private func mask(_ shape: Mask.Shape, over extent: CGRect) -> CIImage? {
        switch shape {
        case .linear(let linear):
            return all["linear_mask"]?.apply(extent: extent, arguments: [place(linear.from, in: extent), place(linear.to, in: extent)])
        case .circle(let circle):
            return all["circle_mask"]?.apply(extent: extent, arguments: [place(circle.center, in: extent), circle.radius * max(extent.width, extent.height), circle.softness, circle.isOutside ? 1 : 0])
        }
    }

    /// The same strokes over nothing and over everything are the least and the
    /// most they leave of whatever is under them.
    func painted(_ shapes: CIImage, least: CIImage, most: CIImage) -> CIImage { run("painted_mask", over: shapes, [least, most]) }

    private func place(_ point: CGPoint, in extent: CGRect) -> CIVector { CIVector(x: extent.minX + point.x * extent.width, y: extent.maxY - point.y * extent.height) }

    /// Brings what's brighter than white back below it.
    func recover(_ image: CIImage, by amount: Double) -> CIImage { run("recover", over: image, [amount]) }

    // MARK: Text

    private static let helpers = """
    #include <CoreImage/CoreImage.h>
    using namespace metal;

    // Working in what the eye sees rather than in light, and back.
    static float3 seen(float3 c) { return sign(c) * pow(abs(c), 1.0 / 2.2); }
    static float3 light(float3 c) { return sign(c) * pow(abs(c), 2.2); }
    // The same as the films were measured in, to the letter.
    static float3 encoded(float3 c) { float3 a = abs(c); return sign(c) * select(1.055 * pow(a, 1 / 2.4) - 0.055, a * 12.92, a < 0.0031308); }
    static float3 decoded(float3 c) { float3 a = abs(c); return sign(c) * select(pow((a + 0.055) / 1.055, 2.4), a / 12.92, a < 0.04045); }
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
    // A point of the wheel as a push of the three colors that keeps the
    // brightness: red to the right, green and blue a third of the way round.
    static float3 push(float2 p) {
        float3 c = float3(p.x, dot(p, float2(-0.5, 0.866)), dot(p, float2(-0.5, -0.866)));
        return c - luma(c);
    }
    """

    private static let kernels = """
    [[stitchable]] float4 adjust(sample_t s, sample_t blurred, float brightness, float contrast, float saturation, float ambiance,
                                 float highlights, float shadows, float warmth) {
        float3 c = s.rgb;
        // By how light the surroundings are, not the pixel: edges stay crisp.
        float l = luma(seen(max(blurred.rgb, 0.0)));
        float stops = highlights * smoothstep(0.35, 1.0, l) * 1.3 + shadows * (1 - smoothstep(0.0, 0.6, l)) * 1.5 + ambiance * (0.5 - l) * 1.2;
        c *= exp2(stops);
        float3 warm = float3(1 + 0.30 * warmth, 1.0, 1 - 0.34 * warmth);
        c *= warm / luma(warm);
        c = seen(c);
        c = sign(c) * pow(abs(c), exp2(-brightness * 0.9));
        float3 curved = select(1 - 2 * (1 - c) * (1 - c), 2 * c * c, c < 0.5);
        // Past white and below black, where there's only more of the same color.
        curved = select(curved, c, c < 0 || c > 1);
        c = contrast > 0 ? mix(c, curved, contrast) : mix(c, float3(0.5), -contrast * 0.55);
        c = mix(float3(luma(c)), c, max(0.0, 1 + saturation + ambiance * 0.3));
        return float4(light(c), s.a);
    }

    // Curves know what's between black and white. What's lighter than white
    // stays so, for another layer to bring back, unless white was made darker:
    // then nothing is to be lighter than it, in any color, or what is would
    // have another tint than white's.
    [[stitchable]] float4 curves(sample_t s, sample_t curved, float3 white) {
        float3 c = encoded(s.rgb);
        return float4(decoded(encoded(curved.rgb) + min(c, 0.0) + (any(white < 1) ? float3(0) : max(c - 1, 0.0))), s.a);
    }

    // How light each place is, for a curve to change.
    [[stitchable]] float4 greys(sample_t s) { return float4(decoded(float3(luma(encoded(s.rgb)))), s.a); }

    // As light as the curve says, and the same color. Where that would go past
    // black or white there's less of the color, not another one.
    [[stitchable]] float4 luminance(sample_t s, sample_t curved, float white) {
        float3 c = encoded(s.rgb);
        float l = luma(c), next = encoded(curved.rgb).g + min(l, 0.0) + (white < 1 ? 0.0 : max(l - 1, 0.0));
        float low = min(c.r, min(c.g, c.b)), high = max(c.r, max(c.g, c.b));
        float least = min(low, 0.0), most = white < 1 ? 1.0 : max(high, 1.0);
        float room = min((next - least) / max(l - low, 1e-4), (most - next) / max(high - l, 1e-4));
        return float4(decoded(next + (c - l) * saturate(room)), s.a);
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

    // A film knows the colors of sRGB. One beyond them is changed as much as
    // the nearest it knows, so that it stays as vivid as it was.
    [[stitchable]] float4 film(sample_t s, sample_t filmed, float strength) {
        float3 c = encoded(s.rgb);
        return float4(decoded(c + (encoded(filmed.rgb) - saturate(c)) * strength), s.a);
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

    // Both fade as an S, as the brush does.
    [[stitchable]] float4 linear_mask(float2 from, float2 to, destination dest) {
        float2 way = to - from;
        float t = dot(dest.coord() - from, way) / max(dot(way, way), 1.0);
        return float4(float3(1 - smoothstep(0.0, 1.0, t)), 1);
    }

    [[stitchable]] float4 circle_mask(float2 center, float radius, float softness, float outside, destination dest) {
        float inside = 1 - smoothstep(min(1 - softness, 0.99), 1.0, length(dest.coord() - center) / max(radius, 1.0));
        return float4(float3(mix(inside, 1 - inside, outside)), 1);
    }

    // Where two fades cross there's more than either, and no crease: taking the
    // stronger of the two would leave a line down the middle.
    [[stitchable]] float4 joined_mask(sample_t s, sample_t other) { return 1 - (1 - s) * (1 - other); }

    [[stitchable]] float4 painted_mask(sample_t s, sample_t least, sample_t most) { return clamp(s, least, most); }

    // Everything over the knee is squeezed into what's left below white, by
    // the brightest of the three so that colors keep their hue.
    [[stitchable]] float4 recover(sample_t s, float amount) {
        float knee = mix(1.0, 0.45, amount), room = 1.02 - knee;
        float m = max(max(s.r, s.g), s.b);
        if (m <= knee) return s;
        float squeezed = knee + room * (1 - exp(-(m - knee) / room));
        return float4(s.rgb * mix(1.0, squeezed / m, saturate(amount * 4)), s.a);
    }
    """
}
