import Foundation
import Observation

/// A Deckle library on this device.
///
/// Every change is made here first and shows at once, connected or not; `sync()`
/// (in Library+Sync.swift) carries it to the server and brings back what changed
/// there. Screens read this and never talk to the server themselves.
@MainActor @Observable
public final class Library {
    public enum SyncStatus: Equatable, Sendable {
        case idle
        case syncing
        case offline(String)
        case needsPassword(String)
    }

    // MARK: What screens show

    public internal(set) var root = FolderNode(path: "", folders: [], files: [])
    public internal(set) var planner = Planner(Planner.empty)
    public internal(set) var bookmarks = Bookmarks(Bookmarks.empty)
    public internal(set) var review = ReviewState(ReviewState.empty)
    public internal(set) var activity: [ActivityEvent] = []
    public internal(set) var projects: [Project] = []
    public internal(set) var briefs: [Brief] = []
    public internal(set) var runs = AgentRuns(nil)
    public internal(set) var status: SyncStatus = .idle
    /// Changes when a file's contents do, so an open screen knows to read again.
    public internal(set) var contentVersion: [UUID: Int] = [:]

    public var name: String { state.libraryName }
    public var trash: [TrashItem] { state.trash.sorted { $0.deletedAt > $1.deletedAt } }
    public var notices: [SyncNotice] { state.notices }
    public var lastSync: Date? { state.lastSync }
    public var projectsFolder: String { state.projectsFolder }

    public var pendingChanges: Int {
        state.operations.count + state.entries.values.filter(\.isDirty).count
            + state.documents.values.filter(\.isDirty).count
    }

    // MARK: Internals

    public let remote: LibraryRemote
    /// Files other than notes are kept for offline use up to this size. Notes always are.
    public var offlineFileLimit: Int
    let storage: Storage
    var state: LibraryState
    var documents: [Document: JSONValue] = [:]
    var byPath: [String: UUID] = [:]
    /// Counts local changes, so a sync can tell when one happened under it.
    var changes = 0
    /// The same per file, to know whether what was uploaded is still the latest.
    var revisions: [UUID: Int] = [:]
    var lastSnapshot: [UUID: Date] = [:]
    var running: Task<Void, Never>?
    var again = false
    /// Called after a local change, so the app can sync soon.
    @ObservationIgnored public var onChange: () -> Void = {}

    public init(remote: LibraryRemote, folder: URL, offlineFileLimit: Int = 20_000_000) throws {
        self.remote = remote
        self.offlineFileLimit = offlineFileLimit
        storage = try Storage(root: folder)
        state = storage.loadState()
        storage.sweep(keeping: Set((Array(state.entries.values) + Array(state.trashed.values)).map(\.id.uuidString)))
        for doc in Document.allCases {
            documents[doc] = storage.read(.data, doc.file).flatMap(JSONValue.parse) ?? doc.empty
        }
        publishFiles()
        publishDocuments()
        publishLogs()
    }

    // MARK: Looking things up

    public func entry(_ id: UUID) -> Entry? { state.entries[id] }
    public func entry(at path: String) -> Entry? { byPath[path].flatMap { state.entries[$0] } }
    public var files: [Entry] { Array(state.entries.values) }
    public var notes: [Entry] { state.entries.values.filter(\.isNote) }
    public var folders: [String] { state.folders.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    public func hasFolder(_ path: String) -> Bool { path.isEmpty || state.folders.contains(path) }
    public var resolver: Wikilinks.Resolver { Wikilinks.Resolver(paths: byPath.keys.sorted()) }

    /// A note's text, if it is on this device.
    public func text(_ id: UUID) -> String? {
        guard let entry = state.entries[id], entry.isOnDevice else { return nil }
        return storage.read(.content, id.uuidString).map { String(decoding: $0, as: UTF8.self) }
    }

    /// A file's contents, fetched from the server if they aren't here yet.
    public func contents(_ id: UUID) async throws -> Data {
        guard let entry = state.entries[id] else { throw RemoteError.notFound }
        if entry.isCurrent, let data = storage.read(.content, id.uuidString) { return data }
        do {
            try await download(id)
            try? storage.save(state)
        } catch where entry.isOnDevice {
            // An older copy beats nothing when the server can't be reached.
        }
        guard let data = storage.read(.content, id.uuidString) else { throw RemoteError.notFound }
        return data
    }

    /// A copy under the file's own name, for previewing and sharing.
    public func export(_ id: UUID) async throws -> URL {
        let data = try await contents(id)
        guard let entry = state.entries[id] else { throw RemoteError.notFound }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Deckle/\(id.uuidString)")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(entry.name)
        try data.write(to: url)
        return url
    }

    public struct Backlink: Identifiable, Sendable {
        public var id: UUID { entry.id }
        public let entry: Entry
        public let context: String
    }

    /// The notes that link to a file, with the line each link is on.
    public func backlinks(to id: UUID) -> [Backlink] {
        guard let path = state.entries[id]?.path else { return [] }
        let resolver = self.resolver
        return notes.filter { $0.id != id }.sorted { $0.title < $1.title }.compactMap { note in
            guard let text = text(note.id),
                  let link = Wikilinks.links(in: text).first(where: { resolver.path(for: $0.target, from: note.path) == path })
            else { return nil }
            let line = text[text.lineRange(for: link.range)].trimmingCharacters(in: .whitespacesAndNewlines)
            return Backlink(entry: note, context: String(line.prefix(140)))
        }
    }

    public struct SearchHit: Identifiable, Sendable {
        public var id: UUID { entry.id }
        public let entry: Entry
        public let snippet: String
    }

    /// Notes by title and text, other files by name. Works offline. Every word
    /// has to appear somewhere; a match in the title counts for most.
    public func search(_ query: String) -> [SearchHit] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        if words.isEmpty { return [] }
        var hits: [(SearchHit, Double)] = []
        for entry in state.entries.values {
            let title = entry.title.lowercased(), path = entry.path.lowercased()
            let body = entry.isNote ? (text(entry.id) ?? "") : ""
            var score = 0.0
            var snippet = ""
            var missing = false
            for word in words {
                var found = false
                if title.contains(word) { score += title.hasPrefix(word) ? 12 : 8; found = true }
                else if path.contains(word) { score += 3; found = true }
                if let range = body.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
                    score += 2
                    found = true
                    if snippet.isEmpty { snippet = Self.snippet(body, around: range) }
                }
                if !found { missing = true; break }
            }
            if !missing { hits.append((SearchHit(entry: entry, snippet: snippet), score)) }
        }
        return hits.sorted { ($0.1, $0.0.entry.updatedAt) > ($1.1, $1.0.entry.updatedAt) }.map(\.0)
    }

    private static func snippet(_ text: String, around range: Range<String.Index>) -> String {
        var start = text.index(range.lowerBound, offsetBy: -30, limitedBy: text.startIndex) ?? text.startIndex
        // From the start of a word.
        if start > text.startIndex, let space = text[start..<range.lowerBound].firstIndex(where: \.isWhitespace) { start = text.index(after: space) }
        let end = text.index(range.upperBound, offsetBy: 90, limitedBy: text.endIndex) ?? text.endIndex
        let words = plain(String(text[start..<end])).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (start > text.startIndex ? "…" : "") + words + (end < text.endIndex ? "…" : "")
    }

    /// A piece of Markdown without its marks. It may be cut off in the middle of a link.
    static func plain(_ text: String) -> String {
        [("!?\\[([^\\[\\]\n]*)\\]\\([^)\n]*(\\)|$)", "$1"),
         ("\\[\\[(?:[^\\]|\n]*\\|)?([^\\]\n]*)(\\]\\]|$)", "$1"),
         ("(?m)^\\s*(#{1,6}|>|[-*+]( \\[[ xX]\\])?) +", ""),
         ("!\\[|\\*\\*|~~|`", "")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
    }

    // MARK: Writing notes

    /// Something already uses the path — here, or as a folder.
    func isTaken(_ path: String) -> Bool { byPath[path] != nil || state.folders.contains(path) }

    @discardableResult
    public func createNote(in folder: String = "", title: String = "Untitled", text: String = "") throws -> Entry {
        try create(at: Paths.join(folder, Paths.clean(title, or: "Untitled") + ".md"), Data(text.utf8))
    }

    /// Adds a file under the first free name. Nothing is ever replaced.
    @discardableResult
    func create(at path: String, _ data: Data, base: Data? = nil) throws -> Entry {
        let path = Paths.unique(path, taken: isTaken)
        let entry = Entry(id: UUID(), path: path, updatedAt: Date(), size: Paths.isNote(path) ? nil : data.count,
                          remote: nil, cached: nil, isDirty: true)
        try storage.write(.content, entry.id.uuidString, data)
        if let base { try storage.write(.base, entry.id.uuidString, base) }
        ensureFolder(Paths.folder(path))
        state.entries[entry.id] = entry
        try changed()
        return entry
    }

    /// Saves what the person typed. Cheap to call often.
    public func save(_ id: UUID, text: String) throws {
        guard let entry = state.entries[id] else { throw RemoteError.notFound }
        guard self.text(id) != text else { return }
        if !entry.isDirty, entry.cached != nil, let before = storage.read(.content, id.uuidString) {
            try storage.write(.base, id.uuidString, before)
        }
        try storage.write(.content, id.uuidString, Data(text.utf8))
        revisions[id, default: 0] += 1
        let wasDirty = entry.isDirty
        state.entries[id]!.isDirty = true
        // The version being edited, which may be older than the newest one on the server.
        if !wasDirty { state.entries[id]!.remote = entry.cached ?? entry.remote }
        state.entries[id]!.updatedAt = Date()
        contentVersion[id, default: 0] += 1
        // The list only needs redrawing, and the state writing out, the first time.
        if wasDirty {
            changes += 1
            onChange()
        } else {
            try changed()
        }
    }

    /// Today's note, `Journal/YYYY-MM-DD.md`, made if there isn't one.
    public func dailyNote(_ date: Date = Date()) throws -> Entry {
        let path = "Journal/\(Days.string(date)).md"
        if let entry = entry(at: path) { return entry }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "EEEE, d MMMM y"
        // The heading alone is what every device starts from, so two made
        // apart on the same day can be merged into one.
        let start = Data("# \(f.string(from: date))\n\n".utf8)
        return try create(at: path, start, base: start)
    }

    /// Files a photo or document beside a note and returns the Markdown that shows it.
    public func attach(_ data: Data, name: String, to note: UUID) throws -> String {
        guard let path = state.entries[note]?.path else { throw RemoteError.notFound }
        let file = try create(at: Paths.join(Paths.attachments(for: path), Paths.attachmentName(name)), data)
        let source = Paths.source(for: file.path, from: path)
        return Self.isImage(file.path) ? "![\(Paths.split(file.name).stem)](\(source))" : "[\(file.name)](\(source))"
    }

    public static func isImage(_ path: String) -> Bool {
        ["png", "jpg", "jpeg", "gif", "webp", "heic", "avif", "bmp", "svg", "tiff"].contains(Paths.ext(path))
    }

    /// Brings files in, keeping their folders and never replacing anything.
    @discardableResult
    public func importFiles(_ files: [ImportFile], into folder: String) throws -> [Entry] {
        try files.compactMap { file in
            let parts = file.path.split(separator: "/").map { Paths.clean(String($0), or: "") }.filter { !$0.isEmpty }
            guard !parts.isEmpty else { return nil }
            return try create(at: Paths.join(folder, parts.joined(separator: "/")), file.data)
        }
    }

    // MARK: Organising

    /// Renames a note, or a file, which keeps its extension unless a new one is typed.
    public func rename(_ id: UUID, to name: String) throws {
        guard let entry = state.entries[id] else { throw RemoteError.notFound }
        let ext = Paths.split(entry.name).ext
        var clean = Paths.clean(name, or: entry.title)
        if entry.isNote { clean = Paths.isNote(clean) ? clean : clean + ".md" }
        else if Paths.split(clean).ext.isEmpty { clean += ext }
        try move(entry, to: Paths.join(entry.folder, clean))
    }

    public func move(_ id: UUID, toFolder folder: String) throws {
        guard let entry = state.entries[id] else { throw RemoteError.notFound }
        ensureFolder(folder)
        try move(entry, to: Paths.join(folder, entry.name))
    }

    private func move(_ entry: Entry, to wanted: String) throws {
        if wanted == entry.path { return }
        let path = Paths.unique(wanted) { $0 != entry.path && isTaken($0) }
        if path == entry.path { return }
        state.entries[entry.id]!.path = path
        if entry.remote != nil { state.operations.append(.move(from: entry.path, to: path, isFolder: false)) }
        try changed()
    }

    @discardableResult
    public func createFolder(_ name: String, in parent: String = "") throws -> String {
        let path = Paths.unique(Paths.join(parent, Paths.clean(name, or: "New folder")), isFolder: true, taken: isTaken)
        ensureFolder(path)
        try changed()
        return path
    }

    func ensureFolder(_ path: String) {
        for folder in Paths.ancestors(path + "/x") where !state.folders.contains(folder) {
            state.folders.insert(folder)
            state.operations.append(.makeFolder(folder))
        }
    }

    public func renameFolder(_ path: String, to name: String) throws {
        try moveFolder(path, to: Paths.join(Paths.folder(path), Paths.clean(name, or: Paths.name(path))))
    }

    public func moveFolder(_ path: String, into parent: String) throws {
        guard parent != path, !Paths.isInside(parent, path) else { return }
        ensureFolder(parent)
        try moveFolder(path, to: Paths.join(parent, Paths.name(path)))
    }

    private func moveFolder(_ path: String, to wanted: String) throws {
        if wanted == path { return }
        let target = Paths.unique(wanted, isFolder: true) { $0 != path && isTaken($0) }
        if target == path { return }
        rebase(from: path, to: target)
        state.operations.append(.move(from: path, to: target, isFolder: true))
        try changed()
    }

    /// Moves everything recorded under a path to another.
    func rebase(from: String, to: String) {
        state.folders = Set(state.folders.map { Paths.rebase($0, from: from, to: to) })
        for (id, entry) in state.entries where entry.path == from || Paths.isInside(entry.path, from) {
            state.entries[id]!.path = Paths.rebase(entry.path, from: from, to: to)
        }
    }

    // MARK: Recycle bin

    public func trash(_ id: UUID) throws {
        guard let entry = state.entries[id] else { return }
        bin(entry)
        try changed()
    }

    /// Everything in it goes to the bin, then the folder goes.
    public func trashFolder(_ path: String) throws {
        for entry in state.entries.values where Paths.isInside(entry.path, path) { bin(entry) }
        state.folders = state.folders.filter { $0 != path && !Paths.isInside($0, path) }
        state.operations.append(.removeFolder(path))
        try changed()
    }

    private func bin(_ entry: Entry) {
        let taken = Set(state.trash.map(\.trashName))
        let item = TrashItem(trashName: Paths.unique(entry.name) { taken.contains($0) || $0 == "index.json" },
                             originalPath: entry.path, title: entry.title, deletedAt: Date().milliseconds,
                             kind: entry.isNote ? nil : "file")
        state.operations.append(.trash(item, upload: entry.isDirty ? entry.id : nil, expecting: entry.remote))
        state.trash.append(item)
        state.trashed[item.trashName] = entry
        state.entries[entry.id] = nil
        storage.remove(.base, entry.id.uuidString)
    }

    @discardableResult
    public func restore(_ item: TrashItem) throws -> Entry {
        let path = Paths.unique(item.originalPath, taken: isTaken)
        var entry = state.trashed[item.trashName]
            ?? Entry(id: UUID(), path: path, updatedAt: item.deleted, size: nil, remote: Entry.unknown, cached: nil)
        entry.path = path
        // On the server, but at a version we'll only learn on the next sync.
        entry.remote = Entry.unknown
        entry.cached = entry.isOnDevice ? Entry.unknown : nil
        entry.isDirty = false
        ensureFolder(entry.folder)
        state.entries[entry.id] = entry
        state.operations.append(.restore(trashName: item.trashName, to: path))
        forget([item.trashName])
        try changed()
        return entry
    }

    public func erase(_ items: [TrashItem]) throws {
        if items.isEmpty { return }
        let names = items.map(\.trashName)
        state.operations.append(.erase(names))
        forget(names)
        try changed()
    }

    func forget(_ names: [String]) {
        state.trash.removeAll { names.contains($0.trashName) }
        for name in names { state.trashed[name] = nil }
    }

    // MARK: Tasks and bookmarks

    func edit(_ doc: Document, _ change: (inout JSONValue) -> Void) throws {
        let before = documents[doc]!
        var json = before
        change(&json)
        if json == before { return }
        if state.documents[doc]?.isDirty != true {
            try storage.write(.data, doc.file + ".base", before.data())
            state.documents[doc, default: .init()].isDirty = true
        }
        documents[doc] = json
        try storage.write(.data, doc.file, json.data())
        publishDocuments()
        changes += 1
        try storage.save(state)
        onChange()
    }

    @discardableResult
    public func addTask(_ draft: TaskDraft) throws -> String {
        let id = newID("t")
        try edit(.tasks) { json in
            var task: JSONValue = .object(["id": .string(id), "completedAt": .null, "createdAt": .milliseconds(Date())])
            task.apply(draft)
            json.append(task, to: "tasks")
        }
        return id
    }

    public func updateTask(_ id: String, _ draft: TaskDraft) throws {
        try edit(.tasks) { $0.update("tasks", id: id) { $0.apply(draft) } }
    }

    /// Completes a task, or moves a repeating one on to its next date.
    public func toggleTask(_ task: TaskItem) throws {
        try edit(.tasks) { $0.update("tasks", id: task.id) { json in
            if task.completedAt != nil { json["completedAt"] = .null }
            else if let repeats = task.recurrence, let due = task.due { json["due"] = .string(Days.next(after: due, repeats)) }
            else { json["completedAt"] = .milliseconds(Date()) }
        } }
    }

    public func setDue(_ id: String, _ due: String?) throws {
        try edit(.tasks) { $0.update("tasks", id: id) { json in
            json["due"] = .optional(due)
            if due == nil { json["recurrence"] = .null }
        } }
    }

    public func trashTask(_ id: String) throws {
        try edit(.tasks) { $0.update("tasks", id: id) { $0["deletedAt"] = .milliseconds(Date()) } }
    }

    public func restoreTask(_ id: String) throws {
        try edit(.tasks) { $0.update("tasks", id: id) { $0["deletedAt"] = .null } }
    }

    public func eraseTasks(_ ids: [String]) throws {
        try edit(.tasks) { $0.remove(from: "tasks") { ids.contains($0["id"]?.string ?? "") } }
    }

    public func clearCompletedTasks() throws {
        try edit(.tasks) { $0.update("tasks") { json in
            if json["completedAt"]?.number != nil, json["deletedAt"]?.number == nil { json["deletedAt"] = .milliseconds(Date()) }
        } }
    }

    public func addComment(_ body: String, to task: String) throws {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return }
        try edit(.tasks) { $0.update("tasks", id: task) {
            $0.append(.object(["id": .string(newID("c")), "body": .string(text), "createdAt": .milliseconds(Date())]), to: "comments")
        } }
    }

    public func updateComment(_ id: String, in task: String, to body: String) throws {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return }
        try edit(.tasks) { $0.update("tasks", id: task) { $0.update("comments", id: id) { $0["body"] = .string(text) } } }
    }

    public func deleteComment(_ id: String, in task: String) throws {
        try edit(.tasks) { $0.update("tasks", id: task) { $0.remove(from: "comments") { $0["id"]?.string == id } } }
    }

    private func addLabel(_ name: String, to list: String, in doc: Document, prefix: String, fallback: String) throws -> String {
        let id = newID(prefix)
        try edit(doc) { json in
            let count = json[list]?.array?.count ?? 0
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            json.append(.object(["id": .string(id), "name": .string(clean.isEmpty ? fallback : clean),
                                 "color": .string(labelPalette[count % labelPalette.count])]), to: list)
        }
        return id
    }

    private func renameLabel(_ id: String, to name: String, in list: String, _ doc: Document) throws {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return }
        try edit(doc) { $0.update(list, id: id) { $0["name"] = .string(clean) } }
    }

    @discardableResult
    public func addTaskProject(_ name: String) throws -> String {
        try addLabel(name, to: "projects", in: .tasks, prefix: "p", fallback: "New project")
    }

    public func renameTaskProject(_ id: String, to name: String) throws { try renameLabel(id, to: name, in: "projects", .tasks) }

    /// Its tasks move back to the Inbox.
    public func deleteTaskProject(_ id: String) throws {
        try edit(.tasks) { json in
            json.remove(from: "projects") { $0["id"]?.string == id }
            json.update("tasks") { if $0["projectId"]?.string == id { $0["projectId"] = .null } }
        }
    }

    public func addBookmark(url: String, title: String, comment: String, collection: String?) throws {
        try edit(.bookmarks) { json in
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            json.append(.object([
                "id": .string(newID("b")), "url": .string(url), "title": .string(name.isEmpty ? Bookmark.domain(url) : name),
                "comment": .string(comment), "collectionId": .optional(collection), "createdAt": .milliseconds(Date()),
            ]), to: "bookmarks")
        }
    }

    public func updateBookmark(_ id: String, url: String, title: String, comment: String, collection: String?) throws {
        try edit(.bookmarks) { $0.update("bookmarks", id: id) { json in
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            json["url"] = .string(url)
            json["title"] = .string(name.isEmpty ? Bookmark.domain(url) : name)
            json["comment"] = .string(comment)
            json["collectionId"] = .optional(collection)
        } }
    }

    public func deleteBookmark(_ id: String) throws {
        try edit(.bookmarks) { $0.remove(from: "bookmarks") { $0["id"]?.string == id } }
    }

    @discardableResult
    public func addCollection(_ name: String) throws -> String {
        try addLabel(name, to: "collections", in: .bookmarks, prefix: "c", fallback: "New collection")
    }

    public func renameCollection(_ id: String, to name: String) throws { try renameLabel(id, to: name, in: "collections", .bookmarks) }

    /// Its bookmarks become unfiled.
    public func deleteCollection(_ id: String) throws {
        try edit(.bookmarks) { json in
            json.remove(from: "collections") { $0["id"]?.string == id }
            json.update("bookmarks") { if $0["collectionId"]?.string == id { $0["collectionId"] = .null } }
        }
    }

    // MARK: Agents

    public var pendingReview: [ActivityEvent] { review.pending(activity) }

    public func setReviewed(_ event: ActivityEvent, _ reviewed: Bool) throws {
        try edit(.review) { ReviewState.set(event, reviewed: reviewed, in: &$0, events: activity) }
    }

    public func reviewAll() throws { try edit(.review) { ReviewState.setAll(in: &$0, events: activity) } }

    public func perform(_ action: BriefAction, on brief: Brief) throws {
        let now = Date()
        // Shown straight away; the server's copy is changed, not overwritten, when it syncs.
        if let entry = entry(at: brief.briefPath), let text = text(entry.id),
           let outcome = action.outcome(for: text, today: Days.string(now)) {
            try overlay(entry.id, outcome.text)
            let line = RunLog.line(outcome.line, at: now)
            if let run = self.entry(at: brief.runPath), let log = self.text(run.id) {
                try overlay(run.id, RunLog.adding(line, to: log, title: brief.title))
            }
        }
        state.operations.append(.brief(id: brief.id, title: brief.title, action: action, at: now.milliseconds))
        try changed()
    }

    /// Changes what this device shows without marking it as an edit to upload.
    private func overlay(_ id: UUID, _ text: String) throws {
        try storage.write(.content, id.uuidString, Data(text.utf8))
        contentVersion[id, default: 0] += 1
    }

    @discardableResult
    public func createBrief(_ new: NewBrief) throws -> String {
        var new = new
        new.title = String(new.title.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(120))
        let today = Days.today()
        let parent = "\(state.projectsFolder)/\(new.project)/Briefs"
        let folder = Paths.unique("\(parent)/\(today) \(Paths.clean(new.title, or: "Brief"))", isFolder: true, taken: isTaken)
        ensureFolder(folder + "/Context")
        ensureFolder(folder + "/Output")
        try importFiles(new.files, into: folder + "/Context")
        let attached = new.files.isEmpty ? "" : " \(new.files.count) \(new.files.count == 1 ? "file" : "files") attached."
        let line = RunLog.line("Brief created and queued.\(attached)", at: Date())
        try create(at: folder + "/Run.md", Data(RunLog.adding(line, to: nil, title: new.title).utf8))
        try create(at: folder + "/Brief.md", Data(new.text(created: today).utf8))
        return folder
    }

    public func attachContext(_ files: [ImportFile], to brief: Brief) throws {
        if files.isEmpty { return }
        try importFiles(files, into: brief.id + "/Context")
        let line = RunLog.line("Attached \(files.count) \(files.count == 1 ? "file" : "files") to the context.", at: Date())
        state.operations.append(.runLine(brief: brief.id, title: brief.title, line: line))
        try changed()
    }

    @discardableResult
    public func createProject(_ name: String, summary: String) throws -> Entry {
        let folder = Paths.unique(Paths.join(state.projectsFolder, Paths.clean(name, or: "New project")), isFolder: true, taken: isTaken)
        let line = summary.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let text = """
        ---
        type: project
        status: active
        summary: \(FrontMatter.quoted(line))
        tags: []
        created: \(Days.today())
        ---

        # \(Paths.name(folder))

        \(line)

        """
        return try create(at: folder + "/Overview.md", Data(text.utf8))
    }

    /// Always in Overview.md: a README belongs to the code it came with.
    public func setStatus(_ status: String, of project: Project) throws {
        let path = project.path + "/Overview.md"
        if let entry = entry(at: path) {
            guard let text = text(entry.id) else { throw RemoteError.offline("Open the project once while connected, then try again.") }
            try save(entry.id, text: FrontMatter.setting([("status", .text(status))], in: text))
        } else {
            let text = FrontMatter.setting([("type", .text("project")), ("status", .text(status)),
                                            ("summary", .text(project.summary)), ("tags", .list(project.tags))], in: "# \(project.name)\n")
            try create(at: path, Data(text.utf8))
        }
        publishFiles()
    }

    // MARK: Notices

    public func dismiss(_ notice: SyncNotice) {
        state.notices.removeAll { $0.id == notice.id }
        try? storage.save(state)
    }

    func notify(_ message: String, _ entry: UUID? = nil) {
        state.notices.append(SyncNotice(id: UUID(), message: message, entry: entry))
    }

    // MARK: Publishing

    /// After a local change: remember it, show it, and ask for a sync.
    func changed() throws {
        changes += 1
        try storage.save(state)
        publishFiles()
        onChange()
    }

    func publishFiles() {
        byPath = Dictionary(state.entries.values.map { ($0.path, $0.id) }, uniquingKeysWith: { first, _ in first })
        var files: [String: [Entry]] = [:]
        for entry in state.entries.values { files[entry.folder, default: []].append(entry) }
        var children: [String: [String]] = [:]
        for folder in state.folders { children[Paths.folder(folder), default: []].append(folder) }
        func node(_ path: String) -> FolderNode {
            FolderNode(path: path,
                       folders: (children[path] ?? []).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map(node),
                       files: (files[path] ?? []).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
        }
        root = node("")
        publishProjects()
    }

    func publishDocuments() {
        planner = Planner(documents[.tasks]!)
        bookmarks = Bookmarks(documents[.bookmarks]!)
        review = ReviewState(documents[.review]!)
    }

    func publishLogs() {
        activity = ActivityEvent.parse(["activity.1.jsonl", "activity.jsonl"].compactMap { storage.read(.data, $0) })
        runs = AgentRuns(storage.read(.data, "runs.json").flatMap(JSONValue.parse))
    }

    private func publishProjects() {
        guard let parent = root.folder(state.projectsFolder), parent.path == state.projectsFolder else {
            projects = []
            briefs = []
            return
        }
        projects = parent.folders.map { folder in
            let overview = Project.overviewNames.lazy.compactMap { name in folder.files.first { $0.name == name } }.first
            let meta = FrontMatter.fields(overview.flatMap { text($0.id) } ?? "")
            let all = folder.allFiles
            return Project(path: folder.path, name: folder.name, status: meta["status"].flatMap { $0.text.isEmpty ? nil : $0.text },
                           summary: (meta["summary"] ?? meta["description"])?.text ?? "",
                           tags: (meta["tags"]?.list ?? []).map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 },
                           overview: overview?.path, log: folder.files.first { $0.name == "Log.md" }?.path,
                           notes: all.filter(\.isNote).count, files: all.filter { !$0.isNote }.count,
                           updatedAt: all.map(\.updatedAt).max() ?? .distantPast)
        }.sorted { ($0.updatedAt, $1.name) > ($1.updatedAt, $0.name) }

        briefs = parent.folders.flatMap { project in
            (project.folders.first { $0.name == "Briefs" }?.folders ?? []).compactMap { folder -> Brief? in
                guard let file = folder.files.first(where: { $0.name == "Brief.md" }) else { return nil }
                let meta = FrontMatter.fields(self.text(file.id) ?? "")
                func day(_ key: String) -> String? { meta[key].flatMap { Days.isDay($0.text) ? $0.text : nil } }
                func value(_ key: String) -> String? { meta[key].flatMap { $0.text.isEmpty ? nil : $0.text } }
                let priority = meta["priority"].flatMap { Int($0.text) } ?? 3
                let repeats = value("repeat").flatMap(Recurrence.Frequency.init)
                return Brief(id: folder.path, project: project.name,
                             title: value("title") ?? folder.name.replacingOccurrences(of: "^\\d{4}-\\d{2}-\\d{2}\\s+", with: "", options: .regularExpression),
                             status: value("status").flatMap(Brief.Status.init) ?? .draft, agent: value("agent"),
                             priority: (1...4).contains(priority) ? priority : 3, due: day("due"), start: day("start"),
                             repeats: repeats == .yearly ? nil : repeats,
                             outputs: (meta["outputs"]?.list ?? []).map { ($0.hasPrefix(".") ? String($0.dropFirst()) : $0).lowercased() },
                             context: folder.folders.first { $0.name == "Context" }?.allFiles ?? [],
                             output: folder.folders.first { $0.name == "Output" }?.allFiles ?? [],
                             updatedAt: folder.allFiles.map(\.updatedAt).max() ?? .distantPast)
            }
        }.sorted(by: Brief.byUrgency)
    }
}
