import Foundation

/// A JSON5 file as text, to change a value in without touching the rest:
/// comments, order and spacing are the user's and stay as they are.
///
/// It only finds its way around. Whether the text is valid is the decoder's
/// business, before and after: text it can't follow is left unchanged.
struct JSON5Text {
    private(set) var text: String

    init(_ text: String) { self.text = text }

    /// Writes `literal` as the value at `path`, adding the key (and the
    /// objects it's in) if it's missing. `nil` removes the key.
    mutating func set(_ path: [String], to literal: String?) {
        var bytes = Array(text.utf8)
        guard let open = Self.skipBlank(bytes, 0), bytes[open] == .openBrace else { return }
        Self.set(path[...], to: literal, inObjectAt: open, of: &bytes)
        text = String(decoding: bytes, as: UTF8.self)
    }

    // MARK: Changing

    private static func set(_ path: ArraySlice<String>, to literal: String?, inObjectAt open: Int, of bytes: inout [UInt8]) {
        guard let name = path.first, let (members, close) = members(of: bytes, open: open) else { return }
        let inner = path.dropFirst()
        // As a decoder reads it, the last of two keys with one name counts.
        guard let member = members.last(where: { $0.name == name }) else {
            guard let literal else { return }
            // Missing objects are written on the way: `colors: { dark: { … } }`.
            let value = inner.reversed().reduce(literal) { "{ \($1): \($0) }" }
            return insert("\(name): \(value)", after: members.last, open: open, close: close, into: &bytes)
        }
        if !inner.isEmpty {
            if bytes[member.value.lowerBound] == .openBrace {
                set(inner, to: literal, inObjectAt: member.value.lowerBound, of: &bytes)
            }
        } else if let literal {
            bytes.replaceSubrange(member.value, with: literal.utf8)
        } else {
            remove(member, from: &bytes)
        }
    }

    private static func insert(_ entry: String, after last: Member?, open: Int, close: Int, into bytes: inout [UInt8]) {
        let line = lineStart(bytes, close)
        if line > open, bytes[line..<close].allSatisfy(\.isBlank) {
            // `}` has its own line: so does the new key, as far in as the others.
            let sibling = last.map { member in
                let start = lineStart(bytes, member.start)
                return Array(bytes[start..<member.start].prefix(while: { $0 == .space || $0 == .tab }))
            }
            let indent = sibling ?? Array(bytes[line..<close]) + [.space, .space]
            bytes.insert(contentsOf: indent + Array(entry.utf8) + [.comma, .newline], at: line)
        } else {
            let gap: [UInt8] = bytes[close - 1].isBlank ? [] : [.space]
            bytes.insert(contentsOf: gap + Array(entry.utf8) + [.space], at: close)
        }
        // The one before needs its comma, right after its value: a comment may follow.
        if let last, last.comma == nil { bytes.insert(.comma, at: last.value.upperBound) }
    }

    private static func remove(_ member: Member, from bytes: inout [UInt8]) {
        var end = (member.comma ?? member.value.upperBound - 1) + 1
        var start = member.start
        let line = lineStart(bytes, start)
        while end < bytes.count, bytes[end] == .space || bytes[end] == .tab { end += 1 }
        // Alone on its line, it takes the line with it.
        if bytes[line..<start].allSatisfy(\.isBlank), end < bytes.count, bytes[end] == .newline {
            start = line
            end += 1
        }
        bytes.removeSubrange(start..<end)
    }

    // MARK: Finding

    private struct Member {
        var name: String
        var start: Int
        var value: Range<Int>
        var comma: Int?
    }

    private static func members(of bytes: [UInt8], open: Int) -> (members: [Member], close: Int)? {
        var members: [Member] = []
        var index = open + 1
        while let start = skipBlank(bytes, index) {
            if bytes[start] == .closeBrace { return (members, start) }
            guard let nameEnd = valueEnd(bytes, start), let colon = skipBlank(bytes, nameEnd), bytes[colon] == .colon,
                  let value = skipBlank(bytes, colon + 1), let end = valueEnd(bytes, value), let next = skipBlank(bytes, end)
            else { return nil }
            var name = String(decoding: bytes[start..<nameEnd], as: UTF8.self)
            if bytes[start].isQuote { name = String(name.dropFirst().dropLast()) }
            let hasComma = bytes[next] == .comma
            members.append(Member(name: name, start: start, value: value..<end, comma: hasComma ? next : nil))
            index = hasComma ? next + 1 : next
        }
        return nil
    }

    /// The next byte that isn't space or comment.
    private static func skipBlank(_ bytes: [UInt8], _ from: Int) -> Int? {
        var index = from
        while index < bytes.count {
            if bytes[index].isBlank {
                index += 1
            } else if let end = commentEnd(bytes, index) {
                index = end
            } else {
                return index
            }
        }
        return nil
    }

    private static func commentEnd(_ bytes: [UInt8], _ start: Int) -> Int? {
        guard bytes[start] == .slash, start + 1 < bytes.count else { return nil }
        if bytes[start + 1] == .slash { return bytes[start...].firstIndex(of: .newline) ?? bytes.count }
        guard bytes[start + 1] == .star else { return nil }
        var index = start + 2
        while index + 1 < bytes.count, !(bytes[index] == .star && bytes[index + 1] == .slash) { index += 1 }
        return min(index + 2, bytes.count)
    }

    /// Where the name or value starting at `start` ends.
    private static func valueEnd(_ bytes: [UInt8], _ start: Int) -> Int? {
        var index = start
        if bytes[start].isQuote {
            index += 1
            while index < bytes.count, bytes[index] != bytes[start] { index += bytes[index] == .backslash ? 2 : 1 }
            return index < bytes.count ? index + 1 : nil
        }
        if bytes[start] == .openBrace || bytes[start] == .openBracket {
            var depth = 0
            while index < bytes.count {
                switch bytes[index] {
                case .openBrace, .openBracket: depth += 1
                case .closeBrace, .closeBracket: depth -= 1
                case let byte where byte.isQuote:
                    guard let end = valueEnd(bytes, index) else { return nil }
                    index = end
                    continue
                default:
                    if let end = commentEnd(bytes, index) {
                        index = end
                        continue
                    }
                }
                index += 1
                if depth == 0 { return index }
            }
            return nil
        }
        while index < bytes.count, !bytes[index].isBlank, !bytes[index].isPunctuation, commentEnd(bytes, index) == nil { index += 1 }
        return index > start ? index : nil
    }

    private static func lineStart(_ bytes: [UInt8], _ index: Int) -> Int {
        (bytes[..<index].lastIndex(of: .newline) ?? -1) + 1
    }
}

private extension UInt8 {
    static let space = UInt8(ascii: " "), tab = UInt8(ascii: "\t"), newline = UInt8(ascii: "\n")
    static let openBrace = UInt8(ascii: "{"), closeBrace = UInt8(ascii: "}")
    static let openBracket = UInt8(ascii: "["), closeBracket = UInt8(ascii: "]")
    static let colon = UInt8(ascii: ":"), comma = UInt8(ascii: ","), slash = UInt8(ascii: "/")
    static let star = UInt8(ascii: "*"), backslash = UInt8(ascii: "\\")

    var isBlank: Bool { [.space, .tab, .newline, UInt8(ascii: "\r")].contains(self) }
    var isQuote: Bool { self == UInt8(ascii: "\"") || self == UInt8(ascii: "'") }
    var isPunctuation: Bool { [.openBrace, .closeBrace, .openBracket, .closeBracket, .colon, .comma].contains(self) }
}
