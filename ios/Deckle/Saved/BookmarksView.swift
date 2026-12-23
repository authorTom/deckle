import SwiftUI
import DeckleKit

struct BookmarksView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @State private var filter: String?
    @State private var editing: Editing?
    @State private var name = ""
    @State private var renaming: String?
    @State private var isNaming = false
    @State private var isDeleting = false
    @State private var error: String?

    private struct Editing: Identifiable {
        let id = UUID()
        let bookmark: Bookmark?
    }

    private var collections: [ColorLabel] { library.bookmarks.collections }
    private var shown: [Bookmark] { library.bookmarks.all.filter { filter == nil || $0.collectionID == filter } }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    FilterChip(title: "All", count: library.bookmarks.all.count, isOn: filter == nil) { filter = nil }
                    ForEach(collections) { item in
                        FilterChip(title: item.name, count: library.bookmarks.all.filter { $0.collectionID == item.id }.count, color: Color(label: item.color), isOn: filter == item.id) { filter = item.id }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            List(shown) {
                // Lines start under the words, past the 34-point badge and its gap.
                row($0).listRowBackground(palette.page).alignmentGuide(.listRowSeparatorLeading) { _ in 46 }
            }
                .deckleList()
                .contentMargins(.top, 8, for: .scrollContent)
                .overlay {
                    if shown.isEmpty { EmptyState(symbol: "bookmark", title: "No bookmarks here", message: "Tap + to save a link. Agents can save the ones they find useful too.") }
                }
                .refreshable { await model.sync() }
        }
        .background(palette.desk.ignoresSafeArea())
        .navigationTitle("Saved")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu("Collections", systemImage: "ellipsis.circle") {
                    Button("New collection", systemImage: "folder.badge.plus") { name = ""; renaming = nil; isNaming = true }
                    if let current = collections.first(where: { $0.id == filter }) {
                        Button("Rename “\(current.name)”", systemImage: "pencil") { name = current.name; renaming = current.id; isNaming = true }
                        Button("Delete “\(current.name)”", systemImage: "trash", role: .destructive) { isDeleting = true }
                    }
                }
            }
            ToolbarItem(placement: .primaryAction) { Button("New bookmark", systemImage: "plus") { editing = Editing(bookmark: nil) } }
        }
        .sheet(item: $editing) { item in Themed { BookmarkSheet(bookmark: item.bookmark, collection: filter) } }
        .alert(renaming == nil ? "New collection" : "Rename collection", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button(renaming == nil ? "Create" : "Rename") {
                attempt { if let renaming { try library.renameCollection(renaming, to: name) } else { filter = try library.addCollection(name) } }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this collection?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete collection", role: .destructive) { attempt { if let filter { try library.deleteCollection(filter) }; filter = nil } }
        } message: { Text("Its bookmarks stay, outside any collection.") }
        .errorAlert($error)
    }

    private func row(_ bookmark: Bookmark) -> some View {
        Button { if let link = bookmark.link { openURL(link) } } label: {
            HStack(alignment: .top, spacing: 12) {
                FolderBadge(path: bookmark.domain, size: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(bookmark.title).font(.deckle(.body, .medium)).lineLimit(2)
                    if !bookmark.comment.isEmpty { Text(bookmark.comment).font(.deckle(.subheadline)).foregroundStyle(palette.muted).lineLimit(3) }
                    HStack(spacing: 6) {
                        Text(bookmark.domain).lineLimit(1)
                        if filter == nil, let item = collections.first(where: { $0.id == bookmark.collectionID }) {
                            Circle().fill(Color(label: item.color)).frame(width: 7, height: 7)
                            Text(item.name).lineLimit(1)
                        }
                    }
                    .font(.deckle(.footnote)).foregroundStyle(palette.faint)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Edit", systemImage: "pencil") { editing = Editing(bookmark: bookmark) }
            if let link = bookmark.link {
                Button("Copy link", systemImage: "doc.on.doc") { UIPasteboard.general.url = link }
                ShareLink(item: link)
            }
            Button("Delete", systemImage: "trash", role: .destructive) { attempt { try library.deleteBookmark(bookmark.id) } }
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { attempt { try library.deleteBookmark(bookmark.id) } }
            Button("Edit", systemImage: "pencil") { editing = Editing(bookmark: bookmark) }.tint(palette.accent)
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try withAnimation(.snappy) { try work() } } catch { self.error = error.localizedDescription }
    }
}

private struct BookmarkSheet: View {
    let bookmark: Bookmark?
    @State private var url: String
    @State private var title: String
    @State private var comment: String
    @State private var collection: String?
    @State private var error: String?
    @FocusState private var isTyping: Bool
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    init(bookmark: Bookmark?, collection: String?) {
        self.bookmark = bookmark
        _url = State(initialValue: bookmark?.url ?? "")
        _title = State(initialValue: bookmark?.title ?? "")
        _comment = State(initialValue: bookmark?.comment ?? "")
        _collection = State(initialValue: bookmark == nil ? collection : bookmark?.collectionID)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Link", text: $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().focused($isTyping)
                            .accessibilityIdentifier("bookmark-url")
                        if url.isEmpty { PasteButton(payloadType: URL.self) { urls in if let first = urls.first { Task { @MainActor in url = first.absoluteString } } }.labelStyle(.iconOnly) }
                    }
                    TextField("Title (optional)", text: $title)
                    TextField("Why you saved it (optional)", text: $comment, axis: .vertical).lineLimit(2...)
                }
                .listRowBackground(palette.page)
                Section {
                    Picker("Collection", selection: $collection) {
                        Text("None").tag(String?.none)
                        ForEach(library.bookmarks.collections) { Text($0.name).tag(String?.some($0.id)) }
                    }
                }
                .listRowBackground(palette.page)
            }
            .deckleList()
            .navigationTitle(bookmark == nil ? "New bookmark" : "Bookmark")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(Bookmark.normalise(url) == nil) }
            }
            .errorAlert($error)
        }
        .presentationDetents([.medium, .large])
        .onAppear { isTyping = bookmark == nil }
    }

    private func save() {
        do {
            if let bookmark { try library.updateBookmark(bookmark.id, url: url, title: title, comment: comment, collection: collection) }
            else { try library.addBookmark(url: url, title: title, comment: comment, collection: collection) }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
