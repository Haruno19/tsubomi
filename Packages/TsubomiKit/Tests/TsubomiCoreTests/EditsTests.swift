import CoreGraphics
import Foundation
import Testing
@testable import TsubomiCore

struct EditsTests {
    @Test func keepsTheOrderThingsAreDoneIn() {
        var edits = Edits()
        for tool in [Tool.frame, .crop, .vignette, .raw, .adjust] { _ = edits.layer(for: tool) }
        #expect(edits.layers.map(\.tool) == [.raw, .vignette, .adjust, .crop, .frame])
    }

    @Test func onlyLayersCanBeMany() {
        var edits = Edits()
        #expect(edits.layer(for: .crop) == edits.layer(for: .crop))
        #expect(edits.layer(for: .adjust) != edits.layer(for: .adjust))
    }

    @Test func layersMoveOnlyAmongThemselves() {
        var edits = Edits([Layer(.raw), Layer(.adjust), Layer(.details), Layer(.crop)])
        let adjust = edits.layers[1].id
        #expect(!edits.canMove(adjust, by: -1))
        #expect(!edits.canMove(adjust, by: 2))
        #expect(!edits.canMove(edits.layers[3].id, by: -1))
        edits.move(adjust, by: 1)
        #expect(edits.layers.map(\.tool) == [.raw, .details, .adjust, .crop])
    }

    @Test func aCopyIsALayerOfItsOwn() {
        var hidden = Layer(.film, choice: 2)
        hidden.isHidden = true
        hidden.mask = Mask(.circle(Mask.Circle(center: Layer.middle, radius: 0.2)))
        var edits = Edits([Layer(.raw, [.exposure: 1]), hidden, Layer(.vignette, [.vignette: 5]), Layer(.adjust), Layer(.crop, choice: 1)])
        let copy = edits.duplicate(edits.layers[1].id)
        #expect(edits.layers.map(\.tool) == [.raw, .film, .film, .vignette, .adjust, .crop] && copy != nil && edits.layers[2].id == copy && copy != edits.layers[1].id)
        #expect(edits[copy]?.choice == 2 && edits[copy]?.mask == hidden.mask && edits[copy]?.isHidden == true)
        edits[copy]?.isHidden = false
        #expect(edits.layers[1].isHidden)
        // What there's only one of, and what does nothing yet.
        for index in [0, 4, 5] { _ = edits.duplicate(edits.layers[index].id) }
        #expect(edits.layers.count == 6)
    }

    /// It does nothing now, but it's not to be lost.
    @Test func aHiddenLayerIsKept() {
        var layer = Layer(.adjust, [.contrast: 5])
        layer.isHidden = true
        #expect(Edits([layer]).kept.layers == [layer])
    }

    @Test func aHiddenCropMovesNothing() {
        var crop = Layer(.crop, [.straighten: 5], choice: 1), frame = Layer(.frame, [.width: 50], choice: 1)
        (crop.crop.turns, crop.isHidden, frame.isHidden) = (1, true, true)
        #expect(Placement(Edits([crop, frame]), aspect: 1.5) == Placement(Edits(), aspect: 1.5))
    }

    @Test func puttingADialBackLeavesNothing() {
        var layer = Layer(.crop)
        for _ in 0..<3 { layer.set(.straighten, to: layer[.straighten] + 0.1) }
        #expect(layer[.straighten] == 0.3)
        for _ in 0..<3 { layer.set(.straighten, to: layer[.straighten] - 0.1) }
        #expect(layer.isUntouched)
    }

    @Test func saysWhatALayerDoes() {
        #expect(Layer(.film, [.grainOpacity: 22, .grainSize: 70]).summary == "Grain 22")
        #expect(Layer(.adjust, [.shadows: 20, .contrast: -8]).summary == "Contrast \u{2212}8, Shadows +20")
        var crop = Layer(.crop, choice: 3)
        (crop.crop.isSideways, crop.crop.turns) = (true, 3)
        #expect(crop.summary == "5:4, Turned \u{2212}90°")
    }

    @Test func aFilmBringsGrain() {
        var layer = Layer(.film)
        layer.choose(.kp1)
        #expect(layer.film == .kp1 && layer.values == [.grainOpacity: Layer.usualGrain])
        #expect(layer.summary == "Kodak Portra 400, Grain 25")
        // Changed or taken away, it's not put back by the next film.
        layer.set(.grainOpacity, to: 0)
        layer.choose(.tc1)
        #expect(layer.film == .tc1 && layer.values.isEmpty)
        layer.choose(nil)
        #expect(layer.isUntouched)
        // Nobody asked for the grain itself, so it goes with the film.
        layer.choose(.fs1)
        layer.choose(nil)
        #expect(layer.isUntouched)
        // Set by hand it stays.
        layer.set(.grainOpacity, to: 40)
        layer.choose(.fs1)
        layer.choose(nil)
        #expect(layer.values == [.grainOpacity: 40])
    }

    @Test func aRawFilesOwnRestIsRest() {
        var layer = Layer(.raw)
        layer.set(.kelvin, to: 5500, rest: 4830)
        #expect(layer.values == [.kelvin: 5500])
        layer.set(.kelvin, to: 4850, rest: 4830)
        #expect(layer.isUntouched)
    }

    @Test func historyTakesARunOfTouchesAsOne() {
        var history = History<Int>(sameTouch: 0.8)
        let start = Date.now
        for (index, value) in [0, 1, 2].enumerated() { history.note(value, touch: .dial(.contrast), at: start + Double(index) * 0.5) }
        #expect(history.undo(from: 3) == 0)
        #expect(history.redo(from: 0) == 3)
        history.note(3, touch: .dial(.contrast), at: start)
        history.note(4, touch: .dial(.contrast), at: start + 2)
        #expect(history.undo(from: 5) == 4)
    }

    @Test func undoSkipsWhatWasPutBack() {
        var history = History<Int>(sameTouch: 0.8)
        history.note(0)
        history.note(1)
        #expect(history.undo(from: 1) == 0)
        #expect(!history.canUndo)
    }
}

struct CropTests {
    /// Every handle, pulled anywhere: it stays in the photo, isn't tiny, and
    /// keeps its ratio.
    @Test func staysInThePhotoWhateverIsPulled() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<20000 {
            var crop = Crop()
            let aspect = Double.random(in: 0.4...2.5, using: &random)
            let ratio = Crop.Ratio.allCases.randomElement()!.value(aspect: aspect, isSideways: .random())
            crop.fit(ratio, aspect: aspect)
            for _ in 0..<4 {
                let point = CGPoint(x: .random(in: -0.5...1.5, using: &random), y: .random(in: -0.5...1.5, using: &random))
                crop.pull(Crop.Handle.allCases.randomElement()!, to: point, ratio: ratio, aspect: aspect)
                crop.move(by: CGSize(width: .random(in: -0.3...0.3, using: &random), height: .random(in: -0.3...0.3, using: &random)))
                #expect(Crop.whole.insetBy(dx: -1e-9, dy: -1e-9).contains(crop.rect))
                #expect(min(crop.rect.width, crop.rect.height) > 0.01)
                if let ratio { #expect(abs(crop.rect.width * aspect / crop.rect.height / ratio - 1) < 1e-6) }
            }
        }
    }

    /// As most small cameras take them: all of it is kept, lying or standing.
    @Test func fourThreeIsAllOfAFourThreePhoto() {
        for (aspect, isSideways) in [(4.0 / 3, false), (3.0 / 4, true)] {
            var crop = Crop()
            crop.fit(Crop.Ratio.fourThree.value(aspect: aspect, isSideways: isSideways), aspect: aspect)
            #expect(abs(crop.rect.width - 1) < 1e-9 && abs(crop.rect.height - 1) < 1e-9)
        }
        #expect(Crop.Ratio.fourThree.sidewaysName == "3:4")
    }

    @Test func theOppositeCornerStays() {
        var crop = Crop()
        crop.pull(.topLeft, to: CGPoint(x: 0.3, y: 0.2), ratio: nil, aspect: 1.5)
        #expect(abs(crop.rect.minX - 0.3) < 1e-9 && abs(crop.rect.minY - 0.2) < 1e-9 && crop.rect.maxX == 1 && crop.rect.maxY == 1)
    }

    @Test func fourTurnsAreNone() {
        var crop = Crop()
        crop.rect = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.5)
        let before = crop.rect
        crop.turn(clockwise: true)
        // What was at the left is now at the top.
        #expect(abs(crop.rect.minY - 0.1) < 1e-9 && abs(crop.rect.maxX - 0.8) < 1e-9)
        crop.turn(clockwise: false)
        #expect(crop.turns == 0 && abs(crop.rect.minX - before.minX) < 1e-9 && abs(crop.rect.minY - before.minY) < 1e-9)
    }
}
