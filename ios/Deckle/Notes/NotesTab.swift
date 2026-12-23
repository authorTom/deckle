import SwiftUI
import DeckleKit

/// Notes: one stack on a phone, a sidebar and a sheet of paper on an iPad.
struct NotesTab: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.palette) private var palette
    @State private var folders: [Route] = []
    /// What the sidebar opened, and where its links have led since.
    @State private var selected: Route?
    @State private var path: [Route] = []

    var body: some View {
        Group {
            if width == .regular { split } else {
                NavigationStack(path: $path) {
                    NotesHome().navigationDestination(for: Route.self) { RouteView(route: $0) }
                }
                .environment(\.open, OpenRoute { path.append($0) })
            }
        }
        .onChange(of: model.opening, initial: true) {
            guard let route = model.opening, model.tab == .notes else { return }
            if width == .regular { select(route) } else { path = [route] }
            model.opening = nil
        }
        // Turning a big phone, or sharing the screen on an iPad, keeps the place.
        .onChange(of: width) {
            if width == .regular {
                selected = path.first
                path = Array(path.dropFirst())
            } else {
                path = [selected].compactMap { $0 } + path
                selected = nil
            }
        }
    }

    private func select(_ route: Route) {
        path = []
        selected = route
    }

    private var split: some View {
        NavigationSplitView {
            NavigationStack(path: $folders) {
                NotesHome().navigationDestination(for: Route.self) { RouteView(route: $0) }
            }
            .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 420)
            .environment(\.open, OpenRoute { route in
                if case .folder = route { folders.append(route) } else { select(route) }
            })
        } detail: {
            NavigationStack(path: $path) {
                Group {
                    if let selected {
                        RouteView(route: selected).id(selected)
                    } else {
                        EmptyState(symbol: "doc.text", title: "Nothing open", message: "Choose a note from the list, or start a new one.")
                            .frame(maxHeight: .infinity)
                            .background(palette.desk.ignoresSafeArea())
                    }
                }
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
            }
            .environment(\.open, OpenRoute { path.append($0) })
        }
    }
}

struct NotesHome: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open
    @State private var actions = ItemActions()
    @State private var showsSettings = false

    private var recent: [Entry] {
        Array(library.notes.filter { !$0.path.contains("/Briefs/") }.sorted { $0.updatedAt > $1.updatedAt }.prefix(4))
    }

    var body: some View {
        List {
            SyncBanner()
            Section {
                today
                if !library.projects.isEmpty {
                    shortcut("Projects", symbol: "square.grid.2x2", count: library.projects.count) { open(.projects) }
                }
            }
            if !recent.isEmpty {
                Section { ForEach(recent) { EntryLink(entry: $0, showsFolder: true) } } header: { SectionLabel("Recent") }
            }
            Section {
                ForEach(library.root.folders) { FolderLink(folder: $0) }
                ForEach(library.root.files) { EntryLink(entry: $0) }
                if library.root.folders.isEmpty && library.root.files.isEmpty {
                    Text(library.lastSync == nil ? "Fetching your library…" : "Nothing here yet. Tap + to write your first note.")
                        .foregroundStyle(palette.muted)
                        .listRowBackground(palette.page)
                }
            } header: { SectionLabel("Library") }
            Section {
                shortcut("Recycle bin", symbol: "trash", count: library.trash.count) { open(.bin) }
            }
        }
        .deckleList()
        .refreshable { await model.sync() }
        .navigationTitle(library.name.isEmpty ? "Notes" : library.name)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
            ToolbarItem(placement: .primaryAction) { NewMenu(folder: "") }
        }
        .itemActions(actions)
        .sheet(isPresented: $showsSettings) { Themed { SettingsView() } }
    }

    private var today: some View {
        Button {
            actions.attempt {
                let isNew = library.entry(at: "Journal/\(Days.today()).md") == nil
                let note = try library.dailyNote()
                if isNew { model.startEditing = note.id }
                open(.entry(note.id))
            }
        } label: {
            HStack(spacing: 14) {
                VStack(spacing: -2) {
                    Text(Date(), format: .dateTime.month(.abbreviated)).font(.deckle(.caption2, .semibold)).textCase(.uppercase).opacity(0.75)
                    Text(Date(), format: .dateTime.day()).font(.deckle(.title2, .semibold))
                }
                .foregroundStyle(palette.onFill)
                .frame(width: 54, height: 54)
                .background(palette.fill, in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Today's note").font(.deckle(.headline, .semibold))
                    Text(Date(), format: .dateTime.weekday(.wide).day().month(.wide)).font(.deckle(.subheadline)).foregroundStyle(palette.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(palette.page)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 68 }
        .accessibilityIdentifier("today")
    }

    private func shortcut(_ title: String, symbol: String, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(palette.accent).frame(width: 30, height: 30)
                Text(title).font(.deckle(.body, .medium))
                Spacer()
                if count > 0 { Text("\(count)").font(.deckle(.subheadline)).foregroundStyle(palette.faint) }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(palette.faint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(palette.page)
    }
}

/// Shows only when there is something to know: no connection, changes waiting,
/// a password to give, or something a sync had to decide.
struct SyncBanner: View {
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open
    @State private var isSigningIn = false

    private var waiting: String {
        library.pendingChanges == 0 ? "" : library.pendingChanges == 1 ? " 1 change is waiting to sync." : " \(library.pendingChanges) changes are waiting to sync."
    }

    var body: some View {
        switch library.status {
        case .offline:
            row("wifi.slash", "Working offline.\(waiting)", palette.muted)
        case .needsPassword(let message):
            Button { isSigningIn = true } label: { row("lock", message + waiting, palette.danger) }
                .buttonStyle(.plain)
                .listRowBackground(palette.page)
                .sheet(isPresented: $isSigningIn) { Themed { PasswordSheet() } }
        case .idle, .syncing:
            EmptyView()
        }
        ForEach(library.notices) { notice in
            HStack(alignment: .top) {
                row("arrow.triangle.branch", notice.message, palette.text)
                Spacer()
                Button("Dismiss", systemImage: "xmark") { library.dismiss(notice) }
                    .labelStyle(.iconOnly).font(.footnote).foregroundStyle(palette.faint).buttonStyle(.borderless)
            }
            .listRowBackground(palette.page)
            .contentShape(Rectangle())
            .onTapGesture { if let id = notice.entry { open(.entry(id)) } }
        }
    }

    private func row(_ symbol: String, _ text: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.deckle(.subheadline, .medium))
            .foregroundStyle(color)
            .listRowBackground(palette.page)
    }
}

struct FolderView: View {
    let path: String
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @AppStorage("sort") private var sort = "name"
    @State private var actions = ItemActions()

    var body: some View {
        let node = library.root.folder(path)
        List {
            if let node, node.path == path {
                if !node.folders.isEmpty { Section { ForEach(node.folders) { FolderLink(folder: $0) } } }
                if !node.files.isEmpty { Section { ForEach(sorted(node.files)) { EntryLink(entry: $0) } } }
            }
        }
        .deckleList()
        .overlay {
            if node == nil || node?.path != path {
                EmptyState(symbol: "folder.badge.questionmark", title: "This folder has gone", message: "It was moved, renamed or deleted.")
            } else if node!.folders.isEmpty && node!.files.isEmpty {
                EmptyState(symbol: "folder", title: "Nothing in here yet", message: "Tap + to write a note or bring in files.")
            }
        }
        .refreshable { await model.sync() }
        .navigationTitle(Paths.name(path))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort by", selection: $sort) {
                        Text("Name").tag("name")
                        Text("Last changed").tag("date")
                    }
                }
                NewMenu(folder: path)
            }
        }
        .itemActions(actions)
    }

    private func sorted(_ files: [Entry]) -> [Entry] {
        sort == "date" ? files.sorted { $0.updatedAt > $1.updatedAt } : files
    }
}

struct BinView: View {
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open
    @State private var isEmptying = false
    @State private var erasing: TrashItem?
    @State private var error: String?

    var body: some View {
        List(library.trash) { item in
            HStack(spacing: 12) {
                FileIcon(path: item.originalPath)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.deckle(.body, .medium)).lineLimit(2)
                    Text(detail(item)).font(.deckle(.footnote)).foregroundStyle(palette.faint).lineLimit(2)
                }
                Spacer()
                Button("Restore") { attempt { open(.entry(try library.restore(item).id)) } }
                    .font(.deckle(.subheadline, .semibold)).foregroundStyle(palette.accent).buttonStyle(.borderless)
            }
            .listRowBackground(palette.page)
            .swipeActions { Button("Delete forever", systemImage: "trash") { erasing = item }.tint(palette.danger) }
        }
        .deckleList()
        .overlay {
            if library.trash.isEmpty { EmptyState(symbol: "trash", title: "The bin is empty", message: "Deleted notes and files wait here until you empty it.") }
        }
        .navigationTitle("Recycle bin")
        .toolbar {
            if !library.trash.isEmpty { Button("Empty") { isEmptying = true } }
        }
        .confirmationDialog("Delete everything in the bin?", isPresented: $isEmptying, titleVisibility: .visible) {
            Button("Delete forever", role: .destructive) { attempt { try library.erase(library.trash) } }
        } message: { Text("This can't be undone.") }
        .confirmationDialog("Delete this forever?", isPresented: Binding(get: { erasing != nil }, set: { if !$0 { erasing = nil } }),
                            titleVisibility: .visible, presenting: erasing) { item in
            Button("Delete “\(item.title)”", role: .destructive) { attempt { try library.erase([item]) } }
        } message: { _ in Text("This can't be undone.") }
        .errorAlert($error)
    }

    private func detail(_ item: TrashItem) -> String {
        let folder = Paths.folder(item.originalPath)
        let what = (item.wasReplaced ? "Replaced" : "Deleted") + (item.by.map { " by \($0)" } ?? "") + " " + item.deleted.ago
        return folder.isEmpty ? what : "\(what) · from \(folder)"
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.localizedDescription }
    }
}
