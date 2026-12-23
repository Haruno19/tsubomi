import CoreGraphics
import Foundation

/// The small text file beside a photo that remembers its edits. The photo's
/// own file is never written to.
///
/// Readable and named, so it can be looked at, kept in a backup or compared.
/// Saving is off the main thread: a drive may be asleep.
public actor EditsFile {
    private static let version = 1
    public static let pathExtension = "tsubomi"

    public init() {}

    /// `IMG_1234.jpg.tsubomi`, with the photo's extension: a JPEG and a RAW of
    /// the same name each have theirs.
    public static func url(for photo: URL) -> URL { photo.appendingPathExtension(pathExtension) }

    /// No edits when there's no file.
    public func load(for photo: URL) throws -> Edits {
        let url = Self.url(for: photo)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return Edits() }
        return try Self.decode(Data(contentsOf: url), named: url.lastPathComponent)
    }

    /// With no edits left, the file goes too.
    public func save(_ edits: Edits, for photo: URL) throws {
        let url = Self.url(for: photo), edits = edits.kept
        if edits.layers.isEmpty {
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
            try FileManager.default.removeItem(at: url)
        } else {
            try Self.encode(edits).write(to: url, options: .atomic)
        }
    }

    // MARK: As text

    static func encode(_ edits: Edits) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Contents(version: version, layers: edits.layers.map(Entry.init)))
    }

    static func decode(_ data: Data, named name: String) throws -> Edits {
        do {
            let decoder = JSONDecoder()
            let version = try decoder.decode(Version.self, from: data).version
            guard version <= Self.version else { throw TsubomiError.newerEdits(file: name) }
            return try Edits(decoder.decode(Contents.self, from: data).layers.map { try $0.layer() })
        } catch let error as TsubomiError {
            throw error
        } catch {
            throw TsubomiError.unreadableEdits(file: name)
        }
    }

    private struct Version: Decodable { var version: Int }
    private struct Contents: Codable { var version: Int, layers: [Entry] }
    private struct Unknown: Error {}

    /// A layer as it's written: names instead of numbers, and only what was
    /// changed.
    private struct Entry: Codable {
        var tool: String
        var choice: String?
        var values: [String: Double]?
        var tints: [String: [Double]]?
        var crop: Frame?
        var mask: [Touch]?

        struct Frame: Codable { var turns: Int, isSideways: Bool, rect: [Double] }
        /// Its points one after the other, x and y, so they stay on few lines.
        struct Touch: Codable { var radius: Double, softness: Double, strength: Double, isErasing: Bool, points: String }

        /// A ten-thousandth of the photo is less than a pixel.
        private static func short(_ value: Double) -> Double { (value * 10000).rounded() / 10000 }

        init(_ layer: Layer) {
            tool = layer.tool.rawValue
            if layer.choice > 0 { choice = layer.tool.choices[layer.choice] }
            if !layer.values.isEmpty { values = Dictionary(uniqueKeysWithValues: layer.values.map { ($0.rawValue, $1) }) }
            if !layer.tints.isEmpty { tints = Dictionary(uniqueKeysWithValues: layer.tints.map { ($0.rawValue, [Self.short($1.x), Self.short($1.y)]) }) }
            if layer.crop != Crop() {
                let rect = layer.crop.rect
                // Not shortened: a crop is exact.
                crop = Frame(turns: layer.crop.turns, isSideways: layer.crop.isSideways, rect: [rect.minX, rect.minY, rect.width, rect.height])
            }
            if !layer.mask.isEmpty {
                mask = layer.mask.map { stroke in
                    Touch(radius: Self.short(stroke.radius), softness: stroke.softness, strength: stroke.strength, isErasing: stroke.isErasing,
                          points: stroke.points.map { "\(Self.short($0.x)),\(Self.short($0.y))" }.joined(separator: " "))
                }
            }
        }

        func layer() throws -> Layer {
            guard let tool = Tool(rawValue: Tool.current(tool)) else { throw Unknown() }
            var layer = Layer(tool)
            if let choice {
                guard let index = tool.choices.firstIndex(of: choice) else { throw Unknown() }
                layer.choice = index
            }
            for (name, value) in values ?? [:] {
                guard let dial = Dial(rawValue: name) else { throw Unknown() }
                // The rest of a RAW file may be another: whatever is written was set.
                layer.values[dial] = dial.settled(value)
            }
            for (name, point) in tints ?? [:] {
                guard let zone = Zone(rawValue: name), point.count == 2 else { throw Unknown() }
                layer[zone] = CGPoint(x: point[0], y: point[1])
            }
            if let crop {
                guard crop.rect.count == 4, (0...3).contains(crop.turns) else { throw Unknown() }
                let rect = CGRect(x: crop.rect[0], y: crop.rect[1], width: crop.rect[2], height: crop.rect[3])
                guard rect.width > 0, rect.height > 0, Crop.whole.insetBy(dx: -0.001, dy: -0.001).contains(rect) else { throw Unknown() }
                layer.crop.rect = rect
                layer.crop.turns = crop.turns
                layer.crop.isSideways = crop.isSideways
            }
            layer.mask = try (mask ?? []).map { touch in
                let points = try touch.points.split(separator: " ").map { pair in
                    let numbers = pair.split(separator: ",").compactMap { Double($0) }
                    guard numbers.count == 2 else { throw Unknown() }
                    return CGPoint(x: numbers[0], y: numbers[1])
                }
                return Stroke(points: points, radius: touch.radius, softness: touch.softness, strength: touch.strength, isErasing: touch.isErasing)
            }
            return layer
        }
    }
}
