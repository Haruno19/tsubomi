import CoreGraphics
import Testing
@testable import TsubomiCore

struct CurveTests {
    private func curve(_ points: (Double, Double)...) throws -> Curve { try #require(Curve(points.map { CGPoint(x: $0.0, y: $0.1) })) }
    private let tones = (0...200).map { Double($0) / 200 }

    @Test func startsStraight() {
        let curve = Curve()
        #expect(curve.isStraight && tones.allSatisfy { abs(curve.value(at: $0) - $0) < 1e-12 })
    }

    @Test func goesThroughItsPoints() throws {
        let curve = try curve((0.1, 0.2), (0.4, 0.3), (0.7, 0.9), (0.95, 0.8))
        for point in curve.points { #expect(abs(curve.value(at: point.x) - point.y) < 1e-9) }
        // Level past its ends.
        #expect(curve.value(at: 0) == 0.2 && curve.value(at: 1) == 0.8)
    }

    /// Whatever the points, no tone is lighter or darker than those around it.
    @Test func neverGoesPastAPoint() throws {
        for _ in 0..<300 {
            var x = 0.0, points: [CGPoint] = []
            while x <= 1 { points.append(CGPoint(x: x, y: .random(in: 0...1))); x += .random(in: 0.02...0.5) }
            guard let curve = Curve(points) else { continue }
            for (from, to) in zip(points, points.dropFirst()) {
                let values = (0...20).map { curve.value(at: from.x + (to.x - from.x) * Double($0) / 20) }
                #expect(values.allSatisfy { $0 >= min(from.y, to.y) - 1e-9 && $0 <= max(from.y, to.y) + 1e-9 })
                // And without turning back on the way.
                let steps = zip(values, values.dropFirst()).map { $1 - $0 }
                #expect(steps.allSatisfy { $0 * (to.y - from.y) >= -1e-9 })
            }
        }
    }

    @Test func aPointIsPutOnTheLine() throws {
        var curve = try curve((0, 0), (0.5, 0.7), (1, 1))
        let before = curve.value(at: 0.25)
        #expect(curve.add(at: 0.25) == 1 && curve.points[1] == CGPoint(x: 0.25, y: before) && curve.points.count == 4)
        // There's no room by another, nor past the ends.
        #expect(curve.add(at: 0.26) == nil && curve.add(at: 0.005) == nil && curve.add(at: 1) == nil && curve.add(at: -0.1) == nil && curve.points.count == 4)
    }

    @Test func pointsKeepTheirOrder() throws {
        var curve = try curve((0, 0), (0.5, 0.5), (1, 1))
        curve.move(1, to: CGPoint(x: 1.4, y: 1.4))
        #expect(curve.points[1].x < 1 && curve.points[1].y == 1)
        curve.move(0, to: CGPoint(x: -1, y: 0.1))
        #expect(curve.points[0] == CGPoint(x: 0, y: 0.1))
        curve.move(2, to: CGPoint(x: 0, y: 1))
        #expect(curve.points[2].x > curve.points[1].x && Curve(curve.points) != nil)
    }

    @Test func puttingPointsBackLeavesNothing() throws {
        var layer = Layer(.curves)
        #expect(layer.isUntouched && layer.items(of: .all) == [.choice, .point(.all, 0), .point(.all, 1)])
        #expect(layer[.all].add(at: 0.5) == 1)
        // It does nothing yet.
        #expect(layer.isUntouched && layer.items(of: .all).count == 4 && layer.items(of: .red).count == 3 && layer.summary.isEmpty)
        layer[.all].move(1, to: CGPoint(x: 0.5, y: 0.62))
        layer[.all].move(0, to: CGPoint(x: 0, y: 0.08))
        #expect(!layer.isUntouched && layer.summary == "0 → 8, 50 → 62")
        layer[.all].reset(1)
        layer[.all].reset(0)
        #expect(layer.isUntouched && layer[.all] == Curve())
        // One color's is as much of a change as all of them.
        layer[.green].move(0, to: CGPoint(x: 0, y: 0.05))
        layer[.green].move(1, to: CGPoint(x: 1, y: 0.9))
        layer[.all].move(1, to: CGPoint(x: 1, y: 0.95))
        #expect(!layer.isUntouched && layer.summary == "100 → 95, Green 0 → 5, 100 → 90")
        layer[.green] = Curve()
        layer[.all] = Curve()
        #expect(layer.isUntouched && layer.curves.isEmpty)
        // An end moved along the straight line isn't at rest: it cuts off the tones past it.
        layer[.all].move(0, to: CGPoint(x: 0.1, y: 0.1))
        #expect(!layer.isUntouched)
    }
}
