import SwiftUI
import DeckleKit

/// One note, for reading. The pencil turns it into the editor.
struct NoteView: View {
    let id: UUID
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open
    @Environment(\.dismiss) private var dismiss
    @State private var actions = ItemActions()
    @State private var editor: EditorModel?
    @State private var sheet: Sheet?
    @State private var scrollTarget: Int?

    private enum Sheet: Identifiable {
        case properties, history, task(String)
        var id: String {
            switch self {
            case .properties: return "properties"
            case .history: return "history"
            case .task(let text): return "task \(text)"
            }
        }
    }

    var body: some View {
        // Read here so the note is drawn again when its text changes.
        let _ = library.contentVersion[id]
        let entry = library.entry(id)
        let text = library.text(id)
        Group {
            if let editor {
                NoteEditor(model: editor) { sheet = .task($0) }
            } else if let entry, let text {
                reading(entry, text)
            } else if entry != nil {
                EmptyState(symbol: "icloud.and.arrow.down", title: "Not on this device yet", message: "It will be here once Deckle can reach your server.")
                    .frame(maxHeight: .infinity)
                    .task { _ = try? await library.contents(id) }
            }
        }
        .background(palette.page.ignoresSafeArea())
        .navigationTitle(entry?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar(entry, text ?? "") }
        .itemActions(actions)
        .sheet(item: $sheet) { sheet in
            Themed {
                switch sheet {
                case .properties: PropertiesSheet(id: id)
                case .history: HistorySheet(id: id)
                case .task(let title): TaskSheet(draft: TaskDraft(title: title, sourceNote: library.entry(id)?.path))
                }
            }
        }
        .onAppear {
            guard model.startEditing == id else { return }
            model.startEditing = nil
            edit()
        }
        .onDisappear { finish() }
        .onChange(of: library.contentVersion[id]) { editor?.refresh() }
    }

    private func edit() {
        guard library.entry(id) != nil else { return }
        editor = EditorModel(id: id, library: library)
    }

    private func finish() {
        editor?.finish()
        editor = nil
    }

    // MARK: Reading

    private func reading(_ entry: Entry, _ text: String) -> some View {
        let (block, body) = FrontMatter.split(text)
        let blocks = MarkdownBlock.parse(body)
        return ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    NoteHeader(entry: entry, words: body.split(whereSeparator: \.isWhitespace).count)
                    let properties = FrontMatter.parse(block)
                    if !properties.isEmpty {
                        Button { sheet = .properties } label: { PropertyPills(properties: properties) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Edits the properties")
                    }
                    if blocks.isEmpty {
                        Text("Nothing here yet. Tap the pencil to write.").foregroundStyle(palette.faint)
                    }
                    MarkdownView(blocks: blocks, path: entry.path) { line in
                        actions.attempt { try library.save(id, text: block + MarkdownBlock.toggling(checkboxAt: line, in: body)) }
                    }
                    BacklinksView(id: id).padding(.top, 20)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: scrollTarget) {
                guard let target = scrollTarget else { return }
                withAnimation { scroll.scrollTo(target, anchor: .top) }
                scrollTarget = nil
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private func toolbar(_ entry: Entry?, _ text: String) -> some ToolbarContent {
        if editor != nil {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: finish).fontWeight(.semibold)
            }
        } else if let entry {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Edit", systemImage: "pencil", action: edit)
                Menu("More", systemImage: "ellipsis.circle") {
                    contents(text)
                    Button("Properties", systemImage: "tag") { sheet = .properties }
                    Button("Version history", systemImage: "clock.arrow.circlepath") { sheet = .history }
                    Divider()
                    Button("Rename", systemImage: "pencil.line") { actions.rename(entry) }
                    Button("Move to folder…", systemImage: "folder") { actions.moving = .entry(id) }
                    Button("Add to tasks", systemImage: "checklist") { sheet = .task(entry.title) }
                    Divider()
                    Button("Share as Markdown", systemImage: "square.and.arrow.up") { actions.share(entry, from: library) }
                    Button("Print or save as PDF", systemImage: "printer") { Task { await NotePrinter.show(entry, text: text, library: library) } }
                    Divider()
                    Button("Move to recycle bin", systemImage: "trash", role: .destructive) {
                        actions.attempt { try library.trash(id) }
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder private func contents(_ text: String) -> some View {
        let headings = MarkdownBlock.parse(FrontMatter.split(text).body).enumerated().compactMap { index, block -> (Int, Int, String)? in
            if case .heading(let level, let text) = block { return (index, level, Inline.plain(text)) } else { return nil }
        }
        if headings.count > 1 {
            Menu("Contents", systemImage: "list.bullet.indent") {
                ForEach(headings, id: \.0) { index, level, title in
                    Button(String(repeating: "    ", count: max(0, level - 1)) + title) { scrollTarget = index }
                }
            }
        }
    }
}

private struct NoteHeader: View {
    let entry: Entry
    let words: Int
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open

    var body: some View {
        HStack(spacing: 6) {
            if !entry.folder.isEmpty {
                Button { open(.folder(entry.folder)) } label: {
                    HStack(spacing: 6) { FolderBadge(path: entry.folder, size: 20); Text(Paths.name(entry.folder)).lineLimit(1) }
                }
                .buttonStyle(.plain)
                Text("·")
            }
            Text(entry.updatedAt.ago)
            Text("·")
            Text(words == 1 ? "1 word" : "\(words) words")
            if entry.isDirty { Image(systemName: "arrow.up.circle").accessibilityLabel("Waiting to sync") }
        }
        .font(.deckle(.footnote))
        .foregroundStyle(palette.muted)
        .lineLimit(1)
    }
}

private struct PropertyPills: View {
    let properties: [(key: String, value: FrontMatter.Value)]
    @Environment(\.palette) private var palette

    var body: some View {
        Flow(spacing: 6) {
            ForEach(Array(properties.enumerated()), id: \.offset) { _, property in
                if property.key == "tags" {
                    ForEach(property.value.list, id: \.self) { Pill("#" + $0.trimmingCharacters(in: CharacterSet(charactersIn: "#"))) }
                } else if !property.value.text.isEmpty {
                    HStack(spacing: 5) {
                        Text(property.key).foregroundStyle(palette.muted)
                        Text(property.value.text)
                    }
                    .font(.deckle(.caption, .medium))
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .overlay { Capsule().strokeBorder(palette.line) }
                }
            }
        }
    }
}

struct BacklinksView: View {
    let id: UUID
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open
    @State private var links: [Library.Backlink] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !links.isEmpty {
                SectionLabel("Linked from", count: links.count)
                ForEach(links) { link in
                    Button { open(.entry(link.entry.id)) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(link.entry.title).font(.deckle(.subheadline, .semibold))
                            Text(Inline.plain(link.context)).font(.deckle(.footnote)).foregroundStyle(palette.muted).lineLimit(2)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.raised, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .task(id: library.lastSync) { links = library.backlinks(to: id) }
    }
}

// MARK: - Properties

struct PropertiesSheet: View {
    let id: UUID
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [Row] = []
    @State private var original: [String] = []
    @State private var error: String?

    private struct Row: Identifiable {
        let id = UUID()
        var key: String
        var value: String
        /// Kept as it was unless it is edited, so a list or a number stays one.
        var was: FrontMatter.Value?
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach($rows) { $row in
                        HStack(alignment: .firstTextBaseline) {
                            TextField("Name", text: $row.key).font(.deckle(.subheadline, .medium)).foregroundStyle(palette.muted).frame(width: 110)
                                .textInputAutocapitalization(.never)
                            TextField("Value", text: $row.value, axis: .vertical)
                        }
                        .listRowBackground(palette.page)
                    }
                    .onDelete { rows.remove(atOffsets: $0) }
                    Button("Add a property", systemImage: "plus") { rows.append(Row(key: "", value: "")) }.listRowBackground(palette.page)
                } footer: {
                    Text("Separate tags with commas. Agents read these too.").font(.deckle(.footnote))
                }
            }
            .deckleList()
            .navigationTitle("Properties")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .errorAlert($error)
        }
        .onAppear {
            let found = FrontMatter.parse(library.text(id) ?? "")
            original = found.map(\.key)
            rows = found.map { Row(key: $0.key, value: Self.shown($0.value), was: $0.value) }
            if !original.contains("tags") { rows.append(Row(key: "tags", value: "")) }
        }
    }

    private static func shown(_ value: FrontMatter.Value) -> String {
        if case .list(let items) = value { return items.joined(separator: ", ") } else { return value.text }
    }

    private func save() {
        var patch: [(String, FrontMatter.Value?)] = []
        let kept = rows.map { $0.key.trimmingCharacters(in: .whitespaces) }
        for key in original where !kept.contains(key) { patch.append((key, nil)) }
        for (row, key) in zip(rows, kept) where !key.isEmpty {
            if let was = row.was, original.contains(key), Self.shown(was) == row.value { continue }
            let value = row.value.trimmingCharacters(in: .whitespacesAndNewlines)
            let isList: Bool = { if case .list = row.was { return true } else { return key == "tags" } }()
            if value.isEmpty { if original.contains(key) { patch.append((key, nil)) } }
            else if isList { patch.append((key, .list(value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }))) }
            else { patch.append((key, FrontMatter.Value(typed: value))) }
        }
        do {
            if !patch.isEmpty { try library.save(id, text: FrontMatter.setting(patch, in: library.text(id) ?? "")) }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - History

struct HistorySheet: View {
    let id: UUID
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var snapshots: [Snapshot]?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List(snapshots ?? []) { snapshot in
                NavigationLink {
                    CompareView(title: snapshot.saved.formatted(date: .abbreviated, time: .shortened), id: id) {
                        try await library.text(of: snapshot)
                    } restore: {
                        try await library.restore(snapshot, to: id)
                        dismiss()
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.saved, format: .dateTime.weekday().day().month().hour().minute()).font(.deckle(.body, .medium))
                        if !snapshot.reason.isEmpty { Text(snapshot.reason).font(.deckle(.footnote)).foregroundStyle(palette.muted) }
                    }
                }
                .listRowBackground(palette.page)
            }
            .deckleList()
            .overlay {
                if let error { EmptyState(symbol: "wifi.slash", title: "Can't get the history", message: error) }
                else if snapshots == nil { ProgressView() }
                else if snapshots?.isEmpty == true { EmptyState(symbol: "clock", title: "No earlier versions", message: "Deckle keeps a copy as a note changes.") }
            }
            .navigationTitle("Version history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task {
            do { snapshots = try await library.history(of: id) } catch { self.error = error.localizedDescription }
        }
    }
}

/// An older version against the note as it is now, line by line.
struct CompareView: View {
    let title: String
    let id: UUID
    let before: () async throws -> String
    var restore: (() async throws -> Void)?
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @State private var lines: [DiffLine]?
    @State private var error: String?
    @State private var isRestoring = false

    init(title: String, id: UUID, before: @escaping () async throws -> String, restore: (() async throws -> Void)? = nil) {
        self.title = title
        self.id = id
        self.before = before
        self.restore = restore
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(lines ?? []) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(line.kind == .added ? "+" : line.kind == .removed ? "−" : " ").foregroundStyle(palette.muted).frame(width: 12)
                        Text(line.text.isEmpty ? " " : line.text).strikethrough(line.kind == .removed)
                        Spacer(minLength: 0)
                    }
                    .font(.deckle(.footnote, .mono))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 3)
                    .foregroundStyle(line.kind == .same ? palette.muted : palette.text)
                    .background(line.kind == .added ? Color.green.opacity(0.16) : line.kind == .removed ? palette.danger.opacity(0.14) : .clear)
                    .accessibilityLabel((line.kind == .added ? "Added: " : line.kind == .removed ? "Removed: " : "") + line.text)
                }
            }
            .padding(.vertical, 12)
        }
        .overlay {
            if let error { EmptyState(symbol: "wifi.slash", title: "Can't compare this", message: error) }
            else if lines == nil { ProgressView() }
            else if lines!.allSatisfy({ $0.kind == .same }) { EmptyState(symbol: "equal", title: "No differences", message: "The note says the same now.") }
        }
        .background(palette.page.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let restore, lines != nil {
                Button("Restore") {
                    isRestoring = true
                    Task {
                        do { try await restore() } catch { self.error = error.localizedDescription }
                        isRestoring = false
                    }
                }
                .disabled(isRestoring)
            }
        }
        .task {
            do { lines = DiffLine.compare(try await before(), library.text(id) ?? "") } catch { self.error = error.localizedDescription }
        }
    }
}
