import Testing
@testable import TsubomiCore

struct TrackTests {
    private func track(_ dial: Dial, rest: Double? = nil) -> Track { Track(dial, rest: rest ?? dial.rest, length: 220, holds: (10, 5)) }

    @Test func catchesAtZeroAndLessAtItsMarks() {
        let track = track(.contrast), places = Array(stride(from: 0, through: 220, by: 0.25))
        func held(_ value: Double) -> Double { Double(places.count { track.value(at: $0) == value }) / 4 }
        #expect(abs(held(0) - 10) <= 0.25 && abs(held(25) - 5) <= 0.25 && abs(held(-75) - 5) <= 0.25)
        #expect(held(10) <= 0.25)
        #expect(track.stops(at: 0) && track.stops(at: -50) && !track.stops(at: 49))
    }

    /// However it's dragged, there and back ends where it began.
    @Test(arguments: Dial.allCases) func everyValueIsInReach(_ dial: Dial) {
        for rest in [dial.rest, dial.settled(dial.rest + (dial.range.upperBound - dial.range.lowerBound) * 0.037)] {
            let track = track(dial, rest: rest)
            for part in 0...200 {
                let value = dial.settled(dial.range.lowerBound + (dial.range.upperBound - dial.range.lowerBound) * Double(part) / 200)
                #expect(dial.settled(track.value(at: track.place(of: value))) == value)
            }
            #expect(track.value(at: 0) == dial.range.lowerBound && track.value(at: 220) == dial.range.upperBound)
            #expect(track.value(at: -50) == dial.range.lowerBound && track.value(at: 400) == dial.range.upperBound)
            let values = stride(from: 0, through: 220, by: 0.5).map(track.value)
            #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 })
        }
    }

    /// The camera's white balance is where it rests, and daylight isn't right beside it.
    @Test func marksKeepClearOfWhereItRests() {
        #expect(Dial.kelvin.marks(rest: 5350) == [3200, 4000, 6500, 7500])
        #expect(Dial.grainSize.marks(rest: 50) == [25, 75])
        #expect(Dial.straighten.marks(rest: 0).isEmpty)
    }
}
