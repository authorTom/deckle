import Foundation

/// Everything the app remembers between launches, except file contents.
struct LibraryState: Codable {
    var entries: [UUID: Entry] = [:]
    var folders: Set<String> = []
    var operations: [Operation] = []
    var trash: [TrashItem] = []
    /// What was at each binned path, so restoring works offline.
    var trashed: [String: Entry] = [:]
    var documents: [Document: DocumentState] = [:]
    /// Versions of the read-only files in `.deckle` and the bin's index.
    var seen: [String: Int64] = [:]
    var notices: [SyncNotice] = []
    var projectsFolder = "Projects"
    var libraryName = "My Notes"
    var lastSync: Date?

    struct DocumentState: Codable {
        var remote: Int64?
        var isDirty = false
    }
}

/// The app's private copy of one server's library.
///
///     state.json          what is where, and what is waiting to be sent
///     content/<id>        a file's contents
///     base/<id>           the version a changed note started from
///     data/<name>         .deckle's files, and `<name>.base` beside an edited one
///
/// Contents are named by id, so renaming or moving something never touches them.
struct Storage {
    let root: URL

    init(root: URL) throws {
        self.root = root
        for folder in ["content", "base", "data"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
    }

    enum Area: String { case content, base, data }

    func url(_ area: Area, _ name: String) -> URL {
        root.appendingPathComponent(area.rawValue).appendingPathComponent(name)
    }

    func read(_ area: Area, _ name: String) -> Data? { try? Data(contentsOf: url(area, name)) }
    func write(_ area: Area, _ name: String, _ data: Data) throws { try data.write(to: url(area, name), options: .atomic) }
    func remove(_ area: Area, _ name: String) { try? FileManager.default.removeItem(at: url(area, name)) }

    func loadState() -> LibraryState {
        let file = root.appendingPathComponent("state.json")
        guard let data = try? Data(contentsOf: file) else { return LibraryState() }
        if let state = try? JSONDecoder().decode(LibraryState.self, from: data) { return state }
        // Never start again over the top of something that may hold unsent work.
        try? FileManager.default.moveItem(at: file, to: root.appendingPathComponent("state.unreadable-\(Date().milliseconds).json"))
        return LibraryState()
    }

    func save(_ state: LibraryState) throws {
        try JSONEncoder().encode(state).write(to: root.appendingPathComponent("state.json"), options: .atomic)
    }

    /// Removes contents nothing refers to any more.
    func sweep(keeping ids: Set<String>) {
        for area in [Area.content, .base] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(area.rawValue).path)) ?? []
            for name in names where !ids.contains(name) { remove(area, name) }
        }
    }
}
