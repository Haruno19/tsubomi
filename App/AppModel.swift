import AppKit
import SwiftUI
import TsubomiCore
import TsubomiImaging
import UniformTypeIdentifiers

/// Where a file is, even when it's moved or renamed in the Finder meanwhile.
struct Place {
    private let url: URL
    private let reference: NSURL?

    init(_ url: URL) { (self.url, reference) = (url, (url as NSURL).fileReferenceURL() as NSURL?) }

    /// `nil` when it's gone. Some drives can't follow a file, only find it
    /// where it was.
    var now: URL? { reference?.filePathURL ?? (FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil) }

    static func isTrash(_ url: URL) -> Bool {
        var relation = FileManager.URLRelationship.other
        try? FileManager.default.getRelationship(&relation, of: .trashDirectory, in: [], toItemAt: url)
        return relation == .contains
    }
}

extension UTType {
    static let tsubomi = UTType(exportedAs: "io.github.haruno19.tsubomi.project", conformingTo: .package)
}

/// The photo that's open, what's being done to it, and how it's looked at.
@Observable final class AppModel {
    static let windowID = "photo"

    private(set) var photo: Photo?
    /// The file being read, until it shows.
    private(set) var opening: String?
    private(set) var edits = Edits() { didSet { outlined() } }
    private(set) var selected: Layer.ID? { didSet { outlined() } }
    private(set) var outline = Outline()
    var focus: Item?
    private(set) var look = Darkroom.Look.edited
    /// What the open layer's mask is being made with, while it is.
    private(set) var hand: Hand?
    var isErasing = false
    /// The brush's settings, kept from one mask to the next.
    private(set) var brush = Layer(.adjust)

    /// Which of a layer's curves is on the graph.
    private(set) var channel = Curve.Channel.all

    enum Hand: CaseIterable {
        case brush, linear, circle

        init(_ shape: Mask.Shape) { self = switch shape { case .linear: .linear; case .circle: .circle } }
    }

    var isMasking: Bool { hand != nil }
    var isPainting: Bool { hand == .brush }
    var isShaping: Bool { isMasking && !isPainting }
    /// The last of the mask's shapes to be taken hold of: see `shape`.
    private var taken: Int?

    private(set) var config = Config()
    var showsLayers = true
    /// While ⌘ is down the tools show their numbers.
    var showsNumbers = false
    var isFullScreen = false
    /// A panel of macOS's is asking something: the keys are for it.
    private(set) var isAsking = false
    private(set) var notice: Notice?

    /// Where the panels are in the window.
    @ObservationIgnored var settingsFrame = CGRect.zero
    @ObservationIgnored var layersFrame = CGRect.zero

    let loupe = Loupe()
    let tint = ScreenTint()
    private(set) var print: Darkroom.Print?
    /// What `print` is a picture of.
    private var drawn: Darkroom.Request?
    /// All of the photo shows, so the crop can be laid over it. Not from the
    /// moment Crop opens: until it's drawn there's still the cut one.
    var isWhole: Bool { outline.open?.tool == .crop && look == .edited && drawn?.isCropping == true }

    /// The same for a mask's shape: a crop may have moved everything.
    var showsMask: Bool { isMasking && look == .edited && drawn?.painting == selected }

    private let darkroom = Darkroom()
    private let file = ProjectFile()
    private let home = ConfigHome.resolve()
    private var history = History<Edits>(sameTouch: Tune.sameTouch)
    /// The one it was opened from or saved as.
    private(set) var project: URL?
    private var places: (photo: Place, project: Place?)?
    /// The edits as they were opened or saved, and as they were last exported.
    private var saved = Edits()
    private var exported: Edits?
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

    /// What there is, and not what it's set to. A drag changes the edits at
    /// every step: whatever only asks which tool is open asks this, or the
    /// panels, the toolbar and the whole menu bar would be made anew each time.
    struct Outline: Equatable {
        struct Open: Equatable {
            var id: Layer.ID, tool: Tool, choice: Int, isSideways: Bool, isHidden: Bool, canBeDuplicated: Bool, hasMask: Bool, shapes: [Hand]
        }
        var open: Open?
    }

    private func outlined() {
        let open = layer.map { layer in
            Outline.Open(id: layer.id, tool: layer.tool, choice: layer.choice, isSideways: layer.crop.isSideways, isHidden: layer.isHidden, canBeDuplicated: layer.canBeDuplicated, hasMask: !layer.mask.isEmpty, shapes: layer.mask.shapes.map(Hand.init))
        }
        let now = Outline(open: open)
        if now != outline { outline = now }
    }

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
        // The last is for edits from before there were projects: files, not folders.
        panel.allowedContentTypes = [.image, .rawImage, .tsubomi] + [UTType(filenameExtension: ProjectFile.pathExtension, conformingTo: .data)].compactMap(\.self)
        Task { await ask(panel).map(open) }
    }

    /// A photo, or a project with one in it. It takes the place of the one
    /// that's open once there's something to see.
    func open(_ url: URL) {
        reading?.cancel()
        reading = Task {
            guard await mayLeave(), !Task.isCancelled else { return }
            opening = url.lastPathComponent
            do {
                let isProject = url.pathExtension.lowercased() == ProjectFile.pathExtension
                let contents = isProject ? try await file.open(url) : ProjectFile.Contents(photo: url)
                let photo = try await Task.detached(priority: .userInitiated) { try Photo(url: contents.photo) }.value
                let edits = isProject ? contents.edits : photo.start
                guard photo.canBeDeveloped(with: edits) else { throw TsubomiError.newerProject(file: url.lastPathComponent) }
                let print = try await darkroom.print(photo, Darkroom.Request(edits))
                guard !Task.isCancelled else { return }
                (self.photo, self.edits, self.print) = (photo, edits, print)
                project = isProject && !contents.isLoose ? url : nil
                places = (Place(photo.url), project.map(Place.init))
                (saved, exported) = (edits.kept, nil)
                (selected, focus, hand, closeUp, drawn) = (nil, nil, nil, nil, nil)
                history = History(sameTouch: Tune.sameTouch)
                loupe.reset()
                notice = nil
            } catch {
                guard !Task.isCancelled else { return }
                tell(error)
            }
            opening = nil
        }
    }

    /// Whether something would be lost. Not when it was exported, since a
    /// finished photo may be all that's wanted; but a project is to be kept.
    var hasUnsaved: Bool {
        let edits = edits.kept
        return photo != nil && edits != saved && (project != nil || edits != exported)
    }

    /// Asks about changes that would be lost; `false` to stay where they are.
    func mayLeave() async -> Bool {
        guard hasUnsaved, let window else { return true }
        guard !isAsking else { return false }
        let alert = NSAlert()
        alert.messageText = "Save “\(name)” as a project?"
        alert.informativeText = "Your edits will be lost if you don't."
        for title in ["Save", "Cancel", "Don't Save"] { alert.addButton(withTitle: title) }
        alert.buttons[2].hasDestructiveAction = true
        isAsking = true
        let answer = await alert.beginSheetModal(for: window)
        isAsking = false
        switch answer {
        case .alertFirstButtonReturn: return await save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    /// To its project, or the first time to a new one. `false` if it wasn't.
    @discardableResult func save() async -> Bool {
        guard let photo, let places else { return false }
        // Thrown away meanwhile, it's made anew.
        let now = places.project?.now, isThere = now.map { !Place.isTrash($0) } ?? false
        let original = now.flatMap { photo.url.deletingLastPathComponent().path == project?.path ? $0.appending(path: photo.name) : nil } ?? places.photo.now ?? photo.url
        var place = isThere ? now : nil
        if place == nil {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.tsubomi]
            (panel.directoryURL, panel.nameFieldStringValue) = (folder, name)
            place = await ask(panel)
        }
        guard let place else { return false }
        let edits = edits.kept
        do {
            // Without one it's still a project.
            let preview = try? await darkroom.preview(photo, edits), icon: CGImage? = if let preview { await ProjectIcon.of(preview) } else { nil }
            if isThere {
                try await file.update(place, edits, of: photo.url, preview: preview, icon: icon)
            } else {
                try await file.create(place, edits, of: original, preview: preview, icon: icon)
            }
            if self.photo == photo { (project, saved, self.places) = (place, edits, (places.photo, Place(place))) }
            tell("Saved \(place.lastPathComponent)", showing: place)
            return true
        } catch {
            tell("\(place.lastPathComponent) couldn't be saved: \(error.localizedDescription)")
            return false
        }
    }

    /// What it's called, and where what's made of it goes unless told otherwise.
    var name: String { (project ?? photo?.url)?.deletingPathExtension().lastPathComponent ?? "" }
    private var folder: URL? { (project ?? photo?.url)?.deletingLastPathComponent() }

    func export() {
        guard let photo else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = Darkroom.exportTypes
        panel.showsContentTypes = true
        panel.currentContentType = exportType
        (panel.directoryURL, panel.nameFieldStringValue) = (folder, name + " edited")
        Task {
            guard let url = await ask(panel) else { return }
            exportType = panel.currentContentType ?? .jpeg
            export(photo, to: url, as: exportType)
        }
    }

    func export(_ photo: Photo, to url: URL, as type: UTType) {
        let edits = edits.kept
        notice = Notice(text: "Exporting…")
        Task {
            do {
                try await darkroom.export(photo, edits, to: url, as: type)
                if self.photo == photo { exported = edits }
                tell("Exported \(url.lastPathComponent)", showing: url)
            } catch {
                tell(error)
            }
        }
    }

    private var window: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue == Self.windowID } }

    /// Where to, or `nil` if it was thought better of.
    private func ask(_ panel: NSSavePanel) async -> URL? {
        guard !isAsking, let window else { return nil }
        isAsking = true
        defer { isAsking = false }
        return await panel.beginSheetModal(for: window) == .OK ? panel.url : nil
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

    // MARK: The vignette's center

    /// Of the photo as it's shown, wherever a crop leaves it.
    var center: CGPoint? {
        get { layer.map { placement.shown($0.center) } }
        set {
            guard let newValue else { return }
            let point = placement.photo(newValue)
            change { $0.center = CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1)) }
        }
    }

    private var placement: Placement { Placement(edits, aspect: photo.map { $0.size.width / $0.size.height } ?? 1) }

    // MARK: Drawing

    private var wanted: Darkroom.Request {
        var request = Darkroom.Request(edits)
        (request.look, request.closeUp) = (look, closeUp)
        request.painting = isMasking ? selected : nil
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
        read()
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
        (selected, channel, taken) = (id, .all, nil)
        focus = items.first
    }

    /// Whatever was opened and not touched goes as it came.
    private func leave() {
        if let layer, layer.isUntouched { edits.remove(layer.id) }
        (selected, focus, hand) = (nil, nil, nil)
    }

    /// What's chosen: a mask's shape while there's one being made, and never
    /// the layer then, or one press too many would take it all.
    func delete() {
        if isShaping { deleteShape() } else if let selected { delete(selected) }
    }

    func delete(_ id: Layer.ID) {
        history.note(edits)
        withAnimation(Tune.open) {
            edits.remove(id)
            if selected == id { leave() }
        }
        draw()
    }

    /// The copy opens: it's there to be made different.
    func duplicate(_ id: Layer.ID) {
        let before = edits
        guard let copy = withAnimation(Tune.open, { edits.duplicate(id) }) else { return }
        history.note(before)
        open(copy)
    }

    /// Hides it, or shows it again. What's being worked on shows even so, and
    /// hiding it is being done with that.
    func toggleHidden(_ id: Layer.ID) {
        history.note(edits)
        withAnimation(Tune.open) {
            edits[id]?.isHidden.toggle()
            if id == selected, outline.open?.isHidden == true {
                hand = nil
                focus = items.first
            }
        }
        if id == selected, layer?.isHidden == true, layer?.tool == .crop { close() } else { draw() }
    }

    /// A layer that two fingers push sideways, and how far: right is more.
    struct Push: Equatable {
        var layer: Layer.ID, by: CGFloat
        /// Let go now, something comes of it.
        var isFar: Bool { abs(by) >= Tune.pushReach }
        /// Where it's drawn: with the fingers as far as it matters, and then it
        /// holds back.
        var offset: CGFloat { (min(abs(by), Tune.pushReach) + max(abs(by) - Tune.pushReach, 0) / 4) * (by < 0 ? -1 : 1) }
    }

    private(set) var pushed: Push?

    /// With a tap from the trackpad when it's far enough, and when it no longer is.
    func push(_ layer: Layer.ID, by travel: CGFloat) {
        let new = Push(layer: layer, by: travel)
        if new.isFar != (pushed?.isFar ?? false) { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        pushed = new
    }

    func stopPushing() { withAnimation(Tune.letGo) { pushed = nil } }

    /// By places in the list; `false` when it can't go there.
    func move(_ id: Layer.ID, by steps: Int) -> Bool {
        guard edits.canMove(id, by: steps) else { return false }
        history.note(edits)
        withAnimation(Tune.open) { edits.move(id, by: steps) }
        draw()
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
    /// are taken as one. The brush's settings aren't the photo's.
    func note(_ item: Item? = nil) {
        if !isPainting { history.note(edits, touch: item) }
    }

    func change(_ edit: (inout Layer) -> Void) {
        guard var layer else { return }
        edit(&layer)
        guard layer != self.layer else { return }
        // A change is there as soon as it's made, so it isn't hidden anymore.
        layer.isHidden = false
        edits[layer.id] = layer
        draw()
    }

    func rest(of dial: Dial) -> Double { photo?.rest(of: dial) ?? dial.rest }
    func track(of dial: Dial) -> Track { Track(dial, rest: rest(of: dial), length: Tune.settingLine, holds: (Tune.zeroHold, Tune.markHold)) }

    /// By the setting and not by what's open: the rows on their way out still
    /// show their own.
    func value(of dial: Dial) -> Double {
        switch dial {
        case .maskSize, .maskSoftness, .maskStrength:
            if hand != .brush, let circle { return (dial == .maskSize ? circle.radius : circle.softness) * 100 }
            return brush[dial]
        default: return layer?.values[dial] ?? rest(of: dial)
        }
    }

    func set(_ dial: Dial, to value: Double) {
        switch hand {
        case .brush: brush.set(dial, to: value)
        case .circle:
            guard var circle else { return }
            // Never nothing, or there would be nothing to take hold of.
            if dial == .maskSize { circle.radius = max(dial.settled(value) / 100, Tune.leastCircle) } else { circle.softness = dial.settled(value) / 100 }
            if let shape { put(.circle(circle), at: shape) }
        case .linear: break
        case nil: change { $0.set(dial, to: value, rest: rest(of: dial)) }
        }
    }

    /// Along its line, with a tap from the trackpad where it catches.
    func slide(_ dial: Dial, to place: Double) {
        let track = track(of: dial), old = value(of: dial)
        set(dial, to: track.value(at: place))
        let new = value(of: dial)
        if new != old, track.stops(at: new) { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }

    func reset(_ dial: Dial) {
        note()
        if isMasking { set(dial, to: dial.rest) } else { change { $0.reset(dial) } }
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

    /// For this photo: its camera's and macOS's, or none when there's only that.
    var decoders: [String?] { photo?.decoder.map { [$0.name, nil] } ?? [] }

    func choose(decoder: String?) {
        focus = .choice
        guard decoder != edits.decoder else { return }
        note()
        edits.decoder = decoder
        draw()
    }

    func undo() { history.undo(from: edits).map(restore) }
    func redo() { history.redo(from: edits).map(restore) }

    private func restore(_ edits: Edits) {
        withAnimation(Tune.open) {
            self.edits = edits
            if layer == nil { leave() }
            if let focus, !items.contains(focus) { self.focus = items.first }
            // Opened and left again, it would only be in the way.
            for layer in edits.layers where layer.isUntouched && layer.id != selected { self.edits.remove(layer.id) }
        }
        draw()
    }

    // MARK: Curves

    var curve: Curve { layer?[channel] ?? Curve() }

    func choose(_ channel: Curve.Channel) { (self.channel, focus) = (channel, .choice) }

    /// Takes the point there is, or puts one on the line. `nil` when there's
    /// no room for another.
    func take(_ point: Int?, at tone: Double) -> Int? {
        note()
        var curve = curve
        guard let point = point ?? curve.add(at: tone) else { return nil }
        change { $0[channel] = curve }
        focus = .point(channel, point)
        return point
    }

    /// Up is lighter.
    func move(_ point: Int, by travel: CGSize) {
        guard curve.points.indices.contains(point) else { return }
        let from = curve.points[point]
        change { $0[channel].move(point, to: CGPoint(x: from.x + travel.width, y: from.y + travel.height)) }
    }

    func reset(_ point: Int) {
        note()
        change { $0[channel].reset(point) }
        if let focus, !items.contains(focus) { self.focus = items.last }
    }

    /// What the curve on the graph is given where the pointer is on the photo.
    private(set) var tone: Darkroom.Tone?
    /// Of all that the curve is given, and what that was.
    private(set) var histogram: Darkroom.Histogram?
    @ObservationIgnored private var counted: (photo: Photo, edits: Edits)?
    /// Of the picture as it's shown, from 0 to 1.
    @ObservationIgnored private var pointed: CGPoint?
    @ObservationIgnored private var isReading = false
    @ObservationIgnored private var isUnread = false

    /// Only with the graph there to see it on, and the picture as it will be.
    var readsTones: Bool { outline.open?.tool == .curves && !isMasking && look == .edited }

    func point(at place: CGPoint?) {
        guard place != pointed else { return }
        pointed = place
        read()
    }

    /// Counts the tones if what's below the curve has changed, and reads the
    /// one that's under the pointer now, skipping whatever there was no time
    /// for, as `draw` does.
    private func read() {
        isUnread = true
        guard !isReading else { return }
        isReading = true
        Task {
            while isUnread {
                isUnread = false
                await count()
                // Another photo being opened has the darkroom for itself.
                guard readsTones, opening == nil, let photo, let selected, let pointed else {
                    if tone != nil { tone = nil }
                    continue
                }
                let new = try? await darkroom.tone(of: photo, edits, under: selected, at: pointed)
                if self.photo == photo, self.selected == selected, tone != new { tone = new }
            }
            isReading = false
        }
    }

    /// Not while the curve itself is pulled: what it's given stays the same.
    private func count() async {
        guard opening == nil, let photo, let selected, layer?.tool == .curves else {
            if histogram != nil { (histogram, counted) = (nil, nil) }
            return
        }
        let below = edits.below(selected)
        guard counted?.photo != photo || counted?.edits != below else { return }
        let new = try? await darkroom.histogram(of: photo, edits, under: selected)
        if self.photo == photo, self.selected == selected { (histogram, counted) = (new, (photo, below)) }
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

    var items: [Item] {
        switch hand {
        case .brush: [.dial(.maskSize), .dial(.maskSoftness), .dial(.maskStrength)]
        case .linear: []
        case .circle: outline.open?.shapes.contains(.circle) == true ? [.dial(.maskSize), .dial(.maskSoftness)] : []
        case nil: layer?.items(of: channel).filter { $0 != .choice || layer?.tool != .raw || !decoders.isEmpty } ?? []
        }
    }

    /// In points, on screen.
    var brushRadius: CGFloat { Tune.leastBrush + brush.amount(.maskSize) * Tune.brushReach }

    /// Which of the mask's shapes is being set, of those the hand makes: the
    /// one last taken hold of, or the last there is.
    var shape: Int? {
        guard !isPainting, let shapes = layer?.mask.shapes else { return nil }
        func isMade(_ shape: Mask.Shape) -> Bool { hand == nil || Hand(shape) == hand }
        if let taken, shapes.indices.contains(taken), isMade(shapes[taken]) { return taken }
        return shapes.lastIndex(where: isMade)
    }

    var circle: Mask.Circle? { if let shape, case .circle(let circle) = layer?.mask.shapes[shape] { circle } else { nil } }

    /// Asked again with the same one, it's done.
    func mask(with new: Hand) {
        guard layer?.tool.isLayer == true else { return }
        withAnimation(Tune.open) {
            hand = hand == new ? nil : new
            focus = items.first
        }
        draw()
    }

    /// Goes on with what's there.
    func toggleMask() { mask(with: hand ?? outline.open?.shapes.last ?? .brush) }

    /// Paints or erases; a shape goes the other way round.
    func flipMask() {
        if isPainting { return isErasing.toggle() }
        guard isMasking, let shape else { return }
        note()
        change { $0.mask.shapes[shape] = $0.mask.shapes[shape].flipped }
    }

    func take(shape: Int) { taken = shape }

    /// With the others there are; where it is among them.
    func add(_ shape: Mask.Shape) -> Int {
        change { $0.mask.shapes.append(shape) }
        let index = (layer?.mask.shapes.count ?? 1) - 1
        taken = index
        // A new one has something to set.
        if focus == nil { focus = items.first }
        return index
    }

    func put(_ shape: Mask.Shape, at index: Int) {
        change { if $0.mask.shapes.indices.contains(index) { $0.mask.shapes[index] = shape } }
    }

    private func deleteShape() {
        guard let shape else { return }
        note()
        change { $0.mask.shapes.remove(at: shape) }
        taken = nil
        if let focus, !items.contains(focus) { self.focus = items.first }
    }

    /// `side` is the photo's long one as it's shown, in points.
    func startStroke(side: CGFloat) {
        history.note(edits)
        change { $0.mask.strokes.append(Stroke(radius: brushRadius / side, softness: brush.amount(.maskSoftness), strength: brush.amount(.maskStrength), isErasing: isErasing)) }
    }

    func paint(_ point: CGPoint) {
        change { layer in
            guard !layer.mask.strokes.isEmpty else { return }
            layer.mask.strokes[layer.mask.strokes.count - 1].points.append(point)
        }
    }

    func clearMask() {
        history.note(edits)
        change { $0.mask = Mask() }
        focus = items.first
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
        case .choice where layer.tool == .curves:
            let channels = Curve.Channel.allCases, index = channels.firstIndex(of: channel)! + Int(sign)
            if channels.indices.contains(index) { choose(channels[index]) }
        case .choice where layer.tool == .raw:
            guard let index = decoders.firstIndex(of: edits.decoder), decoders.indices.contains(index + Int(sign)) else { return }
            choose(decoder: decoders[index + Int(sign)])
        case .choice:
            let choice = layer.choice + Int(sign)
            if layer.tool.choices.indices.contains(choice) { choose(choice) }
        case .dial(let dial):
            note(focus)
            set(dial, to: value(of: dial) + sign * dial.step * (isBig ? Tune.bigStep : 1))
        case .point(_, let point):
            note(focus)
            move(point, by: CGSize(width: 0, height: sign * Tune.toneStep * (isBig ? Tune.bigStep : 1)))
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
