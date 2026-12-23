import AppKit
import SwiftUI
import TsubomiCore
import TsubomiImaging
import UniformTypeIdentifiers

/// The photo that's open, what's being done to it, and how it's looked at.
@Observable final class AppModel {
    static let windowID = "photo"

    private(set) var photo: Photo?
    /// The file being read, until it shows.
    private(set) var opening: String?
    private(set) var edits = Edits()
    private(set) var selected: Layer.ID?
    var focus: Item?
    private(set) var look = Darkroom.Look.edited
    private(set) var isPainting = false
    var isErasing = false
    /// The brush's settings, kept from one mask to the next.
    private(set) var brush = Layer(.adjust)

    private(set) var config = Config()
    var showsLayers = true
    /// While ⌘ is down the tools show their numbers.
    var showsNumbers = false
    var isFullScreen = false
    /// A panel of macOS's is asking something: the keys are for it.
    private(set) var isAsking = false
    private(set) var notice: Notice?

    let loupe = Loupe()
    let tint = ScreenTint()
    private(set) var print: Darkroom.Print?
    /// What `print` is a picture of.
    private var drawn: Darkroom.Request?
    /// All of the photo shows, so the crop can be laid over it. Not from the
    /// moment Crop opens: until it's drawn there's still the cut one.
    var isWhole: Bool { layer?.tool == .crop && look == .edited && drawn?.isCropping == true }

    private let darkroom = Darkroom()
    private let file = EditsFile()
    private let home = ConfigHome.resolve()
    private var history = History<Edits>(sameTouch: Tune.sameTouch)
    /// What's in the file, or `nil` when it isn't to be written.
    private var saved: Edits?
    private var saving: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var isDrawing = false
    private var isStale = false
    private var closeUp: Darkroom.CloseUp?
    private var exportType = UTType.jpeg

    struct Notice: Equatable {
        var text: String
        /// Something to see in the Finder.
        var file: URL?
    }

    var isBlack: Bool { config.background == .black }
    var palette: Palette { Palette(isBlack: isBlack) }
    var layer: Layer? { edits[selected] }
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    var isRaw: Bool { photo?.isRaw == true }
    /// Those on screen, in order: the first is ⌘1.
    var tools: [Tool] { config.tools.filter { $0 != .raw || isRaw } }

    init() {
        readConfig()
        Task {
            for await _ in home.changes() { readConfig() }
        }
        Task { await tint.watch() }
        // The first picture would wait for the kernels to compile.
        Task { await darkroom.warmUp() }
    }

    // MARK: Files

    func chooseAndOpen() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .rawImage]
        ask(panel) { panel.url.map(self.open) }
    }

    /// What was open is saved first; the new photo takes its place once
    /// there's something to see.
    func open(_ url: URL) {
        // Its edits stand for the photo.
        let url = url.pathExtension == EditsFile.pathExtension ? url.deletingPathExtension() : url
        reading?.cancel()
        opening = url.lastPathComponent
        reading = Task {
            await save()
            do {
                let photo = try await Task.detached(priority: .userInitiated) { try Photo(url: url) }.value
                var edits = Edits(), saved: Edits? = edits, mistake: (any Error)?
                do {
                    edits = try await file.load(for: url)
                    saved = edits
                } catch {
                    (saved, mistake) = (nil, error)
                }
                let print = try await darkroom.print(photo, Darkroom.Request(edits))
                guard !Task.isCancelled else { return }
                (self.photo, self.edits, self.saved, self.print) = (photo, edits, saved, print)
                (selected, focus, isPainting, closeUp, drawn) = (nil, nil, false, nil, nil)
                history = History(sameTouch: Tune.sameTouch)
                loupe.reset()
                notice = nil
                if let mistake { tell(mistake) }
            } catch {
                guard !Task.isCancelled else { return }
                tell(error)
            }
            opening = nil
        }
    }

    /// Soon, but not at every step of a slider.
    private func saveSoon() {
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: Tune.savePause)
            if !Task.isCancelled { await save() }
        }
    }

    var hasUnsaved: Bool { photo != nil && saved != nil && edits.kept != saved }

    func save() async {
        let kept = edits.kept
        guard let photo, let saved, kept != saved else { return }
        do {
            try await file.save(kept, for: photo.url)
            // By then another may be open.
            if self.photo == photo { self.saved = kept }
        } catch {
            tell("The edits can't be saved beside \(photo.name): \(error.localizedDescription)")
        }
    }

    func export() {
        guard let photo, !isAsking else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = Darkroom.exportTypes
        panel.showsContentTypes = true
        panel.currentContentType = exportType
        panel.directoryURL = photo.url.deletingLastPathComponent()
        panel.nameFieldStringValue = photo.url.deletingPathExtension().lastPathComponent + " edited"
        ask(panel) {
            guard let url = panel.url else { return }
            self.exportType = panel.currentContentType ?? .jpeg
            self.export(photo, to: url, as: self.exportType)
        }
    }

    func export(_ photo: Photo, to url: URL, as type: UTType) {
        let edits = edits.kept
        notice = Notice(text: "Exporting…")
        Task {
            do {
                try await darkroom.export(photo, edits, to: url, as: type)
                tell("Exported \(url.lastPathComponent)", showing: url)
            } catch {
                tell(error)
            }
        }
    }

    private func ask(_ panel: NSSavePanel, then: @escaping () -> Void) {
        guard !isAsking, let window = NSApp.windows.first(where: { $0.identifier?.rawValue == Self.windowID }) else { return }
        isAsking = true
        panel.beginSheetModal(for: window) { response in
            self.isAsking = false
            if response == .OK { then() }
        }
    }

    // MARK: Telling

    func tell(_ error: any Error) { tell(error.localizedDescription) }

    func tell(_ text: String, showing file: URL? = nil) {
        let new = Notice(text: text, file: file)
        withAnimation(Tune.open) { notice = new }
        Task {
            try? await Task.sleep(for: Tune.noticeStays)
            if notice == new { dismissNotice() }
        }
    }

    func dismissNotice() { withAnimation(Tune.open) { notice = nil } }

    // MARK: Config

    private func readConfig() {
        do {
            let new = try home.load()
            if new != config { withAnimation(Tune.background) { config = new } }
        } catch {
            tell(error)
        }
    }

    func configure(_ change: (inout Config) -> Void) {
        withAnimation(Tune.open) { change(&config) }
        do { try home.save(config) } catch { tell(error) }
    }

    func toggleBackground() { configure { $0.background = $0.background == .black ? .white : .black } }

    func openConfigFile() { NSWorkspace.shared.open(home.file) }

    func moveTool(_ tool: Tool, by steps: Int) -> Bool {
        // Past the one it's seen beside: Raw may be between them, hidden.
        guard steps != 0, let index = tools.firstIndex(of: tool), tools.indices.contains(index + steps) else { return false }
        let neighbour = tools[index + steps]
        configure { config in
            config.tools.removeAll { $0 == tool }
            guard let place = config.tools.firstIndex(of: neighbour) else { return }
            config.tools.insert(tool, at: steps > 0 ? place + 1 : place)
        }
        return true
    }

    // MARK: Drawing

    private var wanted: Darkroom.Request {
        var request = Darkroom.Request(edits)
        (request.look, request.closeUp) = (look, closeUp)
        request.painting = isPainting ? selected : nil
        request.isCropping = layer?.tool == .crop && look == .edited
        // What will be kept doesn't show in the picture until Crop is closed,
        // so pulling a corner is no reason to draw it again.
        if request.isCropping, var crop = layer {
            crop.crop.rect = Crop.whole
            request.edits[crop.id] = crop
        }
        return request
    }

    /// Draws what's wanted now, skipping whatever there was no time for.
    func draw() {
        isStale = true
        guard !isDrawing else { return }
        isDrawing = true
        Task {
            while isStale, let photo {
                isStale = false
                let request = wanted
                guard request != drawn else { continue }
                do {
                    let print = try await darkroom.print(photo, request)
                    if self.photo == photo { (self.print, drawn) = (print, request) }
                } catch {
                    tell(error)
                }
            }
            isDrawing = false
        }
    }

    /// What's in view when there are more pixels to it than the preview's.
    func look(closely closeUp: Darkroom.CloseUp?) {
        guard closeUp != self.closeUp else { return }
        self.closeUp = closeUp
        // Farther away the preview is enough, and it's there already.
        if closeUp != nil { draw() }
    }

    func look(_ look: Darkroom.Look) {
        guard look != self.look, photo != nil else { return }
        self.look = look
        draw()
    }

    // MARK: Layers

    /// Opens a tool: the layer there is if there can be only one, or a new
    /// one. Asked again, closes it.
    func open(_ tool: Tool) {
        guard photo != nil, tool != .raw || isRaw else { return }
        if layer?.tool == tool { return close() }
        withAnimation(Tune.open) {
            leave()
            select(edits.layer(for: tool))
        }
        draw()
    }

    func open(_ id: Layer.ID) {
        guard id != selected else { return close() }
        withAnimation(Tune.open) {
            leave()
            select(id)
        }
        draw()
    }

    func close() {
        guard selected != nil else { return }
        withAnimation(Tune.open) { leave() }
        draw()
    }

    private func select(_ id: Layer.ID) {
        selected = id
        focus = layer?.tool.items.first
        loupe.makeRoom(layer?.tool == .crop)
    }

    /// Whatever was opened and not touched goes as it came.
    private func leave() {
        if let layer, layer.isUntouched { edits.remove(layer.id) }
        (selected, focus, isPainting) = (nil, nil, false)
        loupe.makeRoom(false)
    }

    func delete(_ id: Layer.ID) {
        history.note(edits)
        withAnimation(Tune.open) {
            edits.remove(id)
            if selected == id { leave() }
        }
        changed()
    }

    /// By places in the list; `false` when it can't go there.
    func move(_ id: Layer.ID, by steps: Int) -> Bool {
        guard edits.canMove(id, by: steps) else { return false }
        history.note(edits)
        withAnimation(Tune.open) { edits.move(id, by: steps) }
        changed()
        return true
    }

    func step(layer by: Int) {
        let layers = edits.layers
        guard !layers.isEmpty else { return }
        let index = layers.firstIndex { $0.id == selected }.map { $0 + by } ?? (by > 0 ? 0 : layers.count - 1)
        if layers.indices.contains(index) { open(layers[index].id) }
    }

    // MARK: Changing

    /// Before a change: to go back to. Those to one item that follow closely
    /// are taken as one.
    func note(_ item: Item? = nil) {
        if !isPainting { history.note(edits, touch: item) }
    }

    func change(_ edit: (inout Layer) -> Void) {
        guard var layer else { return }
        edit(&layer)
        guard layer != self.layer else { return }
        edits[layer.id] = layer
        changed()
    }

    private func changed() {
        draw()
        saveSoon()
    }

    func rest(of dial: Dial) -> Double { photo?.rest(of: dial) ?? dial.rest }

    func value(of dial: Dial) -> Double {
        let layer = isPainting ? brush : layer
        return layer?.values[dial] ?? rest(of: dial)
    }

    func set(_ dial: Dial, to value: Double) {
        if isPainting { brush.set(dial, to: value) } else { change { $0.set(dial, to: value, rest: rest(of: dial)) } }
    }

    func reset(_ dial: Dial) {
        note()
        if isPainting { brush.reset(dial) } else { change { $0.reset(dial) } }
    }

    func choose(_ choice: Int) {
        note()
        focus = .choice
        change { layer in
            let isAgain = layer.choice == choice
            if layer.tool == .film { return layer.choose(choice > 0 ? Film.allCases[choice - 1] : nil) }
            layer.choice = choice
            guard layer.tool == .crop else { return }
            // The way the photo lies; chosen again, the other way.
            layer.crop.isSideways = isAgain ? !layer.crop.isSideways : isSideways(layer.ratio)
            layer.crop.fit(ratio(of: layer), aspect: aspect)
        }
    }

    func undo() { history.undo(from: edits).map(restore) }
    func redo() { history.redo(from: edits).map(restore) }

    private func restore(_ edits: Edits) {
        withAnimation(Tune.open) {
            self.edits = edits
            if layer == nil { leave() }
            // Opened and left again, it would only be in the way.
            for layer in edits.layers where layer.isUntouched && layer.id != selected { self.edits.remove(layer.id) }
        }
        changed()
    }

    // MARK: Crop

    /// Of the photo as it's turned.
    var aspect: Double {
        guard let size = photo?.size else { return 1 }
        return (edits[.crop]?.crop.turns ?? 0) % 2 == 0 ? size.width / size.height : size.height / size.width
    }

    func ratio(of layer: Layer) -> Double? { layer.ratio.value(aspect: aspect, isSideways: layer.crop.isSideways) }

    /// Whether a ratio is the other way round from how the photo lies.
    func isSideways(_ ratio: Crop.Ratio) -> Bool {
        guard ratio.canTurn, let value = ratio.value(aspect: aspect, isSideways: false) else { return false }
        return (value > 1) != (aspect > 1)
    }

    func turn(clockwise: Bool) {
        guard layer?.tool == .crop else { return }
        note()
        change { $0.crop.turn(clockwise: clockwise) }
    }

    // MARK: Masks

    static let brushItems: [Item] = [.dial(.brushSize), .dial(.brushSoftness), .dial(.brushStrength)]
    var items: [Item] { isPainting ? Self.brushItems : layer?.tool.items ?? [] }

    /// In points, on screen.
    var brushRadius: CGFloat { Tune.leastBrush + brush.amount(.brushSize) * Tune.brushReach }

    func togglePainting() {
        guard layer?.tool.isLayer == true else { return }
        withAnimation(Tune.open) {
            isPainting.toggle()
            focus = items.first
        }
        draw()
    }

    /// `side` is the photo's long one as it's shown, in points.
    func startStroke(side: CGFloat) {
        history.note(edits)
        change { $0.mask.append(Stroke(radius: brushRadius / side, softness: brush.amount(.brushSoftness), strength: brush.amount(.brushStrength), isErasing: isErasing)) }
    }

    func paint(_ point: CGPoint) {
        change { layer in
            guard !layer.mask.isEmpty else { return }
            layer.mask[layer.mask.count - 1].points.append(point)
        }
    }

    func clearMask() {
        history.note(edits)
        change { $0.mask = [] }
    }

    // MARK: Arrows

    func moveFocus(_ by: Int) {
        guard !items.isEmpty else { return }
        let index = focus.flatMap(items.firstIndex) ?? -1
        withAnimation(Tune.hover) { focus = items[min(max(index + by, 0), items.count - 1)] }
    }

    func nudge(_ sign: Double, isBig: Bool) {
        guard let layer, let focus else { return }
        switch focus {
        case .choice:
            let choice = layer.choice + Int(sign)
            if layer.tool.choices.indices.contains(choice) { choose(choice) }
        case .dial(let dial):
            note(focus)
            set(dial, to: value(of: dial) + sign * dial.step * (isBig ? Tune.bigStep : 1))
        case .tint(let zone):
            // The color goes round; with Shift, further from the middle.
            note(focus)
            change { layer in
                let point = layer[zone]
                var angle = atan2(point.y, point.x), reach = hypot(point.x, point.y)
                if isBig || reach == 0 { reach = min(max(reach + sign * 0.05, 0), 1) } else { angle -= sign * .pi / 36 }
                layer[zone] = reach < 0.001 ? .zero : CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
            }
        }
    }
}
