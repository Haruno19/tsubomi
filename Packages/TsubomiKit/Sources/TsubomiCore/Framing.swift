import CoreGraphics

/// Where the photo lies in its canvas, all in points from the top left.
///
/// One rule covers every size: along each side the photo either fits in what
/// the panels leave clear, and is centred there, or it covers all of it. So
/// no part of it can ever be stuck under a panel, or lost off screen.
public struct Framing: Equatable, Sendable {
    public var canvas = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// What no panel covers.
    public var clear = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// As much of the canvas as the photo fills when panels may lie on it.
    public var open = CGRect(x: 0, y: 0, width: 1, height: 1)
    public var photo = CGSize(width: 1, height: 1)
    /// The scale at which the photo's pixels are the screen's.
    public var actual: CGFloat = 1

    public init() {}

    public enum Place: Equatable, Sendable {
        /// All in view, clear of the panels. This and `open` follow the window.
        case clear
        case open
        /// The point of the photo, from 0 to 1, that's in the middle of `clear`.
        case loose(scale: CGFloat, at: CGPoint)
    }

    private func fit(_ room: CGRect) -> CGFloat { min(room.width / photo.width, room.height / photo.height) }

    public var least: CGFloat { fit(clear) }
    public var most: CGFloat { max(actual * 8, fit(open) * 2) }

    /// Where zooming catches. Two too near to tell apart are one.
    public var stops: [CGFloat] {
        [fit(open), actual].reduce(into: [least]) { stops, scale in
            if scale > least, !stops.contains(where: { Self.isSame($0, scale, within: 0.05) }) { stops.append(scale) }
        }.sorted()
    }

    public static func isSame(_ a: CGFloat, _ b: CGFloat, within slack: CGFloat = 0.0005) -> Bool { abs(a / b - 1) < slack }

    public func scale(of place: Place) -> CGFloat {
        switch place {
        case .clear: least
        case .open: fit(open)
        case .loose(let scale, _): min(max(scale, least), most)
        }
    }

    public func frame(of place: Place) -> CGRect {
        let scale = scale(of: place)
        let size = CGSize(width: photo.width * scale, height: photo.height * scale)
        let center = switch place {
        case .clear: CGPoint(x: clear.midX, y: clear.midY)
        case .open: CGPoint(x: open.midX, y: open.midY)
        case .loose(_, let at): CGPoint(x: clear.midX + (0.5 - at.x) * size.width, y: clear.midY + (0.5 - at.y) * size.height)
        }
        func hold(_ center: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            length <= high - low ? (low + high) / 2 : min(max(center, high - length / 2), low + length / 2)
        }
        let x = hold(center.x, size.width, clear.minX, clear.maxX), y = hold(center.y, size.height, clear.minY, clear.maxY)
        return CGRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height)
    }

    /// At another scale, with what's under `point` staying there.
    public func zoomed(_ place: Place, to scale: CGFloat, around point: CGPoint) -> Place {
        if Self.isSame(scale, least) { return .clear }
        if Self.isSame(scale, fit(open)) { return .open }
        let old = frame(of: place)
        let under = CGPoint(x: (point.x - old.minX) / old.width, y: (point.y - old.minY) / old.height)
        let size = CGSize(width: photo.width * scale, height: photo.height * scale)
        return loose(CGPoint(x: point.x - under.x * size.width, y: point.y - under.y * size.height), size, scale)
    }

    public func moved(_ place: Place, by travel: CGSize) -> Place {
        let old = frame(of: place)
        let new = loose(CGPoint(x: old.minX + travel.width, y: old.minY + travel.height), old.size, scale(of: place))
        return frame(of: new) == old ? place : new
    }

    /// Taken from where it ends up, so that pushing against an edge doesn't
    /// have to be undone before it moves back.
    private func loose(_ origin: CGPoint, _ size: CGSize, _ scale: CGFloat) -> Place {
        func at(_ origin: CGPoint) -> CGPoint { CGPoint(x: (clear.midX - origin.x) / size.width, y: (clear.midY - origin.y) / size.height) }
        return .loose(scale: scale, at: at(frame(of: .loose(scale: scale, at: at(origin))).origin))
    }
}
