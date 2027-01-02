import CoreGraphics
import Foundation

/// A touch of the brush, from press to release.
public struct Stroke: Equatable, Sendable {
    /// From 0 to 1, from the photo's top left.
    public var points: [CGPoint]
    /// Of the photo's long side.
    public var radius: Double
    /// All from 0 to 1.
    public var softness: Double
    public var strength: Double
    public var isErasing: Bool

    public init(points: [CGPoint] = [], radius: Double, softness: Double, strength: Double, isErasing: Bool) {
        self.points = points
        self.radius = radius
        self.softness = softness
        self.strength = strength
        self.isErasing = isErasing
    }
}

/// Where a layer applies; everywhere when empty.
public struct Mask: Equatable, Sendable {
    /// Wherever any of them is. The brush adds to them all and erases from them
    /// all, so what was erased stays so when one is moved, or another is made.
    public var shapes: [Shape]
    /// In the order they were made.
    public var strokes: [Stroke]

    public init(_ shapes: Shape..., strokes: [Stroke] = []) { (self.shapes, self.strokes) = (shapes, strokes) }

    public var isEmpty: Bool { shapes.isEmpty && strokes.isEmpty }

    public enum Shape: Equatable, Sendable {
        case linear(Linear)
        case circle(Circle)

        /// Where it applied it doesn't, and where it didn't it does.
        public var flipped: Shape {
            switch self {
            case .linear(let linear): return .linear(Linear(from: linear.to, to: linear.from))
            case .circle(var circle):
                circle.isOutside.toggle()
                return .circle(circle)
            }
        }
    }

    /// All of the layer up to a line through `from`, and none past one through
    /// `to`. From 0 to 1, from the photo's top left.
    public struct Linear: Equatable, Sendable {
        public var from: CGPoint
        public var to: CGPoint

        public init(from: CGPoint, to: CGPoint) { (self.from, self.to) = (from, to) }
    }

    public struct Circle: Equatable, Sendable {
        /// From 0 to 1, from the photo's top left.
        public var center: CGPoint
        /// Of the photo's long side.
        public var radius: Double
        /// How much of the radius it fades along, from 0 to 1.
        public var softness: Double
        public var isOutside: Bool

        public init(center: CGPoint, radius: Double, softness: Double = 0.5, isOutside: Bool = false) {
            (self.center, self.radius, self.softness, self.isOutside) = (center, radius, softness, isOutside)
        }
    }
}

/// One use of a tool, with everything it's set to.
public struct Layer: Identifiable, Equatable, Sendable {
    public private(set) var id: UUID
    public let tool: Tool
    /// Kept as it is and left out of the photo.
    public var isHidden = false
    /// Only what isn't at rest.
    public internal(set) var values: [Dial: Double] = [:]
    /// Of `tool.choices`.
    public var choice = 0
    /// Which color, by the direction from the middle, and how much of it.
    public private(set) var tints: [Zone: CGPoint] = [:]
    public var mask = Mask()
    public var crop = Crop()
    /// Only what was changed. The three colors' own come before the one
    /// for all, and the luminance's after.
    public private(set) var curves: [Curve.Channel: Curve] = [:]
    /// Of the vignette, in the whole photo: from 0 to 1, from the top left.
    public var center = middle
    public static let middle = CGPoint(x: 0.5, y: 0.5)

    public init(_ tool: Tool, _ values: [Dial: Double] = [:], choice: Int = 0) {
        id = UUID()
        self.tool = tool
        self.values = values
        self.choice = choice
    }

    public subscript(dial: Dial) -> Double { values[dial] ?? dial.rest }

    /// `rest` is the photo's own, where it has one.
    public mutating func set(_ dial: Dial, to value: Double, rest: Double? = nil) {
        let value = dial.settled(value)
        values[dial] = value == dial.settled(rest ?? dial.rest) ? nil : value
    }

    public mutating func reset(_ dial: Dial) { values[dial] = nil }

    public subscript(zone: Zone) -> CGPoint {
        get { tints[zone] ?? .zero }
        set { tints[zone] = newValue == .zero ? nil : newValue }
    }

    public subscript(channel: Curve.Channel) -> Curve {
        get { curves[channel] ?? Curve() }
        set { curves[channel] = newValue == Curve() ? nil : newValue }
    }

    /// From -1 to 1, or from 0.
    public func amount(_ dial: Dial) -> Double { self[dial] / 100 }

    /// None when there's only grain.
    public var film: Film? { tool == .film && choice > 0 ? Film.allCases[choice - 1] : nil }

    /// Grain comes with a film, always at the same settings and never at the
    /// film's own, and goes with it if nobody has touched it since.
    public mutating func choose(_ film: Film?) {
        guard tool == .film else { return }
        let grain: [Dial] = [.grainOpacity, .grainSize, .grainTexture], isUsual = values.filter { grain.contains($0.key) } == [.grainOpacity: Self.usualGrain]
        if self.film == nil, film != nil, self[.grainOpacity] == 0 { set(.grainOpacity, to: Self.usualGrain) }
        if film == nil {
            if isUsual { reset(.grainOpacity) }
            reset(.strength)
        }
        choice = film.flatMap(Film.allCases.firstIndex).map { $0 + 1 } ?? 0
    }

    public static let usualGrain = 25.0

    /// Everything the arrows go through, top to bottom, and then a curve's
    /// points from the left.
    public func items(of channel: Curve.Channel) -> [Item] {
        tool.items + (tool == .curves ? self[channel].points.indices.map { .point(channel, $0) } : [])
    }

    public var ratio: Crop.Ratio { Crop.Ratio(rawValue: choice) ?? .free }

    /// It was opened and nothing was done with it. A mask alone counts, or it
    /// would go away while its layer is still being thought about.
    public var isUntouched: Bool { values.isEmpty && choice == 0 && tints.isEmpty && mask.isEmpty && crop == Crop() && curves.values.allSatisfy(\.isStraight) && center == Self.middle }

    /// The same settings, mask and all, as a layer of its own.
    var copy: Layer {
        var copy = self
        copy.id = UUID()
        return copy
    }

    /// Two that do nothing would be one too many.
    public var canBeDuplicated: Bool { tool.isLayer && !isUntouched }

    /// What it does, in the few words there's room for.
    public var summary: String {
        var words: [String] = []
        if tool == .crop {
            if ratio != .free { words.append(crop.isSideways ? ratio.sidewaysName : ratio.name) } else if crop.rect != Crop.whole { words.append("Free") }
            if crop.turns != 0 { words.append("Turned \(crop.turns == 3 ? "\u{2212}90" : "\(crop.turns * 90)")°") }
        } else if choice > 0 {
            words.append(film?.name ?? tool.choices[choice])
        }
        for channel in Curve.Channel.allCases {
            let curve = self[channel], moved = curve.points.indices.filter(curve.isMoved).map { curve.points[$0].tones }
            if let first = moved.first { words += [(channel == .all ? "" : channel.name + " ") + first] + moved.dropFirst() }
        }
        words += Zone.allCases.filter { tints[$0] != nil }.map(\.name)
        for case .dial(let dial) in tool.items where values[dial] != nil {
            // Away from its section "Opacity" says nothing, and the rest of
            // the grain is detail.
            if dial == .grainSize || dial == .grainTexture { continue }
            words.append("\(dial == .grainOpacity ? "Grain" : dial.name) \(dial.text(self[dial]))")
        }
        if center != Self.middle { words.append("Off center") }
        return words.joined(separator: ", ")
    }
}

extension CGPoint {
    /// As a point of a curve: from how light, to how light.
    public var tones: String { "\(Int((x * 100).rounded())) → \(Int((y * 100).rounded()))" }
}

/// Everything done to a photo, in the order it's done.
public struct Edits: Equatable, Sendable {
    public private(set) var layers: [Layer]
    /// What a RAW file is developed with, by its camera's name; `nil` is macOS's.
    /// Not in the Raw layer: it's what the photo is read with, there before
    /// anything is done to it and when all of that is taken away.
    public var decoder: String?

    public init(_ layers: [Layer] = [], decoder: String? = nil) {
        (self.layers, self.decoder) = ([], decoder)
        // One by one, so that whatever order they come in they end in theirs.
        for layer in layers where layer.tool.isLayer || !self.layers.contains(where: { $0.tool == layer.tool }) { insert(layer) }
    }

    public subscript(id: Layer.ID?) -> Layer? {
        get { layers.first { $0.id == id } }
        set {
            guard let newValue, let index = layers.firstIndex(where: { $0.id == id }) else { return }
            layers[index] = newValue
        }
    }

    public subscript(tool: Tool) -> Layer? { layers.first { $0.tool == tool } }

    /// Without the layers that do nothing.
    public var kept: Edits {
        var kept = self
        kept.layers.removeAll(where: \.isUntouched)
        return kept
    }

    /// What's done before a layer, which is all it's given.
    public func below(_ id: Layer.ID) -> Edits {
        var below = self
        below.layers = Array(layers.prefix { $0.id != id })
        return below
    }

    /// The layer to open for a tool: the one there is if there can be only
    /// one, or a new one over the others.
    public mutating func layer(for tool: Tool) -> Layer.ID {
        if !tool.isLayer, let existing = self[tool] { return existing.id }
        let new = Layer(tool)
        insert(new)
        return new.id
    }

    private mutating func insert(_ layer: Layer) {
        layers.insert(layer, at: layers.firstIndex { $0.tool.place > layer.tool.place } ?? layers.endIndex)
    }

    public mutating func remove(_ id: Layer.ID) { layers.removeAll { $0.id == id } }

    /// Right over the one it's a copy of. `nil` for what there can be only one of.
    public mutating func duplicate(_ id: Layer.ID) -> Layer.ID? {
        guard let index = layers.firstIndex(where: { $0.id == id }), layers[index].canBeDuplicated else { return nil }
        let copy = layers[index].copy
        layers.insert(copy, at: index + 1)
        return copy.id
    }

    /// Whether it can go that many places later: only among the layers.
    public func canMove(_ id: Layer.ID, by steps: Int) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == id }), layers.indices.contains(index + steps) else { return false }
        return layers[index].tool.isLayer && layers[index + steps].tool.isLayer
    }

    public mutating func move(_ id: Layer.ID, by steps: Int) {
        guard canMove(id, by: steps), let index = layers.firstIndex(where: { $0.id == id }) else { return }
        layers.insert(layers.remove(at: index), at: index + steps)
    }
}
