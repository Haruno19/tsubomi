import CoreGraphics
import Testing
@testable import TsubomiCore

struct FramingTests {
    /// Along each side the photo either fits in what the panels leave clear,
    /// in its middle, or covers all of it, however it got there.
    @Test func noPartCanBeStuckOrLost() {
        for _ in 0..<20000 {
            var framing = Framing()
            let w = CGFloat.random(in: 500...2600), h = CGFloat.random(in: 400...1500)
            let left = CGFloat.random(in: 0...240), right = CGFloat.random(in: 0...290), bottom = CGFloat.random(in: 0...80)
            framing.canvas = CGRect(x: 0, y: 0, width: w, height: h)
            framing.open = CGRect(x: 14, y: 48, width: w - 28, height: h - 62)
            framing.clear = Bool.random() ? framing.open : CGRect(x: left + 14, y: 48, width: max(w - left - right - 28, 40), height: max(h - 62 - bottom, 40))
            framing.photo = CGSize(width: .random(in: 200...4000), height: .random(in: 200...4000))
            framing.actual = .random(in: 0.3...4)
            #expect(framing.stops == framing.stops.sorted() && framing.stops[0] == framing.least)
            #expect(framing.stops.allSatisfy { $0 <= framing.most })
            var place = Framing.Place.open
            for _ in 0..<6 {
                switch Int.random(in: 0...3) {
                case 0: place = .clear
                case 1: place = framing.moved(place, by: CGSize(width: .random(in: -900...900), height: .random(in: -900...900)))
                default: place = framing.zoomed(place, to: min(max(framing.scale(of: place) * .random(in: 0.5...2), framing.least), framing.most),
                                                around: CGPoint(x: .random(in: 0...w), y: .random(in: 0...h)))
                }
                let frame = framing.frame(of: place), clear = framing.clear
                func holds(_ a: CGFloat, _ b: CGFloat, _ low: CGFloat, _ high: CGFloat) -> Bool {
                    b - a <= high - low + 0.01 ? abs((a + b) - (low + high)) < 0.02 : a <= low + 0.01 && b >= high - 0.01
                }
                if place != .open { #expect(holds(frame.minX, frame.maxX, clear.minX, clear.maxX) && holds(frame.minY, frame.maxY, clear.minY, clear.maxY)) }
            }
        }
    }
}
