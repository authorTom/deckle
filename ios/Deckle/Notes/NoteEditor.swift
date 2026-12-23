import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import DeckleKit

/// The Markdown editor: the text styled as it is typed, over a bar of tools.
struct NoteEditor: View {
    @Bindable var model: EditorModel
    /// Makes a task out of the selected words.
    let addTask: (String) -> Void
    @Environment(\.palette) private var palette
    @State private var photos: [PhotosPickerItem] = []
    @State private var isPickingPhoto = false
    @State private var isPickingFile = false

    var body: some View {
        MarkdownTextView(model: model, palette: palette, addTask: addTask)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if model.linkQuery != nil { suggestions }
                    bar
                }
                .background(palette.raised)
                .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
            }
            .photosPicker(isPresented: $isPickingPhoto, selection: $photos, matching: .images)
            .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                do { for file in try Import.read(try result.get(), unpacking: false) { model.attach(file.data, name: file.path) } }
                catch { model.error = error.localizedDescription }
            }
            .onChange(of: photos) {
                let picked = photos
                photos = []
                Task { for item in picked { await attach(item) } }
            }
            .errorAlert($model.error)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in model.flush() }
    }

    private func attach(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            model.error = "That photo couldn't be read."
            return
        }
        // Browsers other than Safari can't show HEIC, so those become JPEG.
        let type = item.supportedContentTypes.first { $0.conforms(to: .image) } ?? .jpeg
        let isWeb = [UTType.png, .jpeg, .gif, .webP].contains(type)
        let stamp = Date().formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)", timeZone: .current, calendar: .current))
        if isWeb { model.attach(data, name: "Photo \(stamp).\(type.preferredFilenameExtension ?? "jpg")") }
        else if let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.9) { model.attach(jpeg, name: "Photo \(stamp).jpg") }
        else { model.error = "That photo couldn't be read." }
    }

    private var suggestions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if model.suggestions.isEmpty { Text("No note by that name yet").font(.deckle(.subheadline)).foregroundStyle(palette.muted) }
                ForEach(model.suggestions) { entry in
                    Button { model.link(to: entry) } label: {
                        Label(entry.title, systemImage: FileIcon.symbol(entry.path))
                            .font(.deckle(.subheadline, .medium)).lineLimit(1)
                            .padding(.horizontal, 12).frame(height: 34)
                            .background(palette.page, in: Capsule())
                            .overlay { Capsule().strokeBorder(palette.line) }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
        }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    tool("Heading", "textformat.size") { model.cycleHeading() }
                    tool("Bold", "bold") { model.wrap("**") }
                    tool("Italic", "italic") { model.wrap("*") }
                    tool("Checklist", "checklist") { model.setPrefix("- [ ] ") }
                    tool("List", "list.bullet") { model.setPrefix("- ") }
                    tool("Link to a note", "link") { model.insert("[["); model.updateSuggestions() }
                    tool("Photo", "photo") { isPickingPhoto = true }
                    Menu {
                        Button("Numbered list", systemImage: "list.number") { model.setPrefix("1. ") }
                        Button("Quote", systemImage: "text.quote") { model.setPrefix("> ") }
                        Button("Strikethrough", systemImage: "strikethrough") { model.wrap("~~") }
                        Button("Code", systemImage: "chevron.left.forwardslash.chevron.right") { model.wrap("`") }
                        Button("Code block", systemImage: "curlybraces") { model.insertBlock("```\n\n```", cursor: 4) }
                        Button("Table", systemImage: "tablecells") { model.insertBlock("| Column | Column |\n| --- | --- |\n|  |  |", cursor: 2) }
                        Button("Divider", systemImage: "minus") { model.insertBlock("---") }
                        Button("Web link", systemImage: "globe") { model.insert("[](https://)") }
                        Button("Today's date", systemImage: "calendar") { model.insert(Date().formatted(date: .long, time: .omitted)) }
                        Button("Attach a file", systemImage: "paperclip") { isPickingFile = true }
                    } label: { icon("plus") }
                    .accessibilityLabel("Insert")
                    tool("Undo", "arrow.uturn.backward") { model.textView?.undoManager?.undo() }
                    tool("Redo", "arrow.uturn.forward") { model.textView?.undoManager?.redo() }
                }
                .padding(.horizontal, 8)
            }
            tool("Hide keyboard", "keyboard.chevron.compact.down") { model.textView?.resignFirstResponder() }.padding(.trailing, 8)
        }
        .frame(height: 48)
    }

    private func tool(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { icon(symbol) }.buttonStyle(.plain).accessibilityLabel(name)
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(palette.text)
            // Narrow enough that Insert, the eighth, isn't cut in half on most phones.
            .frame(width: 40, height: 44).contentShape(Rectangle())
    }
}

/// The system text view, which has the selection, undo and dictation people expect.
private struct MarkdownTextView: UIViewRepresentable {
    let model: EditorModel
    let palette: Palette
    let addTask: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(model: model, addTask: addTask) }

    func makeUIView(context: Context) -> UITextView {
        let view = PastingTextView(usingTextLayoutManager: false)
        view.onPasteImage = { model.attach($0, name: "Pasted image.png") }
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.adjustsFontForContentSizeCategory = true
        // Straight quotes and dashes: this is Markdown, and code gets pasted into it.
        view.smartDashesType = .no
        view.smartQuotesType = .no
        view.isFindInteractionEnabled = true
        view.accessibilityIdentifier = "editor"
        view.text = model.start
        model.textView = view
        context.coordinator.style(view, palette)
        view.selectedRange = NSRange(location: (view.text as NSString).length, length: 0)
        DispatchQueue.main.async { view.becomeFirstResponder() }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if context.coordinator.palette != palette { context.coordinator.style(view, palette) }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        let model: EditorModel
        let addTask: (String) -> Void
        var palette: Palette?

        init(model: EditorModel, addTask: @escaping (String) -> Void) {
            self.model = model
            self.addTask = addTask
        }

        func style(_ view: UITextView, _ palette: Palette) {
            self.palette = palette
            view.tintColor = UIColor(palette.accent)
            MarkdownStyle.apply(to: view, palette)
        }

        func textViewDidChange(_ view: UITextView) {
            // Text being composed, in Japanese say, is marked up by the keyboard.
            if view.markedTextRange == nil, let palette { MarkdownStyle.apply(to: view, palette) }
            model.changed()
        }

        func textViewDidChangeSelection(_ view: UITextView) { model.updateSuggestions() }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            text != "\n" || view.markedTextRange != nil || !model.newline(at: range)
        }

        func textView(_ view: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.length > 0 else { return nil }
            let words = (view.text as NSString).substring(with: range)
            let action = UIAction(title: "Add as task", image: UIImage(systemName: "checklist")) { [addTask] _ in
                addTask(Inline.plain(words.split(whereSeparator: \.isNewline).joined(separator: " "))
                    .replacingOccurrences(of: "^\\s*([-*+]|\\d+\\.|#{1,6})\\s+(\\[[ xX]\\]\\s+)?", with: "", options: .regularExpression))
            }
            return UIMenu(children: [action] + suggestedActions)
        }
    }
}

private final class PastingTextView: UITextView {
    var onPasteImage: ((Data) -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        // A comfortable measure on an iPad, a small margin on a phone.
        let side = max(16, (bounds.width - 720) / 2 + 16)
        if textContainerInset.left != side { textContainerInset = UIEdgeInsets(top: 16, left: side, bottom: 40, right: side) }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), UIPasteboard.general.hasImages { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        let board = UIPasteboard.general
        if board.hasImages, !board.hasStrings, let png = board.image?.pngData() { onPasteImage?(png) } else { super.paste(sender) }
    }
}

/// Shows what the Markdown means without hiding it: headings are big, bold is
/// bold, and the marks themselves step back.
@MainActor
enum MarkdownStyle {
    private static func pattern(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let bold = pattern("(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)\\1")
    private static let italic = pattern("(?<![\\*\\w])([*_])(?![\\s*_])([^*_\\n]+?)(?<!\\s)\\1(?![\\*\\w])")
    private static let strike = pattern("(~~)(.+?)\\1")
    private static let code = pattern("(`+)(.+?)\\1")
    private static let link = pattern("!?\\[([^\\]\\n]*)\\]\\(([^)\\n]*)\\)")
    private static let wiki = pattern("\\[\\[([^\\]\\n]+)\\]\\]")
    private static let line = pattern("^(\\s*)(#{1,6} |[-*+] \\[[ xX]\\] |[-*+] |\\d+\\. |> )")

    static func apply(to view: UITextView, _ palette: Palette) {
        let storage = view.textStorage
        let text = storage.string as NSString
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        let base: [NSAttributedString.Key: Any] = [.font: UIFont.deckle(17), .foregroundColor: UIColor(palette.text), .paragraphStyle: paragraph]
        let faint = UIColor(palette.faint), accent = UIColor(palette.accent), muted = UIColor(palette.muted)
        let mono = UIFont.deckle(15, .mono)

        storage.beginEditing()
        storage.setAttributes(base, range: NSRange(location: 0, length: text.length))
        var inCode = false
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byParagraphs) { _, range, _, _ in
            let raw = text.substring(with: range)
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inCode.toggle()
                storage.addAttributes([.font: mono, .foregroundColor: faint], range: range)
                return
            }
            if inCode { storage.addAttributes([.font: mono, .foregroundColor: muted], range: range); return }

            if let found = line.firstMatch(in: storage.string, range: range) {
                let mark = found.range(at: 2), kind = text.substring(with: mark)
                if kind.hasPrefix("#") {
                    let level = kind.count - 1
                    storage.addAttribute(.font, value: UIFont.deckle(level == 1 ? 27 : level == 2 ? 22 : level == 3 ? 19 : 17, .semibold), range: range)
                    storage.addAttribute(.foregroundColor, value: faint, range: mark)
                } else {
                    storage.addAttribute(.foregroundColor, value: accent, range: mark)
                    if kind == "> " { storage.addAttribute(.foregroundColor, value: muted, range: NSRange(location: NSMaxRange(mark), length: NSMaxRange(range) - NSMaxRange(mark))) }
                    if kind.contains("[x]") || kind.contains("[X]") {
                        storage.addAttribute(.foregroundColor, value: faint, range: NSRange(location: NSMaxRange(mark), length: NSMaxRange(range) - NSMaxRange(mark)))
                    }
                }
            }
            // Most lines have none of these, and are done.
            guard raw.contains(where: { "*_~`[".contains($0) }) else { return }
            each(bold, storage, range) { style(storage, $0, .bold, faint) }
            each(italic, storage, range) { style(storage, $0, .italic, faint) }
            each(strike, storage, range) {
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: $0.range(at: 2))
                storage.addAttribute(.foregroundColor, value: faint, range: $0.range)
            }
            each(link, storage, range) {
                storage.addAttribute(.foregroundColor, value: faint, range: $0.range)
                storage.addAttribute(.foregroundColor, value: accent, range: $0.range(at: 1))
            }
            each(wiki, storage, range) {
                storage.addAttribute(.foregroundColor, value: faint, range: $0.range)
                storage.addAttribute(.foregroundColor, value: accent, range: $0.range(at: 1))
            }
            each(code, storage, range) {
                storage.addAttributes([.font: mono, .backgroundColor: UIColor(palette.pressed)], range: $0.range)
            }
        }
        storage.endEditing()
        view.typingAttributes = base
    }

    private static func each(_ pattern: NSRegularExpression, _ storage: NSTextStorage, _ range: NSRange, _ body: (NSTextCheckingResult) -> Void) {
        pattern.matches(in: storage.string, range: range).forEach(body)
    }

    /// Bold or italic at whatever size the line already is.
    private static func style(_ storage: NSTextStorage, _ found: NSTextCheckingResult, _ face: Face, _ faint: UIColor) {
        let size = (storage.attribute(.font, at: found.range.location, effectiveRange: nil) as? UIFont)?.pointSize ?? 17
        if let font = UIFont(name: face.rawValue, size: size) { storage.addAttribute(.font, value: font, range: found.range(at: 2)) }
        let n = found.range(at: 1).length
        storage.addAttribute(.foregroundColor, value: faint, range: NSRange(location: found.range.location, length: n))
        storage.addAttribute(.foregroundColor, value: faint, range: NSRange(location: NSMaxRange(found.range) - n, length: n))
    }
}
