import Foundation

/// The YAML block at the top of a note, read and edited line by line so that
/// anything this doesn't understand survives. Mirrors `src/lib/frontmatter.ts`
/// and `server/frontmatter.mjs`.
public enum FrontMatter {
    public enum Value: Equatable, Sendable {
        case text(String)
        case list([String])
        case number(Int)

        /// What a person typed for a property: a whole number stays one.
        public init(typed: String) {
            self = Int(typed).map(Value.number) ?? .text(typed)
        }

        public var text: String {
            switch self {
            case .text(let s): return s
            case .list(let l): return l.joined(separator: ", ")
            case .number(let n): return String(n)
            }
        }

        public var list: [String] {
            let items: [String]
            switch self {
            case .text(let s): items = s.split(separator: ",").map(String.init)
            case .list(let l): items = l
            case .number(let n): items = [String(n)]
            }
            return items.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
    }

    /// The block, fences included ("" when there is none), and the note under it.
    public static func split(_ text: String) -> (block: String, body: String) {
        guard let (_, end) = fence(text) else { return ("", text) }
        return (String(text[..<end]), String(text[end...]))
    }

    /// Top-level keys in the order they are written.
    public static func parse(_ text: String) -> [(key: String, value: Value)] {
        guard let (lines, _) = fence(text) else { return [] }
        var out: [(key: String, value: Value)] = []
        var i = 0
        while i < lines.count {
            defer { i += 1 }
            guard let key = key(of: lines[i]) else { continue }
            let rest = lines[i][lines[i].index(after: lines[i].firstIndex(of: ":")!)...].trimmingCharacters(in: .whitespaces)
            if rest.isEmpty {
                var items: [String] = []
                while i + 1 < lines.count, let item = listItem(lines[i + 1]) {
                    items.append(item)
                    i += 1
                }
                out.append((key, items.isEmpty ? .text("") : .list(items.filter { !$0.isEmpty })))
            } else if rest.hasPrefix("[") {
                let inner = rest.dropFirst().dropLast(rest.hasSuffix("]") ? 1 : 0)
                out.append((key, .list(inner.split(separator: ",")
                    .map { unquote($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty })))
            } else {
                out.append((key, .text(unquote(rest))))
            }
        }
        return out
    }

    public static func fields(_ text: String) -> [String: Value] {
        Dictionary(parse(text).map { ($0.key, $0.value) }, uniquingKeysWith: { _, last in last })
    }

    /// Sets top-level keys, or removes them with `nil`, creating the block if
    /// there isn't one. Every other line stays as written, where it is.
    public static func setting(_ patch: [(String, Value?)], in text: String) -> String {
        let found = fence(text)
        let lines = found?.lines ?? []
        let body = found.map { String(text[$0.end...]) } ?? text
        var pending = patch
        var out: [String] = []
        var i = 0
        while i < lines.count {
            defer { i += 1 }
            guard let key = key(of: lines[i]), let at = pending.firstIndex(where: { $0.0 == key }) else {
                out.append(lines[i])
                continue
            }
            // The key's own continuation lines go with it.
            while i + 1 < lines.count, let c = lines[i + 1].first, c.isWhitespace,
                  !lines[i + 1].allSatisfy(\.isWhitespace) { i += 1 }
            if let value = pending.remove(at: at).1 { out.append("\(key): \(serialise(value))") }
        }
        for case (let key, let value?) in pending { out.append("\(key): \(serialise(value))") }

        let block = "---\n\(out.joined(separator: "\n"))\n---\n"
        if found != nil { return block + body }
        return "\(block)\n\(body.replacingOccurrences(of: "^\\s*\\n", with: "", options: .regularExpression))"
    }

    // MARK: Reading

    /// The lines between the fences and where the note itself starts. A note
    /// that merely opens with a horizontal rule has no front matter: the first
    /// line inside has to be a `key:`.
    private static func fence(_ text: String) -> (lines: [String], end: String.Index)? {
        guard text.hasPrefix("---") else { return nil }
        var lines: [String] = []
        var start = text.startIndex
        var first = true
        while start < text.endIndex {
            // "\r\n" is a single Character in Swift, so look for either.
            let stop = text[start...].firstIndex { $0 == "\n" || $0 == "\r\n" }
            let line = String(text[start..<(stop ?? text.endIndex)])
            let next = stop.map { text.index(after: $0) } ?? text.endIndex
            let isFence = line.hasPrefix("---") && line.dropFirst(3).allSatisfy { $0 == " " || $0 == "\t" }
            if first {
                guard isFence else { return nil }
                first = false
            } else if isFence {
                let opening = lines.first { !$0.allSatisfy(\.isWhitespace) && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
                guard let opening, opening.range(of: "^[A-Za-z0-9_][\\w .-]*:(\\s|$)", options: .regularExpression) != nil
                else { return nil }
                return (lines, next)
            } else {
                lines.append(line)
            }
            start = next
        }
        return nil
    }

    private static func key(of line: String) -> String? {
        guard let first = line.first, !first.isWhitespace, first != "#",
              let colon = line.firstIndex(of: ":"), colon > line.startIndex else { return nil }
        return line[..<colon].trimmingCharacters(in: .whitespaces)
    }

    private static func listItem(_ line: String) -> String? {
        guard let first = line.first, first.isWhitespace else { return nil }
        let s = line.trimmingCharacters(in: .whitespaces)
        guard s == "-" || s.hasPrefix("- ") else { return nil }
        return unquote(s.dropFirst().trimmingCharacters(in: .whitespaces))
    }

    private static func unquote(_ s: String) -> String {
        if s.hasPrefix("\"") {
            if let decoded = try? JSONDecoder().decode([String].self, from: Data("[\(s)]".utf8)).first { return decoded }
            return s.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        if s.count > 1, s.hasPrefix("'"), s.hasSuffix("'") {
            return String(s.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        return s
    }

    // MARK: Writing

    private static func serialise(_ value: Value) -> String {
        switch value {
        case .text(let s): return scalar(s)
        case .number(let n): return String(n)
        case .list(let l): return "[\(l.map(scalar).joined(separator: ", "))]"
        }
    }

    private static func scalar(_ s: String) -> String {
        let quote = s.isEmpty
            || s != s.trimmingCharacters(in: .whitespacesAndNewlines)
            || "[]{}\"'#&*!|>%@`,-".contains(s.first!)
            || s.contains(": ") || s.contains(" #") || s.contains(",") || s.contains("\n")
            || s.range(of: "^(true|false|null|~|-?\\d+(\\.\\d+)?)$", options: [.regularExpression, .caseInsensitive]) != nil
        return quote ? quoted(s) : s
    }

    static func quoted(_ s: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return String(decoding: (try? encoder.encode(s)) ?? Data("\"\"".utf8), as: UTF8.self)
    }
}
