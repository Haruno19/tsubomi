import CoreGraphics

/// How light each tone comes out: a smooth line through a few points, where x
/// is how light it is and y how light it becomes. Both go from 0, black, to 1.
public struct Curve: Equatable, Sendable {
    /// What a curve is for: the three colors together, one of them, or only
    /// how light they are. Color tints the shadows without making them lighter;
    /// more red in them here is more light, too, and at any tone. More contrast
    /// for the three together makes colors stronger; the luminance's doesn't.
    public enum Channel: String, CaseIterable, Sendable {
        case all, red, green, blue, luminance

        public var name: String { self == .all ? "RGB" : rawValue.capitalized }

        /// What goes through it: each of the three colors, or only one thing.
        public var sources: [Channel] { self == .all ? [.red, .green, .blue] : [self] }
    }

    /// From the left. The first and the last are its ends, always there.
    public private(set) var points = ends
    private static let ends = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)]
    /// Any nearer, and between two points there would be a step.
    private static let gap = 0.02

    public init() {}

    /// `nil` when they don't make a line from left to right.
    public init?(_ points: [CGPoint]) {
        guard points.count >= 2, zip(points, points.dropFirst()).allSatisfy({ $0.x < $1.x }), points.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }) else { return nil }
        self.points = points
    }

    /// Whether every tone stays as it is.
    public var isStraight: Bool { points.indices.allSatisfy { !isMoved($0) } }

    public func isEnd(_ index: Int) -> Bool { index == 0 || index == points.count - 1 }

    /// Off the straight line, or for an end from its corner.
    func isMoved(_ index: Int) -> Bool {
        let point = points[index]
        return isEnd(index) ? point != Self.ends[index == 0 ? 0 : 1] : abs(point.x - point.y) > 0.0005
    }

    // MARK: Changing

    /// Puts a point on the line where it is now, and says which it is. `nil`
    /// when there's no room for one.
    public mutating func add(at x: Double) -> Int? {
        guard let index = points.firstIndex(where: { $0.x > x }), index > 0, x - points[index - 1].x >= Self.gap, points[index].x - x >= Self.gap else { return nil }
        points.insert(CGPoint(x: x, y: value(at: x)), at: index)
        return index
    }

    /// As far as its neighbours let it.
    public mutating func move(_ index: Int, to point: CGPoint) {
        guard points.indices.contains(index) else { return }
        let least = index == 0 ? 0 : points[index - 1].x + Self.gap, most = index == points.count - 1 ? 1 : points[index + 1].x - Self.gap
        points[index] = CGPoint(x: max(min(point.x, most), least), y: min(max(point.y, 0), 1))
    }

    /// An end goes back to its corner, and any other point goes away.
    public mutating func reset(_ index: Int) {
        guard points.indices.contains(index) else { return }
        if isEnd(index) { points[index] = Self.ends[index == 0 ? 0 : 1] } else { points.remove(at: index) }
    }

    // MARK: Reading

    /// Level before the first point and after the last.
    ///
    /// Between two points it never goes past either (Fritsch and Carlson's
    /// monotone cubic): with a common spline, lifting the midtones could turn
    /// the shadows around or cut the highlights off.
    public func value(at x: Double) -> Double {
        guard let next = points.firstIndex(where: { $0.x > x }) else { return points[points.count - 1].y }
        guard next > 0 else { return points[0].y }
        let from = points[next - 1], to = points[next], width = to.x - from.x, t = (x - from.x) / width
        let value = (1 + 2 * t) * (1 - t) * (1 - t) * from.y + t * (1 - t) * (1 - t) * width * slope(at: next - 1)
            + t * t * (3 - 2 * t) * to.y + t * t * (t - 1) * width * slope(at: next)
        return min(max(value, 0), 1)
    }

    private func slope(at index: Int) -> Double {
        func width(_ index: Int) -> Double { points[index + 1].x - points[index].x }
        func rise(_ index: Int) -> Double { (points[index + 1].y - points[index].y) / width(index) }
        let last = points.count - 1
        guard last > 1 else { return rise(0) }
        if isEnd(index) {
            // Going on with the bend of the next two stretches.
            let (near, far) = index == 0 ? (0, 1) : (last - 1, last - 2)
            let slope = ((2 * width(near) + width(far)) * rise(near) - width(near) * rise(far)) / (width(near) + width(far))
            if slope * rise(near) <= 0 { return 0 }
            return abs(slope) > 3 * abs(rise(near)) ? 3 * rise(near) : slope
        }
        let before = rise(index - 1), after = rise(index)
        // A top or a bottom is level.
        guard before * after > 0 else { return 0 }
        let one = 2 * width(index) + width(index - 1), two = width(index) + 2 * width(index - 1)
        return (one + two) / (one / before + two / after)
    }
}
