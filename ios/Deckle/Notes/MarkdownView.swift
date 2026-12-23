import SwiftUI
import DeckleKit

/// A note laid out for reading.
struct MarkdownView: View {
    let blocks: [MarkdownBlock]
    /// Where the note is, which links and images are relative to.
    let path: String
    /// Ticks the checkbox on a line of the note.
    var onToggle: ((Int) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                BlockView(block: block, path: path, onToggle: onToggle).id(index)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(OpensLibraryLinks(path: path))
    }
}

/// Links inside a note open in the app; anything on the web opens in the browser.
private struct OpensLibraryLinks: ViewModifier {
    let path: String
    @Environment(\.open) private var open
    @Environment(Library.self) private var library

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            if url.scheme == "deckle-link" {
                let target = String(url.absoluteString.dropFirst("deckle-link:".count)).removingPercentEncoding ?? ""
                if let found = library.resolver.path(for: target, from: path), let entry = library.entry(at: found) { open(.entry(entry.id)) }
                return .handled
            }
            guard url.scheme == nil else { return .systemAction }
            if let file = Paths.resolve(source: url.relativeString, from: path), let entry = library.entry(at: file) { open(.entry(entry.id)) }
            return .handled
        })
    }
}

private struct BlockView: View {
    let block: MarkdownBlock
    let path: String
    let onToggle: ((Int) -> Void)?
    @Environment(\.palette) private var palette

    var body: some View {
        switch block {
        case .heading(let level, let text):
            InlineText(text, path: path, style: level == 1 ? .title : level == 2 ? .title2 : level == 3 ? .title3 : .headline, face: .semibold)
                .kerning(level < 3 ? -0.5 : 0)
                .padding(.top, level == 1 ? 4 : 10)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            InlineText(text, path: path).lineSpacing(5)
        case .list(let items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in ItemView(item: item, path: path, onToggle: onToggle) }
            }
        case .quote(let blocks):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in BlockView(block: block, path: path, onToggle: onToggle) }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.quote, in: RoundedRectangle(cornerRadius: 16))
        case .code(_, let text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text).font(.deckle(.footnote, .mono)).foregroundStyle(palette.codeText).lineSpacing(4).padding(16)
                    .textSelection(.enabled)
            }
            .background(palette.codeBackground, in: RoundedRectangle(cornerRadius: 16))
            .contextMenu { Button("Copy code", systemImage: "doc.on.doc") { UIPasteboard.general.string = text } }
        case .table(let header, let alignments, let rows):
            TableView(header: header, alignments: alignments, rows: rows, path: path)
        case .image(let alt, let source):
            NoteImage(alt: alt, source: source, path: path)
        case .rule:
            Rectangle().fill(palette.line).frame(height: 1).padding(.vertical, 6)
        }
    }
}

private struct ItemView: View {
    let item: MarkdownBlock.Item
    let path: String
    let onToggle: ((Int) -> Void)?
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            marker
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(item.blocks.enumerated()), id: \.offset) { _, block in BlockView(block: block, path: path, onToggle: onToggle) }
            }
            .opacity(isDone ? 0.55 : 1)
        }
    }

    private var isDone: Bool { if case .check(true, _) = item.marker { return true } else { return false } }

    @ViewBuilder private var marker: some View {
        switch item.marker {
        case .bullet:
            Text("•").foregroundStyle(palette.accent).frame(minWidth: 14)
        case .number(let n):
            Text("\(n).").font(.deckle(.body, .medium)).monospacedDigit().foregroundStyle(palette.accent).frame(minWidth: 14)
        case .check(let done, let line):
            Button { onToggle?(line) } label: {
                Image(systemName: done ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20))
                    .foregroundStyle(done ? palette.accent : palette.faint)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle().inset(by: -9))
            }
            .buttonStyle(.plain)
            .disabled(onToggle == nil)
            .accessibilityLabel(done ? "Done" : "Not done")
        }
    }
}

private struct TableView: View {
    let header: [String]
    let alignments: [MarkdownBlock.Alignment]
    let rows: [[String]]
    let path: String
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow { ForEach(header.indices, id: \.self) { cell(header[$0], $0, .semibold) } }
                    .background(palette.raised)
                ForEach(rows.indices, id: \.self) { r in
                    Rectangle().fill(palette.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow { ForEach(header.indices, id: \.self) { cell($0 < rows[r].count ? rows[r][$0] : "", $0, .regular) } }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(palette.line) }
        }
    }

    private func cell(_ text: String, _ column: Int, _ face: Face) -> some View {
        let side: HorizontalAlignment = column < alignments.count ? (alignments[column] == .trailing ? .trailing : alignments[column] == .center ? .center : .leading) : .leading
        return InlineText(text, path: path, style: .subheadline, face: face)
            .frame(maxWidth: 240, alignment: .leading)
            .fixedSize(horizontal: text.count < 30, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .gridColumnAlignment(side)
    }
}

private struct NoteImage: View {
    let alt: String
    let source: String
    let path: String
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open
    @State private var image: UIImage?
    @State private var failed = false

    private var entry: Entry? { Paths.resolve(source: source, from: path).flatMap { library.entry(at: $0) } }

    var body: some View {
        Group {
            if let entry {
                Button { open(.entry(entry.id)) } label: { local(entry) }.buttonStyle(.plain)
                    .task(id: library.contentVersion[entry.id]) {
                        if let data = try? await library.contents(entry.id), let decoded = UIImage(data: data) {
                            image = await decoded.byPreparingForDisplay() ?? decoded
                        } else { failed = true }
                    }
            } else if let url = URL(string: source), url.scheme?.hasPrefix("http") == true {
                AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { waiting }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                missing(alt.isEmpty ? source : alt)
            }
        }
        .accessibilityLabel(alt.isEmpty ? "Image" : alt)
    }

    @ViewBuilder private func local(_ entry: Entry) -> some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFit()
                .frame(maxWidth: image.size.width)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        } else if failed { missing(entry.name) } else { waiting }
    }

    private var waiting: some View {
        RoundedRectangle(cornerRadius: 14).fill(palette.raised).frame(height: 160)
    }

    private func missing(_ name: String) -> some View {
        Label(name, systemImage: "photo").font(.deckle(.subheadline)).foregroundStyle(palette.muted)
            .padding(12).background(palette.raised, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Text with its inline Markdown: bold, italic, code, links and [[wikilinks]].
struct InlineText: View {
    let source: String
    let path: String
    let style: Font.TextStyle
    let face: Face
    @Environment(\.palette) private var palette
    @Environment(Library.self) private var library

    init(_ source: String, path: String, style: Font.TextStyle = .body, face: Face = .regular) {
        self.source = source
        self.path = path
        self.style = style
        self.face = face
    }

    var body: some View { Text(rendered).font(.deckle(style, face)) }

    private var rendered: AttributedString {
        let resolver = source.contains("[[") ? library.resolver : nil
        var text = Inline.parse(source)
        for run in text.runs {
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.code) {
                text[run.range].font = .deckle(style, .mono)
                text[run.range].backgroundColor = palette.pressed
            } else if intent.contains(.stronglyEmphasized) {
                text[run.range].font = intent.contains(.emphasized) ? .deckle(style, .bold).italic() : .deckle(style, .bold)
            } else if intent.contains(.emphasized) {
                text[run.range].font = .deckle(style, .italic)
            }
            if intent.contains(.strikethrough) { text[run.range].strikethroughStyle = .single }
            if let link = run.link {
                let target = link.scheme == "deckle-link" ? String(link.absoluteString.dropFirst("deckle-link:".count)).removingPercentEncoding : nil
                let leads = target.map { resolver?.path(for: $0, from: path) != nil } ?? true
                text[run.range].foregroundColor = leads ? palette.accent : palette.faint
                text[run.range].underlineStyle = leads ? .single : Text.LineStyle(pattern: .dot)
            }
            text[run.range].inlinePresentationIntent = nil
        }
        return text
    }
}

enum Inline {
    static func parse(_ source: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        return (try? AttributedString(markdown: linked(source), options: options)) ?? AttributedString(source)
    }

    /// [[Note|label]] as an ordinary link, so the system's parser finds it.
    private static func linked(_ source: String) -> String {
        guard source.contains("[[") else { return source }
        var out = "", at = source.startIndex
        for link in Wikilinks.links(in: source) {
            out += source[at..<link.range.lowerBound]
            let label = (link.label ?? Paths.title(link.target)).replacingOccurrences(of: "([\\\\\\[\\]*_`])", with: "\\\\$1", options: .regularExpression)
            out += "[\(label)](deckle-link:\(link.target.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))"
            at = link.range.upperBound
        }
        return out + source[at...]
    }

    /// The words alone, for one-line summaries.
    static func plain(_ source: String) -> String { String(parse(source).characters) }
}
