import UIKit
import DeckleKit

/// Prints a note, or saves it as a PDF from the print preview.
@MainActor
enum NotePrinter {
    static func show(_ entry: Entry, text: String, library: Library) async {
        let blocks = MarkdownBlock.parse(FrontMatter.split(text).body)
        var images: [String: String] = [:]
        for source in blocks.flatMap(sources) {
            guard let path = Paths.resolve(source: source, from: entry.path), let file = library.entry(at: path),
                  let data = try? await library.contents(file.id), let image = UIImage(data: data)?.jpegData(compressionQuality: 0.85) else { continue }
            images[source] = "data:image/jpeg;base64,\(image.base64EncodedString())"
        }
        let formatter = UIMarkupTextPrintFormatter(markupText: """
        <style>
        body { font: 11pt/1.55 -apple-system, sans-serif; color: #0e253e }
        h1 { font-size: 22pt } h2 { font-size: 16pt } h3 { font-size: 13pt }
        code, pre { font: 9pt/1.5 ui-monospace, monospace } pre { background: #f0f3f8; padding: 10pt; white-space: pre-wrap }
        blockquote { margin: 0; padding-left: 12pt; border-left: 2pt solid #4c47e4; color: #566578 }
        table { border-collapse: collapse } td, th { border: .5pt solid #ccc; padding: 4pt 7pt; text-align: left }
        img { max-width: 100% } a { color: inherit }
        </style>\(html(blocks, images))
        """)
        formatter.perPageContentInsets = UIEdgeInsets(top: 56, left: 56, bottom: 56, right: 56)
        let info = UIPrintInfo.printInfo()
        info.jobName = entry.title
        let printer = UIPrintInteractionController.shared
        printer.printInfo = info
        printer.printFormatter = formatter
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        // An iPad shows it as a popover, which has to come from somewhere.
        if UIDevice.current.userInterfaceIdiom == .pad {
            printer.present(from: CGRect(x: window.bounds.midX, y: 60, width: 1, height: 1), in: window, animated: true)
        } else {
            printer.present(animated: true)
        }
    }

    private static func sources(_ block: MarkdownBlock) -> [String] {
        switch block {
        case .image(_, let source): return [source]
        case .quote(let inner): return inner.flatMap(sources)
        case .list(let items): return items.flatMap { $0.blocks.flatMap(sources) }
        default: return []
        }
    }

    private static func html(_ blocks: [MarkdownBlock], _ images: [String: String]) -> String {
        blocks.map { block in
            switch block {
            case .heading(let level, let text): return "<h\(level)>\(inline(text))</h\(level)>"
            case .paragraph(let text): return "<p>\(inline(text).replacingOccurrences(of: "\n", with: "<br>"))</p>"
            case .quote(let inner): return "<blockquote>\(html(inner, images))</blockquote>"
            case .code(_, let text): return "<pre>\(escaped(text))</pre>"
            case .rule: return "<hr>"
            case .image(let alt, let source):
                return images[source].map { "<p><img src=\"\($0)\"></p>" } ?? "<p><i>\(escaped(alt.isEmpty ? source : alt))</i></p>"
            case .table(let header, _, let rows):
                let head = header.map { "<th>\(inline($0))</th>" }.joined()
                let body = rows.map { "<tr>" + $0.map { "<td>\(inline($0))</td>" }.joined() + "</tr>" }.joined()
                return "<table><tr>\(head)</tr>\(body)</table>"
            case .list(let items):
                return items.map { item in
                    let mark: String
                    switch item.marker {
                    case .bullet: mark = "•"
                    case .number(let n): mark = "\(n)."
                    case .check(let done, _): mark = done ? "☑" : "☐"
                    }
                    return "<table style=\"border:0\"><tr><td style=\"border:0;padding:2pt 6pt;vertical-align:top\">\(mark)</td><td style=\"border:0;padding:2pt 0\">\(tight(item.blocks, images))</td></tr></table>"
                }.joined()
            }
        }.joined(separator: "\n")
    }

    /// A list item's own line shouldn't stand apart as a paragraph does.
    private static func tight(_ blocks: [MarkdownBlock], _ images: [String: String]) -> String {
        blocks.map { block in
            if case .paragraph(let text) = block { return inline(text) } else { return html([block], images) }
        }.joined()
    }

    private static func inline(_ source: String) -> String {
        let text = Inline.parse(source)
        return text.runs.map { run in
            var out = escaped(String(text[run.range].characters))
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.code) { out = "<code>\(out)</code>" }
            if intent.contains(.emphasized) { out = "<em>\(out)</em>" }
            if intent.contains(.stronglyEmphasized) { out = "<strong>\(out)</strong>" }
            if intent.contains(.strikethrough) { out = "<s>\(out)</s>" }
            return out
        }.joined()
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}
