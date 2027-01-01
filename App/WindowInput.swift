import AppKit
import SwiftUI
import TsubomiCore

/// The window's keys, pinches and scrolling. Seen before any view gets them,
/// so they work wherever the last click went.
///
/// The menus show the same keys, but SwiftUI brings a menu up to date in its
/// own time: a tool just moved, or a change just made, would be missed.
final class WindowInput {
    private let model: AppModel
    private var loupe: Loupe { model.loupe }
    /// What two fingers are moving, and how far along its line it's been pushed.
    private var swipe: (dial: Dial, isAcross: Bool, place: Double)?

    init(model: AppModel) {
        self.model = model
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged, .magnify, .smartMagnify, .scrollWheel]) { event in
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
            default: return false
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
        default:
            switch character {
            case " ": model.look(isShifted ? .original : .sameCrop)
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
        guard event.momentumPhase.isEmpty, let focus = model.focus else { return }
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

    // MARK: Zooming

    /// A pinch zooms and two fingers move the photo. A mouse has only its
    /// wheel, so that zooms, and dragging moves; so does scrolling with ⌘.
    /// `false` when it isn't over the photo's canvas.
    private func zoom(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard model.photo != nil, let height = window.contentView?.bounds.height else { return false }
        if event.type == .scrollWheel, model.outline.open != nil, model.settingsFrame.contains(CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)) {
            slide(event)
            return true
        }
        let point = CGPoint(x: event.locationInWindow.x - loupe.canvas.minX, y: height - event.locationInWindow.y - loupe.canvas.minY)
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
