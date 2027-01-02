/// What can be done to a photo, one tool a kind of change.
public enum Tool: String, CaseIterable, Identifiable, Sendable {
    case raw, crop, adjust, details, color, curves, film, vignette, frame

    /// Color was "colour" in the first files written, and is still read so.
    static func current(_ name: String) -> String { name.lowercased() == "colour" ? color.rawValue : name }

    public var id: Self { self }
    public var name: String { rawValue.capitalized }

    /// 生 raw, 切 cut, 調 adjust, 細 fine, 色 color, 曲 bend, 銀 silver (as in
    /// silver halide), 陰 shade, 枠 frame.
    public var kanji: String {
        switch self {
        case .raw: "生"
        case .crop: "切"
        case .adjust: "調"
        case .details: "細"
        case .color: "色"
        case .curves: "曲"
        case .film: "銀"
        case .vignette: "陰"
        case .frame: "枠"
        }
    }

    /// The order things are done in: Raw first, the layers, then the crop and
    /// the frame around it, so a new crop never shifts anything else.
    var place: Int {
        switch self {
        case .raw: 0
        case .crop: 2
        case .frame: 3
        case .adjust, .details, .color, .curves, .film, .vignette: 1
        }
    }

    /// There can be many of these, in any order, each with a mask.
    public var isLayer: Bool { place == 1 }

    /// As they're written in the photo's edits, too.
    public var choices: [String] {
        switch self {
        case .film: ["None"] + Film.allCases.map(\.code)
        case .crop: Crop.Ratio.allCases.map(\.name)
        case .frame: ["None", "Black", "White"]
        // What develops it. There's a choice only where a camera has its own.
        case .raw: ["Camera", "macOS"]
        case .adjust, .details, .color, .curves, .vignette: []
        }
    }

    /// What there is to set, top to bottom. A curve's points are its layer's,
    /// and the choice above them is of a channel.
    public var items: [Item] {
        switch self {
        case .raw: dials(.exposure, .recovery, .kelvin, .tint, .noise, .rawSharpness) + [.choice]
        case .crop: [.choice] + dials(.straighten, .vertical, .horizontal)
        case .adjust: dials(.brightness, .contrast, .saturation, .ambiance, .highlights, .shadows, .temperature)
        case .details: dials(.structure, .sharpness)
        case .color: [.tint(.highlights), .tint(.shadows), .tint(.midtones)] + dials(.balance)
        case .curves: [.choice]
        case .film: [.choice] + dials(.strength, .grainOpacity, .grainSize, .grainTexture)
        case .vignette: dials(.vignette, .vignetteSize)
        case .frame: [.choice] + dials(.width)
        }
    }

    private func dials(_ dials: Dial...) -> [Item] { dials.map(Item.dial) }
}

/// One thing to set in a tool.
public enum Item: Hashable, Sendable {
    case choice
    case tint(Zone)
    case dial(Dial)
    /// Of a curve, from the left.
    case point(Curve.Channel, Int)
}

/// Which part of the light a tint goes to.
public enum Zone: String, CaseIterable, Sendable {
    case shadows, midtones, highlights

    public var name: String { rawValue.capitalized }
}

/// A setting with a number.
public enum Dial: String, CaseIterable, Sendable {
    case exposure, recovery, kelvin, tint, noise, rawSharpness
    case straighten, vertical, horizontal
    case brightness, contrast, saturation, ambiance, highlights, shadows, temperature
    case structure, sharpness
    case balance
    case strength, grainOpacity, grainSize, grainTexture
    case vignette, vignetteSize
    case width
    case maskSize, maskSoftness, maskStrength

    public var name: String {
        switch self {
        case .recovery: "Highlight recovery"
        case .kelvin: "Temperature"
        case .noise: "Noise reduction"
        case .rawSharpness: "Sharpening"
        case .grainOpacity: "Opacity"
        case .grainSize, .vignetteSize, .maskSize: "Size"
        case .grainTexture: "Texture"
        case .maskSoftness: "Softness"
        case .maskStrength, .vignette: "Strength"
        default: rawValue.capitalized
        }
    }

    public var range: ClosedRange<Double> {
        switch self {
        case .exposure: -3...3
        case .kelvin: 2000...12000
        case .straighten: -45...45
        case .recovery, .noise, .rawSharpness, .sharpness, .strength, .grainOpacity, .grainSize, .grainTexture,
             .vignetteSize, .width, .maskSize, .maskSoftness, .maskStrength: 0...100
        default: -100...100
        }
    }

    /// Where it does nothing, or what it's at before anyone touches it. A RAW
    /// file has its own for some: see `Photo.rests`.
    public var rest: Double {
        switch self {
        case .kelvin: 5500
        case .strength, .maskStrength: 100
        case .grainSize, .grainTexture, .vignetteSize, .maskSoftness: 50
        case .maskSize: 30
        case .width: 20
        default: 0
        }
    }

    public var step: Double {
        switch self {
        case .exposure: 0.05
        case .kelvin: 50
        case .straighten: 0.1
        default: 1
        }
    }

    /// Values worth stopping at on the way: quarters, whole stops of exposure,
    /// and the light of a bulb, a tube, the sun, clouds and shade. Straightening
    /// has none, since any angle is as good as another. None too near where it
    /// rests, which is one of its own.
    public func marks(rest: Double) -> [Double] {
        let marks: [Double] = switch self {
        case .exposure: [-2, -1, 1, 2]
        case .kelvin: [3200, 4000, 5500, 6500, 7500]
        case .straighten: []
        default: range.lowerBound < 0 ? [-75, -50, -25, 25, 50, 75] : [25, 50, 75]
        }
        let near = (range.upperBound - range.lowerBound) * 0.06
        return marks.filter { abs($0 - rest) >= near }
    }

    /// The nearest value it can have.
    public func settled(_ value: Double) -> Double {
        let steps = (min(max(value, range.lowerBound), range.upperBound) / step).rounded()
        // Back to the number as it's written: 3 steps of 0.1 are 0.3, not
        // 0.30000000000000004, or a value put back by hand isn't at rest.
        return (steps * step * 1000).rounded() / 1000
    }

    public func text(_ value: Double) -> String {
        // A real minus, as wide as the plus it takes turns with.
        let sign = value < 0 ? "\u{2212}" : range.lowerBound < 0 && value > 0 ? "+" : ""
        let size = abs(value)
        return switch self {
        case .exposure: sign + size.formatted(.number.precision(.fractionLength(2)))
        case .kelvin: "\(Int(value)) K"
        case .straighten: sign + size.formatted(.number.precision(.fractionLength(1))) + "°"
        default: sign + "\(Int(size.rounded()))"
        }
    }
}
