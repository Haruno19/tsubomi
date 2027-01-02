import CoreGraphics
import Testing
@testable import TsubomiCore

struct FramingTests {
    /// Along each side the photo either fits in the room there is, in its
    /// middle, or covers all of it, however it got there.
    @Test func noPartCanBeLost() {
        for _ in 0..<20000 {
            var framing = Framing()
            let w = CGFloat.random(in: 500...2600), h = CGFloat.random(in: 400...1500)
            framing.canvas = CGRect(x: 0, y: 0, width: w, height: h)
            framing.room = framing.canvas.insetBy(dx: 24, dy: 24)
            framing.photo = CGSize(width: .random(in: 200...4000), height: .random(in: 200...4000))
            framing.actual = .random(in: 0.3...4)
            #expect(framing.stops == framing.stops.sorted() && framing.stops[0] == framing.least)
            #expect(framing.stops.allSatisfy { $0 <= framing.most })
            var place = Framing.Place.whole
            for _ in 0..<6 {
                switch Int.random(in: 0...3) {
                case 0: place = .whole
                case 1: place = framing.moved(place, by: CGSize(width: .random(in: -900...900), height: .random(in: -900...900)))
                default: place = framing.zoomed(place, to: min(max(framing.scale(of: place) * .random(in: 0.5...2), framing.least), framing.most),
                                                around: CGPoint(x: .random(in: 0...w), y: .random(in: 0...h)))
                }
                let frame = framing.frame(of: place), room = framing.room
                func holds(_ a: CGFloat, _ b: CGFloat, _ low: CGFloat, _ high: CGFloat) -> Bool {
                    b - a <= high - low + 0.01 ? abs((a + b) - (low + high)) < 0.02 : a <= low + 0.01 && b >= high - 0.01
                }
                #expect(holds(frame.minX, frame.maxX, room.minX, room.maxX) && holds(frame.minY, frame.maxY, room.minY, room.maxY))
            }
        }
    }
}
