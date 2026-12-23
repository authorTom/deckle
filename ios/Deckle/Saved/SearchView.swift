import SwiftUI
import DeckleKit

/// Finds anything in the library, with or without a connection.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @State private var actions = ItemActions()
    @State private var query = ""
    @State private var found = Found()
    @State private var isSearching = false

    private struct Found {
        var query = ""
        var files: [Library.SearchHit] = []
        var tasks: [TaskItem] = []
        var bookmarks: [Bookmark] = []
        var isEmpty: Bool { files.isEmpty && tasks.isEmpty && bookmarks.isEmpty }
    }

    var body: some View {
        List {
            if query.isEmpty {
                Section {
                    ForEach(library.files.sorted { $0.updatedAt > $1.updatedAt }.prefix(12)) { EntryLink(entry: $0, showsFolder: true) }
                } header: { SectionLabel("Lately changed") }
            } else {
                if !found.files.isEmpty {
                    Section { ForEach(found.files.prefix(60)) { EntryLink(entry: $0.entry, showsFolder: true, snippet: $0.snippet) } }
                        header: { SectionLabel("Notes and files", count: found.files.count) }
                }
                if !found.tasks.isEmpty {
                    Section {
                        ForEach(found.tasks.prefix(20)) { task in
                            TaskRow(task: task) { actions.attempt { try library.toggleTask(task) } }.listRowBackground(palette.page)
                        }
                    } header: { SectionLabel("Tasks", count: found.tasks.count) }
                }
                if !found.bookmarks.isEmpty {
                    Section {
                        ForEach(found.bookmarks.prefix(20)) { item in
                            Button { if let link = item.link { openURL(link) } } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.deckle(.body, .medium)).lineLimit(2)
                                    Text(item.domain).font(.deckle(.footnote)).foregroundStyle(palette.faint)
                                }
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(palette.page)
                        }
                    } header: { SectionLabel("Saved", count: found.bookmarks.count) }
                }
            }
        }
        .deckleList()
        .overlay {
            if !query.isEmpty, found.query == query, found.isEmpty {
                EmptyState(symbol: "magnifyingglass", title: "Nothing found", message: "Every word has to appear. Try fewer.")
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, isPresented: $isSearching, placement: .navigationBarDrawer(displayMode: .always), prompt: "Notes, files, tasks and links")
        .autocorrectionDisabled()
        .task(id: query) {
            // A pause between letters, so typing stays smooth in a big library.
            try? await Task.sleep(for: .seconds(0.15))
            guard !Task.isCancelled else { return }
            let words = query.lowercased().split(whereSeparator: \.isWhitespace)
            func matches(_ text: String) -> Bool { let text = text.lowercased(); return !words.isEmpty && words.allSatisfy { text.contains($0) } }
            found = Found(query: query, files: library.search(query), tasks: library.planner.open.filter { matches($0.title) },
                          bookmarks: library.bookmarks.all.filter { matches("\($0.title) \($0.url) \($0.comment)") })
        }
        .itemActions(actions)
    }
}
