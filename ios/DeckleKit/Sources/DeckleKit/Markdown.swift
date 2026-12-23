import Foundation

/// A note's Markdown as blocks for the reading view to lay out. Covers what the
/// web editor writes: headings, lists and checklists, quotes, code, tables,
/// images and rules. Text inside a block keeps its inline Markdown.
public indirect enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case list([Item])
    case quote([MarkdownBlock])
    case code(language: String, text: String)
    case table(header: [String], alignments: [Alignment], rows: [[String]])
    case image(alt: String, source: String)
    case rule

    public enum Alignment: Equatable, Sendable { case leading, center, trailing }

    public struct Item: Equatable, Sendable {
        public enum Marker: Equatable, Sendable {
            case bullet
            case number(Int)
            /// `line` is where the checkbox is in the note, for ticking it.
            case check(done: Bool, line: Int)
        }
        public let marker: Marker
        public let blocks: [MarkdownBlock]
    }

    public static func parse(_ text: String) -> [MarkdownBlock] {
        // Components split on "\n" alone would leave "\r\n" joined, since Swift
        // treats it as one character.
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        return parse(lines.enumerated().map { ($0.offset, String($0.element).replacingOccurrences(of: "\t", with: "    ")) })
    }

    /// The note with one checkbox ticked or cleared. `line` counts from the top of `text`.
    public static func toggling(checkboxAt line: Int, in text: String) -> String {
        var lines = Merge.lines(text)
        guard lines.indices.contains(line), let box = lines[line].range(of: "\\[[ xX]\\]", options: .regularExpression) else { return text }
        lines[line].replaceSubrange(box, with: lines[line][box] == "[ ]" ? "[x]" : "[ ]")
        return lines.joined(separator: "\n")
    }

    // MARK: Parsing

    private typealias Line = (number: Int, text: String)

    private static func indent(_ s: String) -> Int { s.prefix { $0 == " " }.count }
    private static func isBlank(_ s: String) -> Bool { s.allSatisfy(\.isWhitespace) }

    private static func parse(_ lines: [Line]) -> [MarkdownBlock] {
        var out: [MarkdownBlock] = []
        var paragraph: [String] = []
        func flush() {
            guard !paragraph.isEmpty else { return }
            out += paragraphs(paragraph)
            paragraph = []
        }

        var i = 0
        while i < lines.count {
            let raw = lines[i].text
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flush(); i += 1; continue }

            if let fence = fence(line) {
                flush()
                let depth = indent(raw)
                var code: [String] = []
                i += 1
                while i < lines.count {
                    let s = lines[i].text.trimmingCharacters(in: .whitespaces)
                    if s.count >= fence.length, s.allSatisfy({ $0 == fence.mark }) { break }
                    code.append(String(lines[i].text.dropFirst(min(depth, indent(lines[i].text)))))
                    i += 1
                }
                i += 1
                out.append(.code(language: fence.language, text: code.joined(separator: "\n")))
                continue
            }
            if let (level, text) = heading(line) {
                flush()
                out.append(.heading(level: level, text: text))
                i += 1
                continue
            }
            // "text" over "---" is a heading; "---" on its own is a rule.
            if !paragraph.isEmpty, line.allSatisfy({ $0 == "=" }) || (line.count > 1 && line.allSatisfy { $0 == "-" }) {
                out.append(.heading(level: line.first == "=" ? 1 : 2, text: paragraph.joined(separator: " ")))
                paragraph = []
                i += 1
                continue
            }
            if isRule(line) { flush(); out.append(.rule); i += 1; continue }
            if line.hasPrefix(">") {
                flush()
                var inner: [Line] = []
                while i < lines.count {
                    let s = lines[i].text.trimmingCharacters(in: .whitespaces)
                    guard s.hasPrefix(">") else { break }
                    inner.append((lines[i].number, String(s.dropFirst(s.hasPrefix("> ") ? 2 : 1))))
                    i += 1
                }
                out.append(.quote(parse(inner)))
                continue
            }
            if line.contains("|"), i + 1 < lines.count, let alignments = divider(lines[i + 1].text), cells(line).count == alignments.count {
                flush()
                let header = cells(line)
                var rows: [[String]] = []
                i += 2
                while i < lines.count, lines[i].text.contains("|") {
                    var row = Array(cells(lines[i].text).prefix(header.count))
                    row += Array(repeating: "", count: header.count - row.count)
                    rows.append(row)
                    i += 1
                }
                out.append(.table(header: header, alignments: alignments, rows: rows))
                continue
            }
            if let first = marker(raw), paragraph.isEmpty || !first.isNumbered || first.number == 1 {
                flush()
                let (items, next) = list(lines, from: i, kind: first)
                out.append(.list(items))
                i = next
                continue
            }
            paragraph.append(raw.drop { $0 == " " }.description)
            i += 1
        }
        flush()
        return out
    }

    private struct Marker {
        let isNumbered: Bool
        let number: Int
        /// How far in the item's own text starts.
        let width: Int
        let depth: Int
        let rest: String
    }

    private static func marker(_ raw: String) -> Marker? {
        let depth = indent(raw)
        let s = raw.dropFirst(depth)
        guard let first = s.first else { return nil }
        var end = s.index(after: s.startIndex)
        var number = 0
        let numbered = first.isASCII && first.isNumber
        if numbered {
            let digits = s.prefix { $0.isASCII && $0.isNumber }
            guard digits.count < 10, digits.endIndex < s.endIndex, s[digits.endIndex] == "." || s[digits.endIndex] == ")" else { return nil }
            number = Int(digits)!
            end = s.index(after: digits.endIndex)
        } else if !"-*+".contains(first) {
            return nil
        }
        guard end == s.endIndex || s[end] == " " else { return nil }
        if isRule(String(s)) { return nil }
        let markerWidth = s.distance(from: s.startIndex, to: end)
        let after = s[end...]
        let gap = after.prefix { $0 == " " }.count
        let used = after.count == gap || gap > 4 ? 1 : gap
        return Marker(isNumbered: numbered, number: number, width: depth + markerWidth + used, depth: depth,
                      rest: String(after.dropFirst(used)))
    }

    private static func list(_ lines: [Line], from start: Int, kind: Marker) -> ([Item], Int) {
        var items: [Item] = []
        var i = start
        while i < lines.count, let m = marker(lines[i].text), m.isNumbered == kind.isNumbered, m.depth < kind.width {
            let number = lines[i].number
            var rest = m.rest
            var mark: Item.Marker = m.isNumbered ? .number(m.number) : .bullet
            if let box = ["[ ] ", "[x] ", "[X] "].first(where: { (rest + " ").hasPrefix($0) }) {
                mark = .check(done: box != "[ ] ", line: number)
                rest = String(rest.dropFirst(4))
            }
            var inner: [Line] = [(number, rest)]
            i += 1
            var blank = false
            while i < lines.count {
                let s = lines[i].text
                if isBlank(s) { inner.append((lines[i].number, "")); blank = true; i += 1; continue }
                if indent(s) >= min(m.width, m.depth + 2) {
                    inner.append((lines[i].number, String(s.dropFirst(min(m.width, indent(s))))))
                } else if !blank, marker(s) == nil, heading(s.trimmingCharacters(in: .whitespaces)) == nil,
                          fence(s) == nil, !s.hasPrefix(">"), !isRule(s) {
                    // A paragraph carried on without indenting it.
                    inner.append((lines[i].number, s))
                } else {
                    break
                }
                blank = false
                i += 1
            }
            items.append(Item(marker: mark, blocks: parse(inner)))
        }
        return (items, i)
    }

    /// A paragraph, with any image on a line of its own shown as an image.
    private static func paragraphs(_ lines: [String]) -> [MarkdownBlock] {
        var out: [MarkdownBlock] = []
        var text = ""
        for (i, line) in lines.enumerated() {
            if let image = image(line.trimmingCharacters(in: .whitespaces)) {
                if !text.isEmpty { out.append(.paragraph(text)); text = "" }
                out.append(image)
                continue
            }
            // Two spaces or a backslash at the end of a line break it; otherwise it runs on.
            let hard = line.hasSuffix("  ") || line.hasSuffix("\\")
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            if line.hasSuffix("\\") { trimmed.removeLast() }
            text += trimmed + (i == lines.count - 1 ? "" : hard ? "\n" : " ")
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { out.append(.paragraph(text)) }
        return out
    }

    private static let imagePattern = try! NSRegularExpression(pattern: #"^!\[([^\]]*)\]\(<?([^)>\s]+(?: [^)">]+)*)>?(?:\s+"[^"]*")?\)$"#)

    private static func image(_ line: String) -> MarkdownBlock? {
        guard line.hasPrefix("!["), let m = imagePattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let alt = Range(m.range(at: 1), in: line), let source = Range(m.range(at: 2), in: line) else { return nil }
        return .image(alt: String(line[alt]), source: String(line[source]))
    }

    private static func heading(_ line: String) -> (Int, String)? {
        let level = line.prefix { $0 == "#" }.count
        let rest = line.dropFirst(level)
        guard (1...6).contains(level), rest.isEmpty || rest.first == " " else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        if let closing = text.range(of: "(^| )#+$", options: .regularExpression) { text.removeSubrange(closing) }
        return (level, text)
    }

    private static func fence(_ line: String) -> (mark: Character, length: Int, language: String)? {
        let s = line.trimmingCharacters(in: .whitespaces)
        guard let mark = s.first, mark == "`" || mark == "~" else { return nil }
        let length = s.prefix { $0 == mark }.count
        let info = s.dropFirst(length)
        guard length >= 3, !info.contains(mark) else { return nil }
        return (mark, length, info.trimmingCharacters(in: .whitespaces))
    }

    private static func isRule(_ line: String) -> Bool {
        let s = line.filter { $0 != " " }
        guard let first = s.first, "-*_".contains(first) else { return false }
        return s.count >= 3 && s.allSatisfy { $0 == first }
    }

    private static func divider(_ line: String) -> [Alignment]? {
        guard line.contains("-"), line.contains("|") else { return nil }
        let parts = cells(line)
        var out: [Alignment] = []
        for part in parts {
            guard part.contains("-"), part.allSatisfy({ $0 == "-" || $0 == ":" }) else { return nil }
            out.append(part.hasSuffix(":") ? (part.hasPrefix(":") ? .center : .trailing) : .leading)
        }
        return out.isEmpty ? nil : out
    }

    private static func cells(_ line: String) -> [String] {
        var out: [String] = []
        var cell = ""
        var escaped = false
        for c in line.trimmingCharacters(in: .whitespaces) {
            if escaped { cell += c == "|" ? "|" : "\\\(c)"; escaped = false }
            else if c == "\\" { escaped = true }
            else if c == "|" { out.append(cell); cell = "" }
            else { cell.append(c) }
        }
        if escaped { cell += "\\" }
        out.append(cell)
        if line.trimmingCharacters(in: .whitespaces).hasPrefix("|") { out.removeFirst() }
        if let last = out.last, isBlank(last) { out.removeLast() }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
