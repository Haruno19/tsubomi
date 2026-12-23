import AppKit
import SwiftUI

// MARK: - Tools

nonisolated enum Tool: String, CaseIterable, Identifiable, Sendable {
    case raw, crop, adjust, details, colour, film, vignette, frame

    var id: Self { self }
    var name: String { rawValue.capitalized }

    /// 生 raw, 切 cut, 調 adjust, 細 fine, 色 colour, 銀 silver (as in silver
    /// halide), 陰 shade, 枠 frame.
    var kanji: String {
        switch self {
        case .raw: "生"
        case .crop: "切"
        case .adjust: "調"
        case .details: "細"
        case .colour: "色"
        case .film: "銀"
        case .vignette: "陰"
        case .frame: "枠"
        }
    }

    var symbol: String {
        switch self {
        case .raw: "camera.aperture"
        case .crop: "crop.rotate"
        case .adjust: "slider.horizontal.3"
        case .details: "triangle.lefthalf.filled"
        case .colour: "paintpalette"
        case .film: "film"
        case .vignette: "smallcircle.filled.circle"
        case .frame: "square.inset.filled"
        }
    }

    /// Raw first, the layers, then the crop and the frame around it.
    var place: Int {
        switch self {
        case .raw: 0
        case .crop: 2
        case .frame: 3
        default: 1
        }
    }

    var isLayer: Bool { place == 1 }

    var choices: [String] {
        switch self {
        case .crop: ["Original", "1:1", "4:5", "3:2", "16:9"]
        case .film: ["None", "Kodak Portra 400", "Kodak Portra 160", "Kodak E200", "Fuji Superia 200", "Fuji Superia 800", "Fuji Pro 400h", "Technicolor"]
        case .frame: ["None", "Black", "White"]
        default: []
        }
    }

    /// Everything the arrows go through, top to bottom.
    var items: [Item] {
        let dials: [Dial] = switch self {
        case .raw: [.exposure, .recovery, .kelvin, .tint, .noise, .rawSharpness]
        case .crop: [.straighten, .vertical, .horizontal]
        case .adjust: [.brightness, .contrast, .saturation, .ambiance, .highlights, .shadows, .temperature]
        case .details: [.structure, .sharpness]
        case .colour: [.balance]
        case .film: [.strength, .grainOpacity, .grainSize, .grainTexture]
        case .vignette: [.vignette, .vignetteSize]
        case .frame: [.width]
        }
        return (choices.isEmpty ? [] : [.choice]) + (self == .colour ? [.tint(2), .tint(0), .tint(1)] : []) + dials.map(Item.dial)
    }
}

nonisolated enum Item: Hashable, Sendable {
    case choice, tint(Int), dial(Dial)
}

nonisolated enum Dial: String, Sendable {
    case exposure, recovery, kelvin, tint, noise, rawSharpness
    case straighten, vertical, horizontal
    case brightness, contrast, saturation, ambiance, highlights, shadows, temperature
    case structure, sharpness
    case balance
    case strength, grainOpacity, grainSize, grainTexture
    case vignette, vignetteSize
    case width
    case brushSize, brushSoftness, brushStrength

    var name: String {
        switch self {
        case .recovery: "Highlight recovery"
        case .kelvin: "Temperature"
        case .noise: "Noise reduction"
        case .rawSharpness: "Sharpening"
        case .grainOpacity: "Opacity"
        case .grainSize, .vignetteSize, .brushSize: "Size"
        case .grainTexture: "Texture"
        case .brushSoftness: "Softness"
        case .brushStrength: "Strength"
        case .vignette: "Strength"
        default: rawValue.capitalized
        }
    }

    var range: ClosedRange<Double> {
        switch self {
        case .exposure: -3...3
        case .kelvin: 2500...10000
        case .straighten: -45...45
        case .recovery, .noise, .rawSharpness, .sharpness, .strength, .grainOpacity, .grainSize, .grainTexture,
             .vignetteSize, .width, .brushSize, .brushSoftness, .brushStrength: 0...100
        default: -100...100
        }
    }

    /// Where it does nothing, or what it's at before anyone touches it.
    var rest: Double {
        switch self {
        case .kelvin: 5400
        case .strength, .brushStrength: 100
        case .grainSize, .grainTexture, .vignetteSize, .brushSoftness: 50
        case .width: 20
        case .brushSize: 30
        default: 0
        }
    }

    var step: Double {
        switch self {
        case .exposure: 0.05
        case .kelvin: 50
        case .straighten: 0.1
        default: 1
        }
    }

    func text(_ value: Double) -> String {
        // A real minus, as wide as the plus it takes turns with.
        let sign = value < 0 ? "\u{2212}" : range.lowerBound < 0 && value > 0 ? "+" : ""
        let value = abs(value)
        return switch self {
        case .exposure: sign + value.formatted(.number.precision(.fractionLength(2)))
        case .kelvin: "\(Int(value)) K"
        case .straighten: sign + value.formatted(.number.precision(.fractionLength(1))) + "°"
        default: sign + "\(Int(value.rounded()))"
        }
    }
}

// MARK: - Layers

nonisolated struct Stroke: Equatable, Sendable {
    /// From 0 to 1, from the photo's top left.
    var points: [CGPoint]
    var size: Double
    var softness: Double
    var strength: Double
    var isErasing: Bool
}

nonisolated struct Layer: Identifiable, Equatable, Sendable {
    let id = UUID()
    let tool: Tool
    var values: [Dial: Double] = [:]
    var choice = 0
    /// Shadows, midtones and highlights: which way and how far from the middle.
    var tints = [CGPoint](repeating: .zero, count: 3)
    var strokes: [Stroke] = []

    init(_ tool: Tool, _ values: [Dial: Double] = [:], choice: Int = 0) {
        self.tool = tool
        self.values = values
        self.choice = choice
    }

    subscript(dial: Dial) -> Double {
        get { values[dial] ?? dial.rest }
        set { values[dial] = newValue == dial.rest ? nil : newValue }
    }

    /// From -1 to 1, or from 0.
    func amount(_ dial: Dial) -> Double { self[dial] / 100 }

    var isUntouched: Bool { values.isEmpty && choice == 0 && tints.allSatisfy { $0 == .zero } && strokes.isEmpty }

    /// What it does, in the few words there's room for.
    var summary: String {
        var words: [String] = []
        if choice > 0 { words.append(tool.choices[choice]) }
        for (index, name) in ["Shadows", "Midtones", "Highlights"].enumerated() where tints[index] != .zero { words.append(name) }
        for case .dial(let dial) in tool.items where values[dial] != nil {
            if tool == .film, dial == .grainSize || dial == .grainTexture { continue }
            let name = dial == .grainOpacity ? "Grain" : dial.name
            words.append(tool.items.count == 1 ? dial.text(self[dial]) : "\(name) \(dial.text(self[dial]))")
        }
        return words.joined(separator: ", ")
    }
}

// MARK: - State

/// Panels at the window's edges with the photo between them, or over the photo.
enum Arrangement: String, CaseIterable { case docked = "Docked", floating = "Floating" }
/// What stands for a tool beside its name.
enum Marks: String, CaseIterable { case kanji = "Kanji", icons = "Icons" }

@Observable final class Model {
    var arrangement = Arrangement.docked
    var marks = Marks.kanji
    var isBlack = true
    var isRaw = true
    var showsLayers = true

    private(set) var layers: [Layer] = []
    private(set) var selected: Layer.ID?
    var focus: Item?
    private(set) var tools = Tool.allCases
    private(set) var compare = Compare.none
    private(set) var isPainting = false
    var isErasing = false
    var brush = Layer(.adjust)
    /// While ⌘ is down the tools show their numbers.
    var showsNumbers = false

    /// Set by the view that knows the room there is.
    var framing = Framing()
    /// Where the canvas is in the window.
    var canvas = CGRect.zero
    private(set) var place = Framing.Place.open
    /// Smaller than all in view it only gives, as if on a spring.
    private(set) var give: CGFloat = 1
    /// How hard it's been pushed against a stop, or past the smallest size.
    private var pressed = CGFloat.zero
    var isFullScreen = false

    private(set) var name = "Made up"
    /// How many of the file's pixels there are for each one worked on here.
    private(set) var detail: CGFloat = 1
    private(set) var shown: CGImage?
    private var photo = Darkroom.madeUp()
    private let darkroom = Darkroom()
    private var isRendering = false
    private var isStale = false

    private var past: [[Layer]] = []
    private var future: [[Layer]] = []
    /// What the last change was to, and when: a held arrow is one undo.
    private var lastTouch: (item: Item, time: Date)?

    nonisolated enum Compare: Sendable { case none, sameCrop, original }

    var palette: Palette { Palette(isBlack: isBlack) }
    var layer: Layer? { layers.first { $0.id == selected } }
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    // MARK: The photo

    func open(_ url: URL) {
        guard let image = Darkroom.read(url) else { return }
        photo = image
        detail = max(1, Darkroom.longSide(of: url) / CGFloat(max(image.width, image.height)))
        place = .open
        name = url.lastPathComponent
        layers = []
        selected = nil
        past = []
        future = []
        render()
    }

    /// Renders what's wanted now, skipping whatever it had no time for.
    func render() {
        isStale = true
        guard !isRendering else { return }
        isRendering = true
        Task {
            while isStale {
                isStale = false
                shown = await darkroom.render(photo, layers, compare: compare, painting: isPainting ? selected : nil, isRaw: isRaw)
            }
            isRendering = false
        }
    }

    func renderNow() async {
        shown = await darkroom.render(photo, layers, compare: compare, painting: isPainting ? selected : nil, isRaw: isRaw)
    }

    // MARK: Layers

    /// Opens a tool: the one there is if there can be only one, or a new layer.
    func open(_ tool: Tool) {
        guard tool != .raw || isRaw else { return }
        if layer?.tool == tool { return close() }
        withAnimation(Tune.open) {
            leave()
            if !tool.isLayer, let existing = layers.first(where: { $0.tool == tool }) {
                select(existing.id)
            } else {
                let new = Layer(tool)
                let index = layers.firstIndex { $0.tool.place > tool.place } ?? layers.endIndex
                layers.insert(new, at: index)
                select(new.id)
            }
        }
    }

    func open(_ id: Layer.ID) {
        guard id != selected else { return close() }
        withAnimation(Tune.open) {
            leave()
            select(id)
        }
    }

    func close() {
        withAnimation(Tune.open) { leave() }
    }

    private func select(_ id: Layer.ID) {
        selected = id
        focus = layer?.tool.items.first
    }

    /// Whatever was opened and not touched goes as it came.
    private func leave() {
        if let layer, layer.isUntouched { layers.removeAll { $0.id == layer.id } }
        selected = nil
        focus = nil
        if isPainting { isPainting = false }
        render()
    }

    func delete(_ id: Layer.ID) {
        checkpoint()
        withAnimation(Tune.open) {
            layers.removeAll { $0.id == id }
            if selected == id { leave() }
        }
        render()
    }

    /// By places in the list, which stays among the layers: `false` when it can't go.
    func move(_ id: Layer.ID, by steps: Int) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == id }), layers.indices.contains(index + steps),
              layers[index].tool.isLayer, layers[index + steps].tool.isLayer else { return false }
        withAnimation(Tune.open) { layers.insert(layers.remove(at: index), at: index + steps) }
        render()
        return true
    }

    func step(layer by: Int) {
        guard !layers.isEmpty else { return }
        let index = layers.firstIndex { $0.id == selected }.map { $0 + by } ?? (by > 0 ? 0 : layers.count - 1)
        guard layers.indices.contains(index) else { return }
        open(layers[index].id)
    }

    // MARK: Changing

    func checkpoint() {
        guard past.last != layers else { return }
        past.append(layers)
        future = []
        lastTouch = nil
    }

    /// Before a change to `item`, unless it goes on from the last one.
    func touch(_ item: Item) {
        if let lastTouch, lastTouch.item == item, lastTouch.time.timeIntervalSinceNow > -Tune.sameTouch {} else { checkpoint() }
        lastTouch = (item, .now)
    }

    func change(_ edit: (inout Layer) -> Void) {
        guard let index = layers.firstIndex(where: { $0.id == selected }) else { return }
        edit(&layers[index])
        render()
    }

    func set(_ dial: Dial, to value: Double) {
        let value = (min(max(value, dial.range.lowerBound), dial.range.upperBound) / dial.step).rounded() * dial.step
        if isPainting { brush[dial] = value } else { change { $0[dial] = value } }
    }

    func value(of dial: Dial) -> Double { isPainting ? brush[dial] : layer?[dial] ?? dial.rest }

    func choose(_ choice: Int) {
        checkpoint()
        change { layer in
            // A film brings grain, at the usual settings rather than its own.
            if layer.tool == .film, layer.choice == 0, choice > 0, layer[.grainOpacity] == 0 { layer[.grainOpacity] = Tune.usualGrain }
            layer.choice = choice
        }
    }

    func undo() {
        guard let last = past.popLast() else { return }
        future.append(layers)
        restore(last)
    }

    func redo() {
        guard let next = future.popLast() else { return }
        past.append(layers)
        restore(next)
    }

    private func restore(_ layers: [Layer]) {
        withAnimation(Tune.open) {
            self.layers = layers
            if layer == nil {
                selected = nil
                focus = nil
                isPainting = false
            }
        }
        lastTouch = nil
        render()
    }

    // MARK: Masks

    static let brushItems: [Item] = [.dial(.brushSize), .dial(.brushSoftness), .dial(.brushStrength)]
    var items: [Item] { isPainting ? Self.brushItems : layer?.tool.items ?? [] }

    func togglePainting() {
        guard layer?.tool.isLayer == true else { return }
        withAnimation(Tune.open) {
            isPainting.toggle()
            focus = items.first
        }
        render()
    }

    func startStroke() {
        checkpoint()
        change { $0.strokes.append(Stroke(points: [], size: brush.amount(.brushSize), softness: brush.amount(.brushSoftness), strength: brush.amount(.brushStrength), isErasing: isErasing)) }
    }

    func paint(_ point: CGPoint) {
        change { layer in
            guard !layer.strokes.isEmpty else { return }
            layer.strokes[layer.strokes.count - 1].points.append(point)
        }
    }

    // MARK: Zooming

    /// How large it is beside its real pixels, unless it just fits.
    var percent: Int? {
        guard case .loose = place else { return nil }
        return Int((framing.scale(of: place) / framing.actual * 100).rounded())
    }

    /// By a push rather than a factor, since each stop takes some of it: the
    /// photo catches there, and a little more push lets it go.
    func zoom(by push: CGFloat, around point: CGPoint) {
        let from = framing.scale(of: place), stops = framing.stops
        var push = push
        if stops.contains(where: { Framing.isSame($0, from) }) {
            pressed += push
            if Framing.isSame(from, framing.least), pressed < 0 {
                give = exp(-Tune.give * (1 - exp(pressed / 0.4)))
                return
            }
            give = 1
            guard abs(pressed) > Tune.stopHold else { return }
            push = pressed - Tune.stopHold * (pressed < 0 ? -1 : 1)
        }
        pressed = 0
        var to = min(max(from * exp(push), framing.least), framing.most)
        let ahead = stops.filter { !Framing.isSame($0, from) && ($0 > from) == (push > 0) }
        let next = push > 0 ? ahead.min() : ahead.max()
        guard let next, push > 0 ? to >= next : to <= next else {
            return place = framing.zoomed(place, to: to, around: point)
        }
        to = next
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(Tune.settle) { place = framing.zoomed(place, to: to, around: point) }
    }

    /// Fingers lifted: whatever was being pushed springs back.
    func endZoom() {
        pressed = 0
        if give != 1 { withAnimation(Tune.letGo) { give = 1 } }
    }

    private var middle: CGPoint { CGPoint(x: framing.clear.midX, y: framing.clear.midY) }

    func step(zoom by: CGFloat) {
        withAnimation(Tune.open) { zoom(by: by * (Tune.zoomStep + Tune.stopHold), around: middle) }
        endZoom()
    }

    /// All in view; asked again, as large as the window takes.
    func fit() { withAnimation(Tune.open) { place = place == .clear ? .open : .clear } }

    /// To the photo's own pixels, where the pointer is, and back.
    func toggleActual(at point: CGPoint? = nil) {
        let isActual = Framing.isSame(framing.scale(of: place), framing.actual)
        withAnimation(Tune.open) { place = isActual ? .open : framing.zoomed(place, to: framing.actual, around: point ?? middle) }
    }

    func pan(by travel: CGSize) { place = framing.moved(place, by: travel) }

    // MARK: Looking

    func compare(_ compare: Compare) {
        guard compare != self.compare else { return }
        self.compare = compare
        render()
    }

    func moveTool(_ tool: Tool, by steps: Int) -> Bool {
        guard let index = tools.firstIndex(of: tool), tools.indices.contains(index + steps) else { return false }
        withAnimation(Tune.open) { tools.insert(tools.remove(at: index), at: index + steps) }
        return true
    }

    /// Something to look at in the pictures.
    func fill(opening tool: Tool?) {
        layers = [
            Layer(.adjust, [.shadows: 34, .ambiance: 18, .highlights: -22]),
            Layer(.details, [.structure: 24, .sharpness: 12]),
            Layer(.adjust, [.temperature: 14, .contrast: 8]),
            Layer(.film, [.grainOpacity: 22], choice: 1),
            Layer(.vignette, [.vignette: -26]),
        ]
        if tool == .frame { layers.append(Layer(.frame, [.width: 14], choice: isBlack ? 2 : 1)) }
        if let tool { selected = layers.first { $0.tool == tool }?.id }
        if selected == nil, let tool { open(tool) }
        if tool == .colour {
            change { $0.tints = [CGPoint(x: -0.24, y: 0.3), .zero, CGPoint(x: 0.34, y: -0.16)] }
        }
        focus = items.count > 1 ? items[1] : items.first
    }

    // MARK: Keys

    /// `false` for a key it doesn't know.
    func press(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        // The menu has these too, but SwiftUI brings it up to date in its own
        // time: a tool just moved, or a change just made, would be missed.
        if flags == .command, let number = event.charactersIgnoringModifiers.flatMap({ Int($0) }), tools.indices.contains(number - 1) {
            open(tools[number - 1])
            return true
        }
        if flags.subtracting(.shift) == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "z": if flags.contains(.shift) { redo() } else { undo() }
            case "+", "=": step(zoom: 1)
            case "-": step(zoom: -1)
            case "0": fit()
            default: return false
            }
            return true
        }
        guard flags.isDisjoint(with: [.command, .control]) else { return false }
        if flags.contains(.option) {
            switch event.specialKey {
            case .upArrow: step(layer: 1)
            case .downArrow: step(layer: -1)
            default: return false
            }
            return true
        }
        let sign: Double = event.specialKey == .leftArrow ? -1 : 1
        switch event.specialKey {
        case .upArrow: moveFocus(-1)
        case .downArrow: moveFocus(1)
        case .leftArrow, .rightArrow: nudge(sign, isBig: flags.contains(.shift))
        case .delete, .deleteForward, .backspace: if let selected { delete(selected) }
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case " ": compare(flags.contains(.shift) ? .original : .sameCrop)
            case "b": withAnimation(Tune.background) { isBlack.toggle() }
            case "m": togglePainting()
            case "z": toggleActual()
            case "x" where isPainting: isErasing.toggle()
            case "\u{1B}": if isPainting { togglePainting() } else { close() }
            default: return false
            }
        }
        return true
    }

    func release(_ event: NSEvent) {
        if event.charactersIgnoringModifiers == " " { compare(.none) }
    }

    private func moveFocus(_ by: Int) {
        guard !items.isEmpty else { return }
        let index = focus.flatMap(items.firstIndex) ?? -1
        withAnimation(Tune.hover) { focus = items[min(max(index + by, 0), items.count - 1)] }
    }

    private func nudge(_ sign: Double, isBig: Bool) {
        guard let layer, let focus else { return }
        switch focus {
        case .choice:
            let choice = layer.choice + Int(sign)
            if layer.tool.choices.indices.contains(choice) { choose(choice) }
        case .dial(let dial):
            touch(focus)
            set(dial, to: value(of: dial) + sign * dial.step * (isBig ? 10 : 1))
        case .tint(let zone):
            // The colour goes round; with Shift, further from the middle.
            touch(focus)
            change { layer in
                let point = layer.tints[zone]
                var angle = atan2(point.y, point.x), reach = hypot(point.x, point.y)
                if isBig || reach == 0 { reach = min(max(reach + sign * 0.05, 0), 1) } else { angle -= sign * .pi / 36 }
                layer.tints[zone] = CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
            }
        }
    }
}
