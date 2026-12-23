import Observation
import UIKit
import DeckleKit

/// The note being edited: what is typed, when it is saved, and what happens
/// when the same note changes somewhere else meanwhile.
@MainActor @Observable
final class EditorModel {
    let id: UUID
    private let library: Library
    /// The front matter, kept out of the way while writing.
    private var block: String
    /// The whole note as last saved or merged, which outside changes are measured from.
    private var saved: String
    private var pending: Task<Void, Never>?
    @ObservationIgnored weak var textView: UITextView?
    let start: String

    /// What is typed after an open "[[", or nil when there isn't one.
    private(set) var linkQuery: String?
    private(set) var suggestions: [Entry] = []
    var error: String?

    init(id: UUID, library: Library) {
        self.id = id
        self.library = library
        let text = library.text(id) ?? ""
        let parts = FrontMatter.split(text)
        saved = text
        block = parts.block
        start = parts.body
    }

    private var typed: String { block + (textView?.text ?? start) }

    // MARK: Saving

    func changed() {
        updateSuggestions()
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(0.6))
            if !Task.isCancelled { flush() }
        }
    }

    func flush() {
        pending?.cancel()
        guard textView != nil, typed != saved, library.entry(id) != nil else { return }
        let text = typed
        saved = text
        do { try library.save(id, text: text) } catch { self.error = error.localizedDescription }
    }

    /// Done writing. A note still called "Untitled" takes the name of its first line.
    func finish() {
        flush()
        guard let entry = library.entry(id), entry.title.range(of: "^Untitled( \\d+)?$", options: .regularExpression) != nil else { return }
        let body = FrontMatter.split(saved).body
        guard let line = body.split(whereSeparator: \.isNewline).first(where: { !$0.allSatisfy(\.isWhitespace) }) else { return }
        let words = line.replacingOccurrences(of: "^\\s*(#{1,6}|[-*+]|\\d+\\.|>)\\s+(\\[[ xX]\\]\\s+)?", with: "", options: .regularExpression)
        let name = String(Inline.plain(words).prefix(80)).trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { try? library.rename(id, to: name) }
    }

    /// The note changed underneath: on another device, by an agent, or in the properties sheet.
    func refresh() {
        guard let theirs = library.text(id), theirs != saved, let textView else { return }
        let mine = typed
        var merged = theirs
        if mine != saved {
            if let both = Merge.text(base: saved, mine: mine, theirs: theirs) { merged = both } else {
                // The same lines changed twice in the same second. Keep both.
                let entry = library.entry(id)
                _ = try? library.createNote(in: entry?.folder ?? "", title: "\(entry?.title ?? "Note") (other version)", text: theirs)
                merged = mine
            }
        }
        saved = theirs
        let (newBlock, body) = FrontMatter.split(merged)
        block = newBlock
        guard body != textView.text else { if merged != theirs { flush() }; return }
        // Stay beside the same words, not at the same distance from the top.
        let cursor = textView.selectedRange
        let before = (textView.text as NSString).substring(to: cursor.location)
        let isAfterChange = !body.hasPrefix(before)
        let shift = isAfterChange ? (body as NSString).length - (textView.text as NSString).length : 0
        textView.text = body
        textView.delegate?.textViewDidChange?(textView)
        let at = min(max(0, cursor.location + shift), (body as NSString).length)
        textView.selectedRange = NSRange(location: at, length: 0)
        if merged != theirs { flush() }
    }

    // MARK: Links

    private var openLink: NSRange? {
        guard let textView, textView.selectedRange.length == 0 else { return nil }
        let text = textView.text as NSString, cursor = textView.selectedRange.location
        let line = text.lineRange(for: NSRange(location: cursor, length: 0))
        let before = NSRange(location: line.location, length: cursor - line.location)
        let found = text.range(of: "\\[\\[[^\\[\\]\\n]*$", options: .regularExpression, range: before)
        return found.location == NSNotFound ? nil : found
    }

    func updateSuggestions() {
        guard let range = openLink, let text = textView?.text as NSString? else {
            if linkQuery != nil { linkQuery = nil; suggestions = [] }
            return
        }
        let query = String(text.substring(with: range).dropFirst(2))
        linkQuery = query
        let wanted = query.trimmingCharacters(in: .whitespaces)
        suggestions = Array(library.files
            .filter { $0.id != id && (wanted.isEmpty || $0.title.localizedCaseInsensitiveContains(wanted)) }
            .sorted {
                let a = $0.title.lowercased().hasPrefix(wanted.lowercased()), b = $1.title.lowercased().hasPrefix(wanted.lowercased())
                return a != b ? a : $0.updatedAt > $1.updatedAt
            }
            .prefix(12))
    }

    func link(to entry: Entry) {
        guard let range = openLink else { return }
        replace(range, with: "[[\(library.resolver.target(for: entry.path, from: library.entry(id)?.path))]]")
    }

    func attach(_ data: Data, name: String) {
        do { insert(try library.attach(data, name: name, to: id)) } catch { self.error = error.localizedDescription }
    }

    // MARK: Formatting

    /// Goes through the text view's own editing, so undo works.
    private func replace(_ range: NSRange, with text: String, select: NSRange? = nil) {
        guard let textView, let from = textView.position(from: textView.beginningOfDocument, offset: range.location),
              let to = textView.position(from: from, offset: range.length), let span = textView.textRange(from: from, to: to) else { return }
        textView.replace(span, withText: text)
        if let select { textView.selectedRange = select }
        textView.delegate?.textViewDidChange?(textView)
    }

    func insert(_ text: String) {
        guard let textView else { return }
        let range = textView.selectedRange
        replace(range, with: text, select: NSRange(location: range.location + (text as NSString).length, length: 0))
    }

    /// Puts something on lines of its own.
    func insertBlock(_ text: String, cursor offset: Int? = nil) {
        guard let textView else { return }
        let all = textView.text as NSString, range = textView.selectedRange
        let before = all.substring(to: range.location)
        let lead = before.isEmpty || before.hasSuffix("\n\n") ? "" : before.hasSuffix("\n") ? "\n" : "\n\n"
        let whole = lead + text + "\n"
        let length = (whole as NSString).length
        replace(range, with: whole, select: NSRange(location: range.location + (offset.map { $0 + (lead as NSString).length } ?? length), length: 0))
    }

    /// Bold, italic and so on: around the selection, or taken off if it is there.
    func wrap(_ mark: String) {
        guard let textView else { return }
        let text = textView.text as NSString, range = textView.selectedRange, n = (mark as NSString).length
        let around = NSRange(location: range.location - n, length: range.length + 2 * n)
        if around.location >= 0, NSMaxRange(around) <= text.length,
           text.substring(with: NSRange(location: around.location, length: n)) == mark,
           text.substring(with: NSRange(location: NSMaxRange(range), length: n)) == mark {
            replace(around, with: text.substring(with: range), select: NSRange(location: around.location, length: range.length))
        } else {
            replace(range, with: mark + text.substring(with: range) + mark, select: NSRange(location: range.location + n, length: range.length))
        }
    }

    /// Any heading, list or quote mark at the start of a line.
    private static let prefix = "^(\\s*)(#{1,6} |[-*+] \\[[ xX]\\] |[-*+] |\\d+\\. |> )?"

    /// Turns the selected lines into a list, quote or heading, or back into plain text.
    func setPrefix(_ prefix: String) {
        guard let textView else { return }
        let text = textView.text as NSString
        let range = text.lineRange(for: textView.selectedRange)
        var lines = text.substring(with: range).components(separatedBy: "\n")
        let hasEnd = lines.count > 1 && lines.last == ""
        if hasEnd { lines.removeLast() }
        let isOn = lines.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix(prefix) }
        lines = lines.enumerated().map { index, line in
            let mark = isOn ? "" : prefix == "1. " ? "\(index + 1). " : prefix
            return line.replacingOccurrences(of: Self.prefix, with: "$1\(mark)", options: .regularExpression)
        }
        let new = lines.joined(separator: "\n")
        replace(range, with: new + (hasEnd ? "\n" : ""), select: NSRange(location: range.location + (new as NSString).length, length: 0))
    }

    func cycleHeading() {
        guard let textView else { return }
        let text = textView.text as NSString
        let line = text.substring(with: text.lineRange(for: NSRange(location: textView.selectedRange.location, length: 0)))
        setPrefix(line.hasPrefix("### ") ? "### " : line.hasPrefix("## ") ? "### " : line.hasPrefix("# ") ? "## " : "# ")
    }

    /// Return in a list starts the next item; on an empty item it ends the list.
    func newline(at range: NSRange) -> Bool {
        guard let textView else { return false }
        let text = textView.text as NSString
        let start = text.lineRange(for: NSRange(location: range.location, length: 0)).location
        let line = text.substring(with: NSRange(location: start, length: range.location - start))
        guard let found = line.range(of: "^\\s*([-*+] \\[[ xX]\\] |[-*+] |\\d+\\. |> )", options: .regularExpression) else { return false }
        var mark = String(line[found])
        if line[found.upperBound...].allSatisfy(\.isWhitespace) {
            replace(NSRange(location: start, length: range.location - start), with: "", select: NSRange(location: start, length: 0))
            return true
        }
        mark = mark.replacingOccurrences(of: "\\[[xX]\\]", with: "[ ]", options: .regularExpression)
        if let digits = mark.range(of: "\\d+", options: .regularExpression), let n = Int(mark[digits]) { mark.replaceSubrange(digits, with: "\(n + 1)") }
        replace(range, with: "\n" + mark, select: NSRange(location: range.location + 1 + (mark as NSString).length, length: 0))
        return true
    }
}
