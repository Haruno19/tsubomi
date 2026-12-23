import Foundation

/// Errors meant for people.
public enum TsubomiError: LocalizedError, Equatable {
    case notAPhoto(file: String)
    case unreadableEdits(file: String)
    case newerEdits(file: String)
    /// Exporting over the photo that's open.
    case overOriginal(file: String)
    case notExported(file: String)
    case invalidConfig(file: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .notAPhoto(let file):
            "\(file) can't be opened: it isn't a photo macOS can read."
        case .unreadableEdits(let file):
            "\(file) can't be read, so it's left as it is. What you change now won't be saved."
        case .newerEdits(let file):
            "\(file) was saved by a newer Tsubomi, so it's left as it is. What you change now won't be saved."
        case .overOriginal(let file):
            "\(file) is the photo you're editing, and Tsubomi never writes over it. Choose another name."
        case .notExported(let file):
            "\(file) couldn't be exported."
        case .invalidConfig(let file, let reason):
            "\(file): \(reason)"
        }
    }
}
