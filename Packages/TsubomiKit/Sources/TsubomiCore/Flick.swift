import CoreGraphics

/// Three fingers going up or down together, told from where each of them is on
/// the trackpad: macOS has a word for two fingers and keeps the rest to itself.
public struct Flick: Sendable {
    /// How far they go before it counts, in points on the trackpad.
    private let reach: Double
    /// Where the three were when the last of them came down.
    private var start: [Int: CGPoint]?
    private var isOver = false
    /// From the third finger on, until they're all lifted. They never leave at
    /// once, and what the last two do on their way isn't a scroll.
    public private(set) var isHeld = false

    public init(reach: Double) { self.reach = reach }

    /// 1 for up and -1 for down, once for each time they're put down; 0 for
    /// anything else. `fingers` are those touching, whichever moved, from the
    /// trackpad's bottom left.
    public mutating func step(_ fingers: [Int: CGPoint]) -> Int {
        if fingers.isEmpty { self = Flick(reach: reach) }
        guard fingers.count >= 3 else { return 0 }
        isHeld = true
        // Four are for macOS, also once one of them is lifted.
        if fingers.count > 3 { isOver = true }
        guard !isOver else { return 0 }
        guard let start, start.keys == fingers.keys else {
            self.start = fingers
            return 0
        }
        let across = fingers.reduce(0) { $0 + $1.value.x - start[$1.key]!.x } / 3, up = fingers.reduce(0) { $0 + $1.value.y - start[$1.key]!.y } / 3
        guard abs(up) >= reach, abs(up) > abs(across) else { return 0 }
        isOver = true
        return up > 0 ? 1 : -1
    }
}
