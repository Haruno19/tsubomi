import AppKit
import SwiftUI
import TsubomiCore

/// The window's keys, pinches, swipes and scrolling. Seen before any view gets them,
/// so they work wherever the last click went.
///
/// The menus show the same keys, but SwiftUI brings a menu up to date in its
/// own time: a tool just moved, or a change just made, would be missed.
final class WindowInput {
    private let model: AppModel
    private var loupe: Loupe { model.loupe }
    /// What two fingers are moving, and how far along its line it's been pushed.
    private var swipe: (dial: Dial, isAcross: Bool, place: Double)?
    /// The layer two fingers came down on, and where they've gone since.
    /// Whether that's across isn't known at once.
    private var push: (layer: Layer.ID, travel: CGSize, isAcross: Bool?)?
    private var flick = Flick(reach: Tune.flickReach)
    /// When three fingers were last on the trackpad, or what was left of them.
    private var flicked: TimeInterval = 0

    init(model: AppModel) {
        self.model = model
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged, .magnify, .smartMagnify, .scrollWheel, .gesture]) { event in
            guard let window = event.window, window.identifier?.rawValue == AppModel.windowID, window.attachedSheet == nil else { return event }
            switch event.type {
            case .flagsChanged:
                withAnimation(Tune.hover) { model.showsNumbers = event.modifierFlags.contains(.command) }
                return event
            case .keyUp:
                if event.charactersIgnoringModifiers == " " { model.look(.edited) }
                return event
            case .keyDown:
                return self.press(event) ? nil : event
            case .gesture:
                self.touch(event, in: window)
                return event
            default:
                return self.zoom(event, in: window) ? nil : event
            }
        }
        // A key let go in another app is never heard of.
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                model.look(.edited)
                model.showsNumbers = false
            }
        }
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { withAnimation(Tune.open) { model.isFullScreen = name == NSWindow.didEnterFullScreenNotification } }
            }
        }
    }

    // MARK: Keys

    /// `false` for a key it doesn't know.
    private func press(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let character = event.charactersIgnoringModifiers?.lowercased()
        if flags == .command, let number = character.flatMap({ Int($0) }), model.tools.indices.contains(number - 1) {
            model.open(model.tools[number - 1])
            return true
        }
        if flags.subtracting(.shift) == .command {
            switch character {
            case "z": if flags.contains(.shift) { model.redo() } else { model.undo() }
            case "+", "=": loupe.step(1)
            case "-": loupe.step(-1)
            case "0": loupe.fit()
            case "s" where model.photo != nil: Task { await model.save() }
            case "e" where model.photo != nil: model.export()
            case "d" where model.selected != nil: model.selected.map(model.duplicate)
            default: return false
            }
            return true
        }
        if flags == .option {
            switch event.specialKey {
            case .upArrow: model.step(layer: 1)
            case .downArrow: model.step(layer: -1)
            default:
                guard character == " " else { return false }
                if let selected = model.selected { model.look(.without(selected)) }
            }
            return true
        }
        guard flags.isSubset(of: .shift) else { return false }
        let isShifted = flags.contains(.shift)
        switch event.specialKey {
        case .upArrow: model.moveFocus(-1)
        case .downArrow: model.moveFocus(1)
        case .leftArrow: model.nudge(-1, isBig: isShifted)
        case .rightArrow: model.nudge(1, isBig: isShifted)
        case .delete, .deleteForward, .backspace: model.delete()
        // All of it, where Esc would leave the mask first.
        case .carriageReturn, .enter: if model.selected != nil { model.close() } else { return false }
        default:
            switch character {
            case " ":
                // Option let go a moment before the space bar: it's still that.
                if event.isARepeat, case .without = model.look { break }
                model.look(isShifted ? .original : .sameCrop)
            case "b": model.toggleBackground()
            case "m": model.mask(with: .brush)
            case "l": model.mask(with: .linear)
            case "c": model.mask(with: .circle)
            case "h" where model.selected != nil: model.selected.map(model.toggleHidden)
            case "z": loupe.toggleActual()
            case "x" where model.isMasking: model.flipMask()
            case "r" where model.layer?.tool == .crop: model.turn(clockwise: !isShifted)
            case "\u{1B}": if model.notice != nil { model.dismissNotice() } else if model.isMasking { model.toggleMask() } else { model.close() }
            default: return false
            }
        }
        return true
    }

    // MARK: Settings

    /// Two fingers anywhere over the settings move the one that's chosen: up
    /// or right for more, whichever way scrolling is set to go. It stops when
    /// they do, since a setting that coasts can't be aimed. A curve's point
    /// goes both ways.
    private func slide(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty, event.timestamp - flicked > Tune.flickPause, let focus = model.focus else { return }
        let way: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let across = event.scrollingDeltaX * way, up = -event.scrollingDeltaY * way
        switch focus {
        case .dial, .point: break
        case .choice, .tint: return
        }
        guard event.hasPreciseScrollingDeltas else {
            // A wheel goes by notches.
            let notches = (abs(across) > abs(up) ? across : up).rounded(.awayFromZero)
            if notches != 0 { model.nudge(min(max(notches, -3), 3), isBig: false) }
            return
        }
        if case .point(_, let point) = focus {
            if event.phase == .began { model.note() }
            model.move(point, by: CGSize(width: across / Tune.settingLine, height: up / Tune.settingLine))
        }
        guard case .dial(let dial) = focus else { return }
        if event.phase == .began || swipe?.dial != dial { swipe = nil }
        if across != 0 || up != 0 {
            if swipe == nil {
                model.note()
                swipe = (dial, abs(across) > abs(up), model.track(of: dial).place(of: model.value(of: dial)))
            }
            if var now = swipe {
                // No further than the end, so turning back is felt at once.
                now.place = min(max(now.place + (now.isAcross ? across : up), 0), Tune.settingLine)
                swipe = now
                model.slide(dial, to: now.place)
            }
        }
        if event.phase == .ended || event.phase == .cancelled { swipe = nil }
    }

    /// Three fingers over the settings choose another: up for the one after, as
    /// if the list were pushed along. Nothing says so but the touches. Where
    /// macOS uses three fingers for Mission Control, it takes them first.
    private func touch(_ event: NSEvent, in window: NSWindow) {
        let fingers = event.touches(matching: .touching, in: nil).map { touch in
            ((touch.identity as AnyObject).hash as Int, CGPoint(x: touch.normalizedPosition.x * touch.deviceSize.width, y: touch.normalizedPosition.y * touch.deviceSize.height))
        }
        let step = flick.step(Dictionary(fingers) { first, _ in first })
        if flick.isHeld { flicked = event.timestamp }
        guard step != 0, model.outline.open != nil, let point = place(window.mouseLocationOutsideOfEventStream, in: window), model.settingsFrame.contains(point) else { return }
        let old = model.focus
        model.moveFocus(step)
        if model.focus != old { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }

    /// From the window's top left, as the views have it.
    private func place(_ point: CGPoint, in window: NSWindow) -> CGPoint? {
        window.contentView.map { CGPoint(x: point.x, y: $0.bounds.height - point.y) }
    }

    // MARK: Layers

    /// The one at a point of the window, the last on top.
    private func layer(at point: CGPoint) -> Layer.ID? {
        guard model.showsLayers, model.layersFrame.contains(point) else { return nil }
        let layers = model.edits.layers.reversed().map(\.id), row = Int(((point.y - model.layersFrame.minY - Tune.layersInset) / Tune.layerHeight).rounded(.down))
        return layers.indices.contains(row) ? layers[row] : nil
    }

    /// Two fingers sideways push the layer under them: left to delete it, right
    /// for its menu, once it's let go far enough. `false` when they aren't for a
    /// layer, or go up or down.
    private func push(_ event: NSEvent, at point: CGPoint, in window: NSWindow) -> Bool {
        // A wheel has no phases, and nothing to let go of.
        guard event.hasPreciseScrollingDeltas, !(event.phase.isEmpty && event.momentumPhase.isEmpty) else { return false }
        if event.phase == .began || event.phase == .mayBegin { push = layer(at: point).map { ($0, .zero, nil) } }
        guard var now = push else { return false }
        // It's done, and this is only the trackpad coasting.
        guard event.momentumPhase.isEmpty else { return now.isAcross == true }
        let way: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        now.travel.width += event.scrollingDeltaX * way
        now.travel.height += event.scrollingDeltaY * way
        if now.isAcross == nil, hypot(now.travel.width, now.travel.height) >= Tune.leastPush { now.isAcross = abs(now.travel.width) > abs(now.travel.height) }
        push = now
        guard now.isAcross == true else { return now.isAcross == nil }
        switch event.phase {
        case .ended where model.pushed?.isFar == true && now.travel.width < 0:
            model.delete(now.layer)
            model.stopPushing()
        case .ended where model.pushed?.isFar == true: offer(now.layer, in: window)
        case .ended, .cancelled: model.stopPushing()
        default: model.push(now.layer, by: now.travel.width)
        }
        return true
    }

    /// Under where the layer was pushed to, and not where it goes back to: with
    /// another display on the left, macOS throws a menu that opens by the edge to
    /// the other side of the screen.
    private func offer(_ id: Layer.ID, in window: NSWindow) {
        // From the run loop and not from a task: the menu keeps what opened it
        // waiting, and nothing would be drawn until it's closed.
        RunLoop.main.perform { [model] in
            MainActor.assumeIsolated {
                let aside = model.pushed?.offset ?? 0
                // The menu runs the loop once it's open, so that's when it goes back.
                RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { model.stopPushing() } }
                guard let layer = model.edits[id], let row = model.edits.layers.reversed().map(\.id).firstIndex(of: id), let view = window.contentView else { return }
                let menu = NSMenu(), chooser = Chooser()
                menu.autoenablesItems = false
                for (title, isEnabled, choose) in [("Duplicate", layer.canBeDuplicated, { model.duplicate(id) }), (layer.isHidden ? "Show" : "Hide", true, { model.toggleHidden(id) })] {
                    let item = menu.addItem(withTitle: title, action: #selector(Chooser.choose), keyEquivalent: "")
                    (item.target, item.isEnabled, item.representedObject) = (chooser, isEnabled, choose)
                }
                let frame = model.layersFrame
                let corner = CGPoint(x: frame.minX + Tune.layersInset + aside, y: view.bounds.height - (frame.minY + Tune.layersInset + CGFloat(row + 1) * Tune.layerHeight))
                // It only borrows who it tells.
                withExtendedLifetime(chooser) { _ = menu.popUp(positioning: nil, at: view.convert(corner, from: nil), in: view) }
            }
        }
    }

    private final class Chooser: NSObject {
        @objc func choose(_ item: NSMenuItem) { (item.representedObject as? () -> Void)?() }
    }

    // MARK: Zooming

    /// A pinch zooms and two fingers move the photo. A mouse has only its
    /// wheel, so that zooms, and dragging moves; so does scrolling with ⌘.
    /// `false` when it isn't over the photo's canvas.
    private func zoom(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard model.photo != nil, let place = place(event.locationInWindow, in: window) else { return false }
        if event.type == .scrollWheel, model.outline.open != nil, model.settingsFrame.contains(place) {
            slide(event)
            return true
        }
        if event.type == .scrollWheel, push(event, at: place, in: window) { return true }
        let point = CGPoint(x: place.x - loupe.canvas.minX, y: place.y - loupe.canvas.minY)
        guard loupe.framing.canvas.contains(point) else { return false }
        switch event.type {
        case .magnify:
            loupe.zoom(by: log(max(1 + event.magnification, 0.1)), around: point)
            if event.phase == .ended || event.phase == .cancelled { loupe.endZoom() }
        case .smartMagnify:
            loupe.toggleActual(at: point)
        default:
            if event.hasPreciseScrollingDeltas, !event.modifierFlags.contains(.command) {
                loupe.pan(by: CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
            } else if event.hasPreciseScrollingDeltas {
                loupe.zoom(by: event.scrollingDeltaY * Tune.scrollZoom, around: point)
                if event.phase == .ended || event.momentumPhase == .ended { loupe.endZoom() }
            } else {
                // Away from you is closer, whichever way scrolling is set to go.
                let turned = min(max(event.scrollingDeltaY, -3), 3) * (event.isDirectionInvertedFromDevice ? -1 : 1)
                withAnimation(Tune.settle) { loupe.zoom(by: turned * Tune.wheelNotch, around: point) }
                loupe.endZoom()
            }
        }
        return true
    }
}
