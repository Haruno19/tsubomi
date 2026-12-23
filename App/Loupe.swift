import AppKit
import SwiftUI
import TsubomiCore

/// How close the photo is looked at, and where.
@Observable final class Loupe {
    /// Set by the view that knows the room there is.
    var framing = Framing()
    /// Where the canvas is in the window.
    var canvas = CGRect.zero
    private(set) var place = Framing.Place.open
    /// Smaller than all in view it only gives, as if on a spring.
    private(set) var give: CGFloat = 1
    /// How hard it's been pushed against a stop, or past the smallest size.
    private var pressed = CGFloat.zero
    /// It was made smaller for the crop's corners, and goes back after.
    private var madeRoom = false

    /// How large it is beside its real pixels, unless it just fits.
    var percent: Int? {
        guard case .loose = place else { return nil }
        return Int((framing.scale(of: place) / framing.actual * 100).rounded())
    }

    func reset() { (place, give, pressed, madeRoom) = (.open, 1, 0, false) }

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
        madeRoom = false
        let to = min(max(from * exp(push), framing.least), framing.most)
        let ahead = stops.filter { !Framing.isSame($0, from) && ($0 > from) == (push > 0) }
        guard let next = push > 0 ? ahead.min() : ahead.max(), push > 0 ? to >= next : to <= next else {
            return place = framing.zoomed(place, to: to, around: point)
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(Tune.settle) { place = framing.zoomed(place, to: next, around: point) }
    }

    /// Fingers lifted: whatever was being pushed springs back.
    func endZoom() {
        pressed = 0
        if give != 1 { withAnimation(Tune.letGo) { give = 1 } }
    }

    private var middle: CGPoint { CGPoint(x: framing.clear.midX, y: framing.clear.midY) }

    func step(_ by: CGFloat) {
        withAnimation(Tune.open) { zoom(by: by * (Tune.zoomStep + Tune.stopHold), around: middle) }
        endZoom()
    }

    /// All in view; asked again, as large as the window takes.
    func fit() {
        madeRoom = false
        withAnimation(Tune.open) { place = place == .clear ? .open : .clear }
    }

    /// To the photo's own pixels, where the pointer is, and back.
    func toggleActual(at point: CGPoint? = nil) {
        madeRoom = false
        let isActual = Framing.isSame(framing.scale(of: place), framing.actual)
        withAnimation(Tune.open) { place = isActual ? .open : framing.zoomed(place, to: framing.actual, around: point ?? middle) }
    }

    func pan(by travel: CGSize) { place = framing.moved(place, by: travel) }

    /// Clear of the panels while there's something to hold at its edges, but
    /// only if it wasn't being looked at somewhere else.
    func makeRoom(_ isNeeded: Bool) {
        if isNeeded, place == .open {
            (place, madeRoom) = (.clear, true)
        } else if !isNeeded, madeRoom {
            (place, madeRoom) = (.open, false)
        }
    }
}
