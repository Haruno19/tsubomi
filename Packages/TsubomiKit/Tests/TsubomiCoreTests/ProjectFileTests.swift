import CoreGraphics
import Foundation
import Testing
@testable import TsubomiCore

struct ProjectFileTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Everything there is to save.
    private var full: Edits {
        var raw = Layer(.raw), adjust = Layer(.adjust), color = Layer(.color), crop = Layer(.crop, choice: 3), frame = Layer(.frame, choice: 2), film = Layer(.film, [.strength: 60, .grainOpacity: 12], choice: 3), vignette = Layer(.vignette, [.vignette: -40]), curves = Layer(.curves)
        curves[.all] = Curve([CGPoint(x: 0, y: 0.05), CGPoint(x: 0.3333, y: 0.4), CGPoint(x: 1, y: 0.96)])!
        curves[.blue] = Curve([CGPoint(x: 0, y: 0.1), CGPoint(x: 1, y: 1)])!
        curves[.luminance] = Curve([CGPoint(x: 0, y: 0), CGPoint(x: 0.6, y: 0.5), CGPoint(x: 1, y: 1)])!
        vignette.center = CGPoint(x: 0.3125, y: 0.7)
        // At the usual rest, but the file's own is another.
        raw.set(.kelvin, to: 5500, rest: 4830)
        raw.set(.exposure, to: -0.35)
        // As far as it goes, which isn't the same as untouched.
        raw.set(.recovery, to: 100)
        adjust.set(.contrast, to: 12)
        adjust.mask = Mask(.linear(Mask.Linear(from: CGPoint(x: 0.5, y: 0), to: CGPoint(x: 0.4, y: 0.6))),
                           strokes: [Stroke(points: [CGPoint(x: 0.25, y: 0.5), CGPoint(x: 0.3333, y: 0.1)], radius: 0.05, softness: 0.5, strength: 1, isErasing: false)])
        film.mask = Mask(.circle(Mask.Circle(center: CGPoint(x: 0.3, y: 0.6), radius: 0.2, softness: 0.35, isOutside: true)), .linear(Mask.Linear(from: CGPoint(x: 0, y: 1), to: CGPoint(x: 0, y: 0.5))),
                         .circle(Mask.Circle(center: CGPoint(x: 0.8, y: 0.1), radius: 0.05)))
        color[.shadows] = CGPoint(x: -0.25, y: 0.5)
        color.isHidden = true
        crop.crop.turns = 1
        crop.crop.rect = CGRect(x: 0.1, y: 0, width: 1 / 3, height: 1)
        frame.set(.width, to: 14)
        return Edits([raw, adjust, curves, color, film, vignette, crop, frame], decoder: "LX5")
    }

    @Test func comesBackAsItWas() throws {
        let edits = full, back = try ProjectFile.decode(ProjectFile.encode(edits, of: "a.jpg"), named: "a").edits
        #expect(back.layers.count == 8 && back.decoder == "LX5")
        for (a, b) in zip(edits.layers, back.layers) {
            #expect(a.tool == b.tool && a.values == b.values && a.choice == b.choice && a.tints == b.tints && a.mask == b.mask && a.crop == b.crop && a.center == b.center && a.curves == b.curves && a.isHidden == b.isHidden)
        }
    }

    @Test func holdsThePhotoAndItsLayers() async throws {
        let folder = try folder(), photo = folder.appending(path: "IMG_1234.jpg"), project = folder.appending(path: "Garden.tsubomi"), file = ProjectFile()
        try Data("a photo".utf8).write(to: photo)
        try await file.create(project, full, of: photo, preview: Data("small".utf8), icon: nil)
        // It has all it needs, wherever it goes and whatever happens to the photo.
        try FileManager.default.removeItem(at: photo)
        let moved = folder.appending(path: "Elsewhere.tsubomi")
        try FileManager.default.moveItem(at: project, to: moved)
        let contents = try await file.open(moved)
        #expect(try contents.edits.layers.count == 8 && !contents.isLoose && Data(contentsOf: contents.photo) == Data("a photo".utf8))
        #expect(try moved.resourceValues(forKeys: [.isPackageKey]).isPackage == true)
        let pictures = moved.appending(path: "QuickLook")
        #expect(try Data(contentsOf: pictures.appending(path: "Preview.jpg")) == Data("small".utf8))
        // Tagged in the Finder, which is to stay when it's saved again.
        let tag = Data("tag".utf8), born = try moved.resourceValues(forKeys: [.creationDateKey]).creationDate, number = try FileManager.default.attributesOfItem(atPath: moved.path)[.systemFileNumber] as? Int
        #expect(tag.withUnsafeBytes { setxattr(moved.path, "com.apple.metadata:_kMDItemUserTags", $0.baseAddress, tag.count, 0, 0) } == 0)
        let icon = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        // One from when the picture had another name.
        try Data("old".utf8).write(to: pictures.appending(path: "Thumbnail.jpg"))
        try await file.update(moved, full, of: contents.photo, preview: Data("new".utf8), icon: icon)
        #expect(try FileManager.default.contentsOfDirectory(atPath: pictures.path) == ["Preview.jpg"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: moved.path).sorted() == ["IMG_1234.jpg", "Icon\r", "QuickLook", "edits.json"])
        // To the Finder it's a new file, or it would show the icon it had.
        #expect(try FileManager.default.attributesOfItem(atPath: moved.path)[.systemFileNumber] as? Int != number)
        #expect(getxattr(moved.path, "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, 0) == tag.count)
        #expect(try moved.resourceValues(forKeys: [.creationDateKey]).creationDate == born && moved.resourceValues(forKeys: [.isPackageKey]).isPackage == true)
        // Again, from inside itself, with a layer that was opened and not touched.
        try await file.update(moved, Edits([Layer(.vignette, [.vignette: 5]), Layer(.adjust)]), of: contents.photo, preview: nil, icon: nil)
        #expect(try await file.open(moved).edits.layers.map(\.tool) == [.vignette])
        // And over another one.
        try await file.create(moved, full, of: contents.photo, preview: nil, icon: nil)
        #expect(try await file.open(moved).edits.layers.count == 8)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["Elsewhere.tsubomi"])
    }

    /// Before there were projects the edits were a file beside the photo.
    @Test func opensEditsFromBefore() async throws {
        let photo = try folder().appending(path: "IMG_1.jpeg"), loose = photo.appendingPathExtension("tsubomi")
        try Data(#"{"version": 1, "layers": [{"tool": "adjust", "values": {"contrast": 5}}]}"#.utf8).write(to: loose)
        let contents = try await ProjectFile().open(loose)
        #expect(contents.isLoose && contents.photo.path == photo.path && contents.edits.layers.first?.values == [.contrast: 5])
    }

    @Test func staysInItsFolder() async throws {
        let folder = try folder(), project = folder.appending(path: "a.tsubomi", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try Data("not yours".utf8).write(to: folder.appending(path: "other.jpg"))
        for text in ["", #"{"version": 1, "layers": []}"#, #"{"version": 1, "photo": "../other.jpg", "layers": []}"#, #"{"version": 1, "photo": "gone.jpg", "layers": []}"#] {
            try Data(text.utf8).write(to: project.appending(path: "edits.json"))
            await #expect(throws: TsubomiError.unreadableProject(file: "a.tsubomi")) { try await ProjectFile().open(project) }
        }
    }

    /// The README describes the file for whoever wants to read one: its example
    /// is one Tsubomi would write, and its table has every name there is.
    @Test func readmeIsRight() throws {
        let file = URL(filePath: #filePath), root = (0..<5).reduce(file) { url, _ in url.deletingLastPathComponent() }
        let text = try String(contentsOf: root.appending(path: "README.md"), encoding: .utf8)
        let example = try Data(#require(text.split(separator: "```json\n").dropFirst().first?.split(separator: "```").first).utf8)
        let (edits, photo) = try ProjectFile.decode(example, named: "README")
        let written = try ProjectFile.encode(edits, of: #require(photo))
        #expect(try JSONSerialization.jsonObject(with: written) as? NSDictionary == JSONSerialization.jsonObject(with: example) as? NSDictionary)
        #expect(edits.layers.map(\.tool) == [.raw, .adjust, .curves, .color, .film, .vignette, .crop, .frame])
        // Curves has no settings by name, only its line.
        for tool in Tool.allCases where tool != .curves {
            let row = try #require(text.split(separator: "\n").first { $0.hasPrefix("| `\(tool.rawValue)` | `") })
            let named = Set(row.matches(of: /`([^`]+)`/).map { String($0.1) }).subtracting([tool.rawValue])
            let dials = tool.items.compactMap { if case .dial(let dial) = $0 { dial.rawValue } else { nil } }
            #expect(named == Set(dials + tool.choices.dropFirst()).subtracting([tool.rawValue]), "\(tool.rawValue)")
        }
    }

    /// One that names its decoder is for a Tsubomi that has them. The others,
    /// and all from before, have macOS's, and nothing else to keep them from
    /// the last one.
    @Test func onlyADecoderNeedsANewerTsubomi() throws {
        func version(_ edits: Edits) throws -> Int? { try (JSONSerialization.jsonObject(with: ProjectFile.encode(edits, of: "a.RW2")) as? [String: Any])?["version"] as? Int }
        #expect(try version(full) == 4 && version(Edits(full.layers)) == 3)
        #expect(try ProjectFile.decode(Data(#"{"version": 3, "layers": [{"tool": "raw", "values": {"exposure": 1}}]}"#.utf8), named: "a").edits.decoder == nil)
    }

    /// A mask had one shape at most.
    @Test func aShapeFromBefore() throws {
        let text = #"{"version": 2, "layers": [{"tool": "adjust", "shape": {"from": [0.5, 0.1], "to": [0.5, 0.6]}}, {"tool": "film", "choice": "KP1"}]}"#
        #expect(try ProjectFile.decode(Data(text.utf8), named: "a").edits.layers.map(\.mask) == [Mask(.linear(Mask.Linear(from: CGPoint(x: 0.5, y: 0.1), to: CGPoint(x: 0.5, y: 0.6)))), Mask()])
    }

    /// It was British at first.
    @Test func colorByItsOldName() throws {
        #expect(try ProjectFile.decode(Data(#"{"version": 1, "layers": [{"tool": "colour", "values": {"balance": 5}}]}"#.utf8), named: "a").edits.layers.map(\.tool) == [.color])
        #expect(try Config(text: #"{ tools: ["colour", "film"] }"#).tools.prefix(3) == [.color, .film, .raw])
    }

    @Test func whatItCantReadIsAnError() {
        #expect(throws: TsubomiError.newerProject(file: "a")) { try ProjectFile.decode(Data(#"{"version": 99, "looks": []}"#.utf8), named: "a") }
        for text in ["", "{}", #"{"version": 1, "layers": [{"tool": "glow"}]}"#, #"{"version": 1, "layers": [{"tool": "adjust", "values": {"glow": 1}}]}"#,
                     #"{"version": 2, "layers": [{"tool": "adjust", "shape": {"radius": 0.2}}]}"#, #"{"version": 3, "layers": [{"tool": "adjust", "shapes": [{"radius": 0.2}]}]}"#, #"{"version": 2, "layers": [{"tool": "curves", "curve": "0,0"}]}"#,
                     #"{"version": 2, "layers": [{"tool": "curves", "curve": "0,0 0.5,0.4 0.5,0.6 1,1"}]}"#, #"{"version": 2, "layers": [{"tool": "curves", "curve": "0,0 1,x"}]}"#,
                     #"{"version": 2, "layers": [{"tool": "curves", "channels": {"cyan": "0,0 1,1"}}]}"#, #"{"version": 2, "layers": [{"tool": "curves", "channels": {"red": "1,1"}}]}"#,
                     #"{"version": 1, "layers": [{"tool": "crop", "crop": {"turns": 0, "isSideways": false, "rect": [0, 0, 3, 1]}}]}"#] {
            #expect(throws: TsubomiError.unreadableProject(file: "a")) { try ProjectFile.decode(Data(text.utf8), named: "a") }
        }
    }
}

struct ConfigTests {
    @Test func theTemplateIsTheDefaults() throws { #expect(try Config(text: ConfigHome.template) == Config()) }

    @Test func toolsAreAlwaysAllThere() throws {
        let config = try Config(text: #"{ tools: ["film", "crop", "film"] }"#)
        #expect(config.tools == [.film, .crop, .raw, .adjust, .details, .color, .curves, .vignette, .frame])
    }

    @Test func aMistakeSaysWhatTheNamesAre() {
        #expect(throws: TsubomiError.invalidConfig(file: "config.json", reason: "marks: “runes” isn't “kanji” or “icons”")) { try Config(text: #"{ marks: "runes" }"#) }
    }

    @Test func savingKeepsComments() throws {
        let home = ConfigHome(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        var config = try home.load()
        config.marks = .icons
        config.tools.swapAt(0, 1)
        try home.save(config)
        let text = try String(contentsOf: home.file, encoding: .utf8)
        #expect(try home.load() == config)
        #expect(text.contains("// Behind the photo") && text.contains(#"marks: "icons","#) && text.contains(#"["crop", "raw", "#))
    }

    /// A key that's gone is still in the files written while it was there.
    @Test func aKeyItDoesntKnowStaysAsItIs() throws {
        let home = ConfigHome(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        try FileManager.default.createDirectory(at: home.root, withIntermediateDirectories: true)
        try Data(#"{ panels: "docked", marks: "icons" }"#.utf8).write(to: home.file)
        var config = try home.load()
        #expect(config.marks == .icons)
        config.background = .white
        try home.save(config)
        #expect(try home.load() == config && String(contentsOf: home.file, encoding: .utf8).contains(#"panels: "docked""#))
    }
}
