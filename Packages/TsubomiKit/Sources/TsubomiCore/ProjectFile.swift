import AppKit

/// A photo with its layers, to go on with another day.
///
/// A folder that the Finder shows as one file:
///
///     IMG_1234.tsubomi
///         IMG_1234.RW2              the photo, as it was
///         edits.json                its layers
///         QuickLook/Preview.jpg     how it looks: macOS shows it for the space bar
///         Icon\r                    its icon, in a file macOS makes and hides
///
/// With the photo in it, it can be moved or sent anywhere, whatever happens to
/// the first one. That costs next to nothing: on the same drive macOS shares
/// the copy's contents, when it's saved again too.
public actor ProjectFile {
    /// 2 since there are curves and masks have shapes, 3 since a mask has many
    /// and layers can be hidden: an older Tsubomi would leave those out, and
    /// the layer would be everywhere, or there when it shouldn't. 4 with a
    /// decoder, or the photo would be developed another way; without one it's
    /// still 3, which the last Tsubomi opens.
    private static let version = 4
    private static let edits = "edits.json"
    public static let pathExtension = "tsubomi"

    public struct Contents: Sendable {
        public var photo: URL
        public var edits: Edits
        /// From before there were projects: only the edits, beside their photo.
        public var isLoose: Bool

        /// As it is, a photo has no edits.
        public init(photo: URL, edits: Edits = Edits(), isLoose: Bool = false) { (self.photo, self.edits, self.isLoose) = (photo, edits, isLoose) }
    }

    public init() {}

    /// Off the main thread, as everything here: a drive may be asleep.
    public func open(_ url: URL) throws -> Contents {
        let name = url.lastPathComponent
        if try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory != true {
            return try Contents(photo: url.deletingPathExtension(), edits: Self.decode(Data(contentsOf: url), named: name).edits, isLoose: true)
        }
        guard let data = try? Data(contentsOf: url.appending(path: Self.edits)) else { throw TsubomiError.unreadableProject(file: name) }
        let (edits, photo) = try Self.decode(data, named: name)
        // A name and not a way out of the folder.
        guard let photo, !photo.contains("/"), photo != "..", FileManager.default.fileExists(atPath: url.appending(path: photo).path(percentEncoded: false)) else { throw TsubomiError.unreadableProject(file: name) }
        return Contents(photo: url.appending(path: photo), edits: edits)
    }

    /// Makes a new one, in the place of whatever is there.
    public func create(_ url: URL, _ edits: Edits, of photo: URL, preview: Data?, icon: CGImage?) throws {
        try put(at: url) { new in
            try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: photo, to: new.appending(path: photo.lastPathComponent))
            try write(edits, of: photo.lastPathComponent, preview, icon, in: new)
            // One file to the Finder even where there's no Tsubomi.
            var values = URLResourceValues(), new = new
            values.isPackage = true
            try? new.setResourceValues(values)
        }
    }

    /// Only what changes: the photo in it stays, and whatever else is there.
    public func update(_ url: URL, _ edits: Edits, of photo: URL, preview: Data?, icon: CGImage?) throws {
        try put(at: url) { new in
            try FileManager.default.copyItem(at: url, to: new)
            try write(edits, of: photo.lastPathComponent, preview, icon, in: new)
        }
    }

    /// It's made elsewhere and put there whole. A drive pulled out half way
    /// leaves what there was, and the Finder sees a new file: of the same one it
    /// would go on showing the first icon it had.
    private func put(at url: URL, _ make: (URL) throws -> Void) throws {
        let files = FileManager.default
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? files.removeItem(at: folder) }
        let new = folder.appending(path: url.lastPathComponent, directoryHint: .isDirectory)
        try make(new)
        if files.fileExists(atPath: url.path(percentEncoded: false)) {
            _ = try files.replaceItemAt(url, withItemAt: new)
        } else {
            try files.moveItem(at: new, to: url)
        }
    }

    private func write(_ edits: Edits, of photo: String, _ preview: Data?, _ icon: CGImage?, in folder: URL) throws {
        try Self.encode(edits, of: photo).write(to: folder.appending(path: Self.edits), options: .atomic)
        if let icon {
            let image = NSImage(cgImage: icon, size: NSSize(width: icon.width, height: icon.height))
            _ = NSWorkspace.shared.setIcon(image, forFile: folder.path(percentEncoded: false), options: .excludeQuickDrawElementsIconCreationOption)
        }
        guard let preview else { return }
        let pictures = folder.appending(path: "QuickLook", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
        try preview.write(to: pictures.appending(path: "Preview.jpg"), options: .atomic)
        // What it was called at first, when nothing showed it.
        try? FileManager.default.removeItem(at: pictures.appending(path: "Thumbnail.jpg"))
    }

    // MARK: As text

    static func encode(_ edits: Edits, of photo: String) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Text(version: edits.decoder == nil ? 3 : version, photo: photo, decoder: edits.decoder, layers: edits.kept.layers.map(Entry.init)))
    }

    static func decode(_ data: Data, named name: String) throws -> (edits: Edits, photo: String?) {
        do {
            let decoder = JSONDecoder()
            let version = try decoder.decode(Version.self, from: data).version
            guard version <= Self.version else { throw TsubomiError.newerProject(file: name) }
            let text = try decoder.decode(Text.self, from: data)
            return try (Edits(text.layers.map { try $0.layer() }, decoder: text.decoder), text.photo)
        } catch let error as TsubomiError {
            throw error
        } catch {
            throw TsubomiError.unreadableProject(file: name)
        }
    }

    private struct Version: Decodable { var version: Int }
    private struct Text: Codable { var version: Int, photo: String?, decoder: String?, layers: [Entry] }
    private struct Unknown: Error {}

    /// A layer as it's written: names instead of numbers, and only what was
    /// changed.
    private struct Entry: Codable {
        var tool: String
        var isHidden: Bool?
        var choice: String?
        var values: [String: Double]?
        var tints: [String: [Double]]?
        var crop: Frame?
        var center: [Double]?
        var curve: String?
        var channels: [String: String]?
        var shapes: [Shape]?
        /// In version 2, when there was one at most.
        var shape: Shape?
        var mask: [Touch]?

        struct Frame: Codable { var turns: Int, isSideways: Bool, rect: [Double] }
        /// A mask's: the first two are a linear one's, the rest a circle's.
        struct Shape: Codable { var from: [Double]?, to: [Double]?, center: [Double]?, radius: Double?, softness: Double?, isOutside: Bool? }
        struct Touch: Codable { var radius: Double, softness: Double, strength: Double, isErasing: Bool, points: String }

        /// A ten-thousandth of the photo is less than a pixel.
        private static func short(_ value: Double) -> Double { (value * 10000).rounded() / 10000 }
        private static func pair(_ point: CGPoint) -> [Double] { [short(point.x), short(point.y)] }

        private static func point(_ pair: [Double]) throws -> CGPoint {
            guard pair.count == 2 else { throw Unknown() }
            return CGPoint(x: pair[0], y: pair[1])
        }

        /// One after the other, x and y, so that many stay on few lines.
        private static func text(_ points: [CGPoint]) -> String { points.map { "\(short($0.x)),\(short($0.y))" }.joined(separator: " ") }

        private static func points(_ text: String) throws -> [CGPoint] {
            try text.split(separator: " ").map { pair in
                let numbers = pair.split(separator: ",")
                return try point(numbers.map { try Double($0) ?? { throw Unknown() }() })
            }
        }

        private static func curve(_ text: String) throws -> Curve {
            guard let curve = try Curve(points(text)) else { throw Unknown() }
            return curve
        }

        init(_ layer: Layer) {
            tool = layer.tool.rawValue
            if layer.isHidden { isHidden = true }
            if layer.choice > 0 { choice = layer.tool.choices[layer.choice] }
            if !layer.values.isEmpty { values = Dictionary(uniqueKeysWithValues: layer.values.map { ($0.rawValue, $1) }) }
            if !layer.tints.isEmpty { tints = Dictionary(uniqueKeysWithValues: layer.tints.map { ($0.rawValue, Self.pair($1)) }) }
            if layer.crop != Crop() {
                let rect = layer.crop.rect
                // Not shortened: a crop is exact.
                crop = Frame(turns: layer.crop.turns, isSideways: layer.crop.isSideways, rect: [rect.minX, rect.minY, rect.width, rect.height])
            }
            if layer.center != Layer.middle { center = Self.pair(layer.center) }
            curve = layer.curves[.all].map { Self.text($0.points) }
            let own = layer.curves.filter { $0.key != .all }
            if !own.isEmpty { channels = Dictionary(uniqueKeysWithValues: own.map { ($0.rawValue, Self.text($1.points)) }) }
            if !layer.mask.shapes.isEmpty {
                shapes = layer.mask.shapes.map { shape in
                    switch shape {
                    case .linear(let linear): Shape(from: Self.pair(linear.from), to: Self.pair(linear.to))
                    case .circle(let circle): Shape(center: Self.pair(circle.center), radius: Self.short(circle.radius), softness: circle.softness, isOutside: circle.isOutside)
                    }
                }
            }
            if !layer.mask.strokes.isEmpty {
                mask = layer.mask.strokes.map { stroke in
                    Touch(radius: Self.short(stroke.radius), softness: stroke.softness, strength: stroke.strength, isErasing: stroke.isErasing, points: Self.text(stroke.points))
                }
            }
        }

        func layer() throws -> Layer {
            guard let tool = Tool(rawValue: Tool.current(tool)) else { throw Unknown() }
            var layer = Layer(tool)
            layer.isHidden = isHidden ?? false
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
                guard let zone = Zone(rawValue: name) else { throw Unknown() }
                layer[zone] = try Self.point(point)
            }
            if let crop {
                guard crop.rect.count == 4, (0...3).contains(crop.turns) else { throw Unknown() }
                let rect = CGRect(x: crop.rect[0], y: crop.rect[1], width: crop.rect[2], height: crop.rect[3])
                guard rect.width > 0, rect.height > 0, Crop.whole.insetBy(dx: -0.001, dy: -0.001).contains(rect) else { throw Unknown() }
                layer.crop.rect = rect
                layer.crop.turns = crop.turns
                layer.crop.isSideways = crop.isSideways
            }
            if let center { layer.center = try Self.point(center) }
            if let curve { layer[.all] = try Self.curve(curve) }
            for (name, curve) in channels ?? [:] {
                guard let channel = Curve.Channel(rawValue: name), channel != .all else { throw Unknown() }
                layer[channel] = try Self.curve(curve)
            }
            layer.mask.shapes = try (shapes ?? [shape].compactMap(\.self)).map { shape in
                if let from = shape.from, let to = shape.to {
                    return try .linear(Mask.Linear(from: Self.point(from), to: Self.point(to)))
                } else if let center = shape.center, let radius = shape.radius {
                    return try .circle(Mask.Circle(center: Self.point(center), radius: radius, softness: shape.softness ?? 0.5, isOutside: shape.isOutside ?? false))
                } else {
                    throw Unknown()
                }
            }
            layer.mask.strokes = try (mask ?? []).map { touch in
                try Stroke(points: Self.points(touch.points), radius: touch.radius, softness: touch.softness, strength: touch.strength, isErasing: touch.isErasing)
            }
            return layer
        }
    }
}
