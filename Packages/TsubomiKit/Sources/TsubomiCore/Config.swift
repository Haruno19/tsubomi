import CoreServices
import Foundation

/// `config.json`. Every key is optional.
public struct Config: Equatable, Sendable {
    public var panels = Panels.docked
    public var marks = Marks.kanji
    public var background = Background.black
    /// In the order they stand in the toolbar, which is the order of ⌘1 to
    /// ⌘9. Always all of them: one the file leaves out comes after the rest.
    public var tools = Tool.allCases

    /// At the window's edges with the photo between them, or over the photo.
    public enum Panels: String, CaseIterable, Sendable { case docked, floating }
    /// What stands for a tool beside its name.
    public enum Marks: String, CaseIterable, Sendable { case kanji, icons }
    public enum Background: String, CaseIterable, Sendable { case black, white }

    public init() {}

    /// From the text of a `config.json`.
    public init(text: String) throws { self = try ConfigHome.decode(Data(text.utf8)) }
}

extension Config: Decodable {
    private enum Key: String, CodingKey { case panels, marks, background, tools }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        func read<Choice: CaseIterable & RawRepresentable<String>>(_ key: Key, into value: inout Choice) throws {
            guard let name = try container.decodeIfPresent(String.self, forKey: key) else { return }
            value = try choice(name) { DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: $0) }
        }
        try read(.panels, into: &panels)
        try read(.marks, into: &marks)
        try read(.background, into: &background)
        if let names = try container.decodeIfPresent([String].self, forKey: .tools) {
            let named: [Tool] = try names.map { name in
                try choice(Tool.current(name)) { DecodingError.dataCorruptedError(forKey: .tools, in: container, debugDescription: $0) }
            }
            tools = (named + Tool.allCases).reduce(into: []) { tools, tool in
                if !tools.contains(tool) { tools.append(tool) }
            }
        }
    }

    /// Each key as the file writes it.
    fileprivate var literals: [(path: [String], literal: String?)] {
        [([Key.panels.rawValue], "\"\(panels.rawValue)\""),
         ([Key.marks.rawValue], "\"\(marks.rawValue)\""),
         ([Key.background.rawValue], "\"\(background.rawValue)\""),
         ([Key.tools.rawValue], "[" + tools.map { "\"\($0.rawValue)\"" }.joined(separator: ", ") + "]")]
    }
}

/// A choice by its name, or a mistake that says what the names are.
private func choice<Choice: CaseIterable & RawRepresentable<String>>(_ name: String, mistake: (String) -> any Error) throws -> Choice {
    if let choice = Choice(rawValue: name.lowercased()) { return choice }
    let names = Choice.allCases.map { "“\($0.rawValue)”" }
    throw mistake("“\(name)” isn't \(names.dropLast().joined(separator: ", ")) or \(names.last!)")
}

/// The folder holding `config.json`: `TSUBOMI_HOME`, then
/// `$XDG_CONFIG_HOME/tsubomi`, then `~/.config/tsubomi`.
public struct ConfigHome: Sendable {
    public let root: URL
    public var file: URL { root.appending(path: "config.json") }

    public init(root: URL) {
        self.root = root
    }

    public static func resolve(environment: [String: String] = ProcessInfo.processInfo.environment) -> ConfigHome {
        func folder(_ variable: String) -> URL? {
            guard let path = environment[variable], !path.isEmpty else { return nil }
            return URL(filePath: (path as NSString).expandingTildeInPath, directoryHint: .isDirectory)
        }
        if let home = folder("TSUBOMI_HOME") { return ConfigHome(root: home) }
        let shared = folder("XDG_CONFIG_HOME")
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config", directoryHint: .isDirectory)
        return ConfigHome(root: shared.appending(path: "tsubomi", directoryHint: .isDirectory))
    }

    /// Reads the config, writing a commented template the first time.
    public func load() throws -> Config {
        if !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try Data(Self.template.utf8).write(to: file, options: .atomic)
        }
        return try Self.decode(Data(contentsOf: file))
    }

    /// Writes what changed between the file and `config` into the file, and
    /// nothing else: comments and layout stay. Throws, leaving the file
    /// alone, if it has a mistake to be fixed by hand first.
    public func save(_ config: Config) throws {
        let current = try load()
        var edited = try JSON5Text(String(contentsOf: file, encoding: .utf8))
        for (old, new) in zip(current.literals, config.literals) where old.literal != new.literal {
            edited.set(new.path, to: new.literal)
        }
        let data = Data(edited.text.utf8)
        guard try Self.decode(data) == config else {
            throw TsubomiError.invalidConfig(file: "config.json", reason: "couldn't be changed; edit it by hand")
        }
        // Through a link, so a file kept with other dotfiles stays there.
        try data.write(to: file.resolvingSymlinksInPath(), options: .atomic)
    }

    static func decode(_ data: Data) throws -> Config {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        do {
            return try decoder.decode(Config.self, from: data)
        } catch let error as DecodingError {
            throw TsubomiError.invalidConfig(file: "config.json", reason: describe(error))
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        let context: DecodingError.Context? = switch error {
        case .dataCorrupted(let context), .keyNotFound(_, let context),
             .typeMismatch(_, let context), .valueNotFound(_, let context): context
        @unknown default: nil
        }
        guard let context else { return error.localizedDescription }
        let keys = context.codingPath.map(\.stringValue).joined(separator: ".")
        return keys.isEmpty ? context.debugDescription : "\(keys): \(context.debugDescription)"
    }

    /// Signals when the file is saved, however an editor does it: written in
    /// place, or as a new file renamed over the old one. File system events
    /// see both, where watching the file or the folder alone misses one. If
    /// `config.json` is a link into a dotfiles folder, that one counts too.
    public func changes(settling: TimeInterval = 0.25) -> AsyncStream<Void> {
        AsyncStream { continuation in
            let folders = [root, file.resolvingSymlinksInPath().deletingLastPathComponent()].map { $0.path(percentEncoded: false) }
            var context = FSEventStreamContext()
            context.info = Unmanaged.passRetained(Listener(continuation)).toOpaque()
            context.release = { Unmanaged<Listener>.fromOpaque($0!).release() }
            // A save is a burst of events; `settling` makes it one signal.
            guard let stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in
                Unmanaged<Listener>.fromOpaque(info!).takeUnretainedValue().signal.yield()
            }, &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), settling, 0)
            else { return continuation.finish() }
            FSEventStreamSetDispatchQueue(stream, DispatchQueue(label: "tsubomi.config"))
            FSEventStreamStart(stream)
            nonisolated(unsafe) let running = stream
            continuation.onTermination = { _ in
                FSEventStreamStop(running)
                FSEventStreamInvalidate(running)
                FSEventStreamRelease(running)
            }
        }
    }

    /// What the C callback can hold on to.
    private final class Listener {
        let signal: AsyncStream<Void>.Continuation
        init(_ signal: AsyncStream<Void>.Continuation) { self.signal = signal }
    }

    static let template = """
        // Tsubomi's configuration. JSON5: comments, unquoted keys and trailing commas
        // are fine. It's read again when you save it, and what you choose in the app
        // changes it without touching your comments.
        {
          // The panels: "docked" at the window's edges, or "floating" over the photo.
          panels: "docked",

          // What stands for each tool: "kanji" or "icons".
          marks: "kanji",

          // Behind the photo: "black" or "white".
          background: "black",

          // The toolbar, in order: the first one there is ⌘1.
          tools: ["raw", "crop", "adjust", "details", "color", "curves", "film", "vignette", "frame"],
        }

        """
}
