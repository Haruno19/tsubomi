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
        case .delete, .deleteForward, .backspace: if let selected = model.selected { model.delete(selected) }
        default:
            switch character {
            case " ": model.look(isShifted ? .original : .sameCrop)
            case "b": model.toggleBackground()
            case "m": model.togglePainting()
            case "z": loupe.toggleActual()
            case "x" where model.isPainting: model.isErasing.toggle()
            case "r" where model.layer?.tool == .crop: model.turn(clockwise: !isShifted)
            case "\u{1B}": if model.notice != nil { model.dismissNotice() } else if model.isPainting { model.togglePainting() } else { model.close() }
            default: return false
            }
        }
        return true
    }

    // MARK: Zooming

    /// A pinch zooms and two fingers move the photo. A mouse has only its
    /// wheel, so that zooms, and dragging moves; so does scrolling with ⌘.
    /// `false` when it isn't over the photo's canvas.
    private func zoom(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard model.photo != nil, let height = window.contentView?.bounds.height else { return false }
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
