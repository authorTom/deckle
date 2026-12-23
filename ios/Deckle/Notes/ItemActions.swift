import SwiftUI
import UniformTypeIdentifiers
import DeckleKit

/// What can be done to a note, file or folder from any list or screen. One per
/// screen, so a row that goes away doesn't take its dialog with it.
@MainActor @Observable
final class ItemActions {
    enum Target: Hashable, Identifiable {
        case entry(UUID)
        case folder(String)
        var id: Self { self }
    }

    var renaming: Target?
    var name = ""
    var moving: Target?
    var deletingFolder: String?
    /// The folder something new goes in, while its dialog is up.
    var newFolderIn: String?
    var importingInto: String?
    var sharing: SharedFile?
    var error: String?

    func rename(_ entry: Entry) { name = entry.title; renaming = .entry(entry.id) }
    func rename(folder: String) { name = Paths.name(folder); renaming = .folder(folder) }

    func share(_ entry: Entry, from library: Library) {
        Task {
            do { sharing = SharedFile(url: try await library.export(entry.id)) }
            catch { self.error = error.localizedDescription }
        }
    }

    func attempt(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.localizedDescription }
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

extension View {
    /// Gives a screen its item actions, and the dialogs they need.
    func itemActions(_ actions: ItemActions) -> some View { modifier(ItemActionHost(actions: actions)) }
}

private struct ItemActionHost: ViewModifier {
    @Bindable var actions: ItemActions
    @Environment(Library.self) private var library

    private func shown<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    func body(content: Content) -> some View {
        content
            .environment(actions)
            .alert("Rename", isPresented: shown($actions.renaming), presenting: actions.renaming) { target in
                TextField("Name", text: $actions.name)
                Button("Rename") {
                    actions.attempt {
                        switch target {
                        case .entry(let id): try library.rename(id, to: actions.name)
                        case .folder(let path): try library.renameFolder(path, to: actions.name)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("New folder", isPresented: shown($actions.newFolderIn), presenting: actions.newFolderIn) { parent in
                TextField("Name", text: $actions.name)
                Button("Create") { actions.attempt { try library.createFolder(actions.name, in: parent) } }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Move this folder to the recycle bin?", isPresented: shown($actions.deletingFolder),
                                titleVisibility: .visible, presenting: actions.deletingFolder) { path in
                Button("Move to recycle bin", role: .destructive) { actions.attempt { try library.trashFolder(path) } }
            } message: { path in
                Text("Everything in “\(Paths.name(path))” goes with it. You can restore each file from the bin.")
            }
            .sheet(item: $actions.moving) { target in Themed { MoveSheet(target: target) } }
            .sheet(item: $actions.sharing) { ShareSheet(items: [$0.url]) }
            .fileImporter(isPresented: shown($actions.importingInto), allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
                let folder = actions.importingInto ?? ""
                actions.attempt { _ = try library.importFiles(Import.read(try result.get()), into: folder) }
            }
            .errorAlert($actions.error)
    }
}

/// The menu for one note or file.
struct EntryMenu: View {
    let entry: Entry
    @Environment(ItemActions.self) private var actions
    @Environment(Library.self) private var library

    var body: some View {
        Button("Rename", systemImage: "pencil") { actions.rename(entry) }
        Button("Move to folder…", systemImage: "folder") { actions.moving = .entry(entry.id) }
        Button("Share", systemImage: "square.and.arrow.up") { actions.share(entry, from: library) }
        Button("Move to recycle bin", systemImage: "trash", role: .destructive) { actions.attempt { try library.trash(entry.id) } }
    }
}

/// A note or file in a list, with everything that can be done to it.
struct EntryLink: View {
    let entry: Entry
    var showsFolder = false
    var snippet = ""
    @Environment(\.open) private var open
    @Environment(\.palette) private var palette
    @Environment(ItemActions.self) private var actions
    @Environment(Library.self) private var library

    var body: some View {
        Button { open(.entry(entry.id)) } label: { EntryRow(entry: entry, showsFolder: showsFolder, snippet: snippet) }
            .buttonStyle(.plain)
            .listRowBackground(palette.page)
            .contextMenu { EntryMenu(entry: entry) }
            .swipeActions(edge: .trailing) {
                Button("Delete", systemImage: "trash", role: .destructive) { actions.attempt { try library.trash(entry.id) } }
                Button("Move", systemImage: "folder") { actions.moving = .entry(entry.id) }.tint(palette.accent)
            }
    }
}

struct FolderLink: View {
    let folder: FolderNode
    @Environment(\.open) private var open
    @Environment(\.palette) private var palette
    @Environment(ItemActions.self) private var actions

    var body: some View {
        Button { open(.folder(folder.path)) } label: {
            HStack(spacing: 12) {
                FolderBadge(path: folder.path)
                Text(folder.name).font(.deckle(.body, .medium)).lineLimit(1)
                Spacer(minLength: 0)
                Text("\(folder.allFiles.count)").font(.deckle(.subheadline)).foregroundStyle(palette.faint)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(palette.faint)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(palette.page)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 42 }
        .contextMenu {
            Button("Rename", systemImage: "pencil") { actions.rename(folder: folder.path) }
            Button("Move to folder…", systemImage: "folder") { actions.moving = .folder(folder.path) }
            Button("Move to recycle bin", systemImage: "trash", role: .destructive) { actions.deletingFolder = folder.path }
        }
        .swipeActions(edge: .trailing) {
            // Not a destructive role: that would take the row away before the question is answered.
            Button("Delete", systemImage: "trash") { actions.deletingFolder = folder.path }.tint(palette.danger)
            Button("Move", systemImage: "folder") { actions.moving = .folder(folder.path) }.tint(palette.accent)
        }
    }
}

/// The plus button: everything that can be made in a folder.
struct NewMenu: View {
    let folder: String
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(ItemActions.self) private var actions
    @Environment(\.open) private var open

    var body: some View {
        Menu {
            Button("New note", systemImage: "square.and.pencil", action: newNote)
            Button("New folder", systemImage: "folder.badge.plus") { actions.name = ""; actions.newFolderIn = folder }
            Button("Import files, folders or ZIPs", systemImage: "square.and.arrow.down") { actions.importingInto = folder }
        } label: {
            Label("New", systemImage: "plus")
        }
        .accessibilityIdentifier("new")
    }

    private func newNote() {
        actions.attempt {
            let note = try library.createNote(in: folder)
            model.startEditing = note.id
            open(.entry(note.id))
        }
    }
}

struct MoveSheet: View {
    let target: ItemActions.Target
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var isNaming = false
    @State private var name = ""
    @State private var error: String?

    private var current: String {
        switch target {
        case .entry(let id): return library.entry(id)?.folder ?? ""
        case .folder(let path): return Paths.folder(path)
        }
    }

    private var choices: [String] {
        library.folders.filter { path in
            if case .folder(let moving) = target, path == moving || Paths.isInside(path, moving) { return false }
            return search.isEmpty || path.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty { row("", name: library.name, depth: 0) }
                ForEach(choices, id: \.self) { path in
                    row(path, name: search.isEmpty ? Paths.name(path) : path, depth: search.isEmpty ? Paths.ancestors(path).count : 0)
                }
            }
            .deckleList()
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a folder")
            .navigationTitle("Move to")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("New folder", systemImage: "folder.badge.plus") { name = ""; isNaming = true } }
            }
            .alert("New folder", isPresented: $isNaming) {
                TextField("Name", text: $name)
                Button("Create and move") {
                    do { move(to: try library.createFolder(name)) } catch { self.error = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            }
            .errorAlert($error)
        }
    }

    private func row(_ path: String, name: String, depth: Int) -> some View {
        Button { move(to: path) } label: {
            HStack(spacing: 12) {
                FolderBadge(path: path.isEmpty ? name : path, size: 26)
                Text(name).font(.deckle(.body, .medium))
                Spacer()
                if path == current { Text("Here now").font(.deckle(.footnote)).foregroundStyle(palette.faint) }
            }
            .padding(.leading, CGFloat(depth) * 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(path == current)
        .listRowBackground(palette.page)
    }

    private func move(to folder: String) {
        do {
            switch target {
            case .entry(let id): try library.move(id, toFolder: folder)
            case .folder(let path): try library.moveFolder(path, into: folder)
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// The system share sheet.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
