import CoreGraphics
import Foundation
import Testing
@testable import TsubomiCore

struct EditsFileTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Everything there is to save.
    private var full: Edits {
        var raw = Layer(.raw), adjust = Layer(.adjust), color = Layer(.color), crop = Layer(.crop, choice: 3), frame = Layer(.frame, choice: 2), film = Layer(.film, [.strength: 60, .grainOpacity: 12], choice: 3)
        // At the usual rest, but the file's own is another.
        raw.set(.kelvin, to: 5500, rest: 4830)
        raw.set(.exposure, to: -0.35)
        // As far as it goes, which isn't the same as untouched.
        raw.set(.recovery, to: 100)
        adjust.set(.contrast, to: 12)
        adjust.mask = [Stroke(points: [CGPoint(x: 0.25, y: 0.5), CGPoint(x: 0.3333, y: 0.1)], radius: 0.05, softness: 0.5, strength: 1, isErasing: false)]
        color[.shadows] = CGPoint(x: -0.25, y: 0.5)
        crop.crop.turns = 1
        crop.crop.rect = CGRect(x: 0.1, y: 0, width: 1 / 3, height: 1)
        frame.set(.width, to: 14)
        return Edits([raw, adjust, color, film, crop, frame])
    }

    @Test func comesBackAsItWas() throws {
        let edits = full, back = try EditsFile.decode(EditsFile.encode(edits), named: "a")
        #expect(back.layers.count == 6)
        for (a, b) in zip(edits.layers, back.layers) {
            #expect(a.tool == b.tool && a.values == b.values && a.choice == b.choice && a.tints == b.tints && a.mask == b.mask && a.crop == b.crop)
        }
    }

    @Test func isBesideThePhotoAndGoesWithTheLastEdit() async throws {
        let photo = try folder().appending(path: "IMG_1234.jpg"), file = EditsFile()
        #expect(try await file.load(for: photo).layers.isEmpty)
        try await file.save(full, for: photo)
        let saved = photo.deletingLastPathComponent().appending(path: "IMG_1234.jpg.tsubomi")
        #expect(FileManager.default.fileExists(atPath: saved.path))
        #expect(try await file.load(for: photo).layers.count == 6)
        // Opened and not touched is no edit.
        try await file.save(Edits([Layer(.adjust)]), for: photo)
        #expect(!FileManager.default.fileExists(atPath: saved.path))
    }

    /// It was British at first.
    @Test func colorByItsOldName() throws {
        #expect(try EditsFile.decode(Data(#"{"version": 1, "layers": [{"tool": "colour", "values": {"balance": 5}}]}"#.utf8), named: "a").layers.map(\.tool) == [.color])
        #expect(try Config(text: #"{ tools: ["colour", "film"] }"#).tools.prefix(3) == [.color, .film, .raw])
    }

    @Test func whatItCantReadIsAnError() {
        #expect(throws: TsubomiError.newerEdits(file: "a")) { try EditsFile.decode(Data(#"{"version": 2, "looks": []}"#.utf8), named: "a") }
        for text in ["", "{}", #"{"version": 1, "layers": [{"tool": "glow"}]}"#, #"{"version": 1, "layers": [{"tool": "adjust", "values": {"glow": 1}}]}"#,
                     #"{"version": 1, "layers": [{"tool": "crop", "crop": {"turns": 0, "isSideways": false, "rect": [0, 0, 3, 1]}}]}"#] {
            #expect(throws: TsubomiError.unreadableEdits(file: "a")) { try EditsFile.decode(Data(text.utf8), named: "a") }
        }
    }
}

struct ConfigTests {
    @Test func theTemplateIsTheDefaults() throws { #expect(try Config(text: ConfigHome.template) == Config()) }

    @Test func toolsAreAlwaysAllThere() throws {
        let config = try Config(text: #"{ tools: ["film", "crop", "film"] }"#)
        #expect(config.tools == [.film, .crop, .raw, .adjust, .details, .color, .vignette, .frame])
    }

    @Test func aMistakeSaysWhatTheNamesAre() {
        #expect(throws: TsubomiError.invalidConfig(file: "config.json", reason: "panels: “loose” isn't “docked” or “floating”")) { try Config(text: #"{ panels: "loose" }"#) }
    }

    @Test func savingKeepsComments() throws {
        let home = ConfigHome(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        var config = try home.load()
        config.panels = .floating
        config.tools.swapAt(0, 1)
        try home.save(config)
        let text = try String(contentsOf: home.file, encoding: .utf8)
        #expect(try home.load() == config)
        #expect(text.contains("// Behind the photo") && text.contains(#"panels: "floating","#) && text.contains(#"["crop", "raw", "#))
    }
}
