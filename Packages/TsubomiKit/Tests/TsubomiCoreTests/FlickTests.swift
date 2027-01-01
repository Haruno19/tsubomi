import CoreGraphics
import Testing
@testable import TsubomiCore

struct FlickTests {
    private let at = [CGPoint(x: 100, y: 100), CGPoint(x: 150, y: 120), CGPoint(x: 200, y: 105), CGPoint(x: 250, y: 90)]

    /// Each of `moves` is where that many fingers went from where they started.
    private func steps(_ moves: [(fingers: Int, x: Double, y: Double)], _ flick: inout Flick) -> [Int] {
        moves.map { move in flick.step(Dictionary(uniqueKeysWithValues: at.prefix(move.fingers).enumerated().map { ($0, CGPoint(x: $1.x + move.x, y: $1.y + move.y)) })) }
    }

    @Test func onceForEachTimeTheyreDown() {
        var flick = Flick(reach: 30)
        // They come down and leave one by one, and go on past where it counted.
        #expect(steps([(1, 0, 0), (2, 0, 2), (3, 0, 4), (3, 1, 20), (3, 2, 35), (3, 2, 90), (2, 2, 95), (1, 2, 99), (0, 0, 0)], &flick) == [0, 0, 0, 0, 1, 0, 0, 0, 0])
        #expect(steps([(3, 0, 0), (3, 0, -20), (3, 0, -40), (0, 0, 0)], &flick) == [0, 0, -1, 0])
    }

    @Test func onlyThreeAndOnlyUpOrDown() {
        var flick = Flick(reach: 30)
        #expect(steps([(2, 0, 0), (2, 0, 80), (0, 0, 0)], &flick) == [0, 0, 0])
        #expect(steps([(3, 0, 0), (3, 60, 35), (0, 0, 0)], &flick) == [0, 0, 0])
        // Mission Control, and its first finger to leave.
        #expect(steps([(3, 0, 0), (4, 0, 5), (4, 0, 60), (3, 0, 120), (0, 0, 0)], &flick) == [0, 0, 0, 0, 0])
    }

    @Test func itsHeldUntilTheLastIsLifted() {
        var flick = Flick(reach: 30)
        _ = steps([(2, 0, 0)], &flick)
        #expect(!flick.isHeld)
        for move in [(3, 0.0, 0.0), (3, 0, 40), (2, 0, 50), (1, 0, 50)] {
            _ = steps([move], &flick)
            #expect(flick.isHeld)
        }
        _ = steps([(0, 0, 0)], &flick)
        #expect(!flick.isHeld)
    }
}
