import Foundation

/// A note or any other file in the library, as this device knows it.
public struct Entry: Codable, Identifiable, Hashable, Sendable {
    /// Stays the same when the file is renamed or moved, here or on the server.
    public let id: UUID
    public internal(set) var path: String
    public internal(set) var updatedAt: Date
    public internal(set) var size: Int?
    /// The server's version this descends from: its modification time. `nil`
    /// until it is first uploaded.
    var remote: Int64?
    /// The version whose contents are on this device.
    var cached: Int64?
    /// Changed here and not yet uploaded.
    public internal(set) var isDirty = false

    /// It is on the server, but which version isn't known until the next sync.
    static let unknown: Int64 = -1

    public var isNote: Bool { Paths.isNote(path) }
    public var title: String { Paths.title(path) }
    public var name: String { Paths.name(path) }
    public var folder: String { Paths.folder(path) }
    public var ext: String { Paths.ext(path) }

    /// Whether it can be opened with no connection.
    public var isOnDevice: Bool { cached != nil || isDirty }
    var isCurrent: Bool { isDirty || (cached != nil && cached == remote) }
}

public struct FolderNode: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let folders: [FolderNode]
    public let files: [Entry]
    public var name: String { Paths.name(path) }

    public var allFiles: [Entry] { files + folders.flatMap(\.allFiles) }

    public func folder(_ path: String) -> FolderNode? {
        if path == self.path || path.isEmpty { return self }
        for f in folders where path == f.path || Paths.isInside(path, f.path) { return f.folder(path) }
        return nil
    }
}

/// Something in the recycle bin, in the shape `.trash/index.json` keeps it.
public struct TrashItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String { trashName }
    var trashName: String
    public let originalPath: String
    public let title: String
    let deletedAt: Int64
    var kind: String?
    var reason: String?
    public var by: String?

    public var deleted: Date { Date(milliseconds: deletedAt) }
    public var wasReplaced: Bool { reason == "replaced" }
}

/// A saved version of a note, in the shape `.history/index.json` keeps it.
public struct Snapshot: Codable, Identifiable, Hashable, Sendable {
    public var id: String { snapName }
    let snapName: String
    var noteId: String
    let savedAt: Int64
    public let reason: String

    public var saved: Date { Date(milliseconds: savedAt) }
}

/// Something the person should know about how syncing went.
public struct SyncNotice: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let message: String
    /// The copy or file it is about, to open from the notice.
    public let entry: UUID?
}

/// A change to where things are, waiting to be repeated on the server. These
/// run in order, before any contents are uploaded. Contents don't need an
/// entry here: a changed file is simply marked dirty until it has gone.
enum Operation: Codable, Equatable {
    case makeFolder(String)
    case move(from: String, to: String, isFolder: Bool)
    /// `upload` names the contents to keep in the bin when the file held changes
    /// the server never saw; `expecting` is the version they were based on.
    case trash(TrashItem, upload: UUID?, expecting: Int64?)
    case removeFolder(String)
    case restore(trashName: String, to: String)
    case erase([String])
    case brief(id: String, title: String, action: BriefAction, at: Int64)
    case runLine(brief: String, title: String, line: String)

    /// Follows a rename the server forced, so later operations still find their file.
    func rebased(from: String, to: String) -> Operation {
        func r(_ p: String) -> String { Paths.rebase(p, from: from, to: to) }
        switch self {
        case .makeFolder(let p): return .makeFolder(r(p))
        case .move(let a, let b, let f): return .move(from: r(a), to: b, isFolder: f)
        case .trash(let item, let upload, let expecting):
            return .trash(TrashItem(trashName: item.trashName, originalPath: r(item.originalPath), title: item.title,
                                    deletedAt: item.deletedAt, kind: item.kind, reason: item.reason, by: item.by),
                          upload: upload, expecting: expecting)
        case .removeFolder(let p): return .removeFolder(r(p))
        case .brief(let id, let t, let a, let at): return .brief(id: r(id), title: t, action: a, at: at)
        case .runLine(let b, let t, let l): return .runLine(brief: r(b), title: t, line: l)
        case .restore, .erase: return self
        }
    }
}

/// One of the JSON files the app edits. Kept with the version it started from,
/// so changes made elsewhere in the meantime can be merged.
enum Document: String, CaseIterable, Codable {
    case tasks, bookmarks, review

    var file: String { "\(rawValue).json" }

    var empty: JSONValue {
        switch self {
        case .tasks: return Planner.empty
        case .bookmarks: return Bookmarks.empty
        case .review: return ReviewState.empty
        }
    }

    func isValid(_ json: JSONValue) -> Bool {
        switch self {
        case .tasks: return Planner.isValid(json)
        case .bookmarks: return Bookmarks.isValid(json)
        case .review: return json.object != nil
        }
    }

    func merge(base: JSONValue?, mine: JSONValue, theirs: JSONValue) -> JSONValue {
        self == .review ? ReviewState.merge(base: base, mine: mine, theirs: theirs)
            : Merge.json(base: base, mine: mine, theirs: theirs) ?? mine
    }
}
