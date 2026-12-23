/// How far along its line a setting is as it's dragged. It catches at some of
/// its values: there the pointer goes on for a bit and the setting doesn't.
///
/// The rest of the line is a little shorter for it, so the pointer and the
/// handle leave and arrive together, and no value is out of reach.
public struct Track: Equatable, Sendable {
    public let range: ClosedRange<Double>
    public let length: Double
    /// In order, each with how much of the line it holds.
    private let stops: [Stop]
    private struct Stop: Equatable { var value: Double, hold: Double }

    /// - Parameter holds: for where it rests, and for its marks.
    public init(_ dial: Dial, rest: Double, length: Double, holds: (rest: Double, mark: Double)) {
        (range, self.length) = (dial.range, length)
        stops = (dial.marks(rest: rest).map { Stop(value: $0, hold: holds.mark) } + [Stop(value: rest, hold: holds.rest)])
            // At an end the line stops by itself.
            .filter { $0.value > dial.range.lowerBound && $0.value < dial.range.upperBound }
            .sorted { $0.value < $1.value }
    }

    /// Of the line, for one of the setting.
    private var scale: Double { max(length - stops.reduce(0) { $0 + $1.hold }, length / 4) / (range.upperBound - range.lowerBound) }

    public func stops(at value: Double) -> Bool { stops.contains { $0.value == value } }

    /// In the middle of its hold for a value that has one: it's as far to get
    /// away on both sides.
    public func place(of value: Double) -> Double {
        stops.reduce((value - range.lowerBound) * scale) { place, stop in
            place + (stop.value < value ? stop.hold : stop.value == value ? stop.hold / 2 : 0)
        }
    }

    public func value(at place: Double) -> Double {
        var held = 0.0
        for stop in stops {
            let start = (stop.value - range.lowerBound) * scale + held
            if place < start { break }
            if place <= start + stop.hold { return stop.value }
            held += stop.hold
        }
        return min(max(range.lowerBound + (place - held) / scale, range.lowerBound), range.upperBound)
    }
}
