import Foundation

/// The label colours task projects and bookmark collections take in turn.
public let labelPalette = [
    "#ef4444", "#f59e0b", "#22c55e", "#3b82f6", "#8b5cf6", "#ec4899", "#14b8a6", "#f97316",
]

/// Ids in the shape the web app makes them, with enough randomness that two
/// devices adding something in the same millisecond don't collide.
func newID(_ prefix: String) -> String {
    prefix + String(Date().milliseconds, radix: 36) + String(Int.random(in: 0..<46_656), radix: 36)
}

public struct ColorLabel: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let color: String

    init?(_ json: JSONValue) {
        guard let id = json["id"]?.string else { return nil }
        self.id = id
        name = json["name"]?.string ?? ""
        color = json["color"]?.string ?? labelPalette[3]
    }
}

public struct TaskItem: Identifiable, Hashable, Sendable {
    public struct Comment: Identifiable, Hashable, Sendable {
        public let id: String
        public let body: String
        public let createdAt: Date
    }

    public let id: String
    public let title: String
    public let projectID: String?
    public let due: String?
    /// 1 is most urgent; 4 is no priority.
    public let priority: Int
    public let recurrence: Recurrence?
    public let sourceNote: String?
    public let comments: [Comment]
    public let completedAt: Date?
    public let deletedAt: Date?
    public let createdAt: Date

    public var isOpen: Bool { completedAt == nil && deletedAt == nil }

    init?(_ json: JSONValue) {
        guard let id = json["id"]?.string else { return nil }
        func time(_ v: JSONValue?) -> Date? {
            guard let n = v?.number, n > 0 else { return nil }
            return Date(milliseconds: Int64(n))
        }
        self.id = id
        title = json["title"]?.string ?? ""
        projectID = json["projectId"]?.string
        due = json["due"]?.string.flatMap { Days.isDay($0) ? $0 : nil }
        priority = min(4, max(1, json["priority"]?.int ?? 4))
        recurrence = json["recurrence"]?["freq"]?.string.flatMap(Recurrence.Frequency.init)
            .map { Recurrence($0, every: max(1, json["recurrence"]?["interval"]?.int ?? 1)) }
        sourceNote = json["source"]?["noteId"]?.string
        comments = (json["comments"]?.array ?? []).compactMap { c in
            guard let id = c["id"]?.string else { return nil }
            return Comment(id: id, body: c["body"]?.string ?? "", createdAt: time(c["createdAt"]) ?? .distantPast)
        }
        completedAt = time(json["completedAt"])
        deletedAt = time(json["deletedAt"])
        createdAt = time(json["createdAt"]) ?? .distantPast
    }
}

/// What a person fills in when adding or editing a task.
public struct TaskDraft: Equatable, Sendable {
    public var title = ""
    public var projectID: String?
    public var due: String?
    public var priority = 4
    public var recurrence: Recurrence?
    public var sourceNote: String?

    public init(title: String = "", projectID: String? = nil, due: String? = nil, sourceNote: String? = nil) {
        self.title = title
        self.projectID = projectID
        self.due = due
        self.sourceNote = sourceNote
    }

    public init(_ task: TaskItem) {
        title = task.title
        projectID = task.projectID
        due = task.due
        priority = task.priority
        recurrence = task.recurrence
        sourceNote = task.sourceNote
    }
}

/// Tasks and their projects: `.deckle/tasks.json`.
public struct Planner: Equatable, Sendable {
    /// Binned tasks are cleared after this long.
    static let binRetention: TimeInterval = 30 * 86_400

    static let empty: JSONValue = .object(["version": .number(1), "tasks": .array([]), "projects": .array([])])

    static func isValid(_ json: JSONValue) -> Bool {
        json["version"]?.int == 1 && json["tasks"]?.array != nil && json["projects"]?.array != nil
    }

    public let tasks: [TaskItem]
    public let projects: [ColorLabel]

    init(_ json: JSONValue) {
        tasks = (json["tasks"]?.array ?? []).compactMap(TaskItem.init)
        projects = (json["projects"]?.array ?? []).compactMap(ColorLabel.init)
    }

    /// Soonest and most urgent first.
    public static func byUrgency(_ a: TaskItem, _ b: TaskItem) -> Bool {
        (a.due ?? "9999", a.priority, a.createdAt) < (b.due ?? "9999", b.priority, b.createdAt)
    }

    public var open: [TaskItem] { tasks.filter(\.isOpen).sorted(by: Self.byUrgency) }
    public var inbox: [TaskItem] { open.filter { $0.projectID == nil } }

    public func dueBy(_ day: String) -> [TaskItem] { open.filter { $0.due != nil && $0.due! <= day } }
    public func after(_ day: String) -> [TaskItem] { open.filter { $0.due != nil && $0.due! > day } }

    public func finished(on day: String) -> [TaskItem] {
        completed.filter { Days.string($0.completedAt!) == day && $0.due != nil && $0.due! <= day }
    }

    public var completed: [TaskItem] {
        tasks.filter { $0.completedAt != nil && $0.deletedAt == nil }.sorted { $0.completedAt! > $1.completedAt! }
    }

    public var binned: [TaskItem] {
        let cutoff = Date().addingTimeInterval(-Self.binRetention)
        return tasks.filter { $0.deletedAt.map { $0 > cutoff } ?? false }.sorted { $0.deletedAt! > $1.deletedAt! }
    }

    public func project(_ id: String?) -> ColorLabel? { id.flatMap { id in projects.first { $0.id == id } } }
}

public struct Bookmark: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: String
    public let title: String
    public let comment: String
    public let collectionID: String?
    public let createdAt: Date

    init?(_ json: JSONValue) {
        guard let id = json["id"]?.string else { return nil }
        self.id = id
        url = json["url"]?.string ?? ""
        title = json["title"]?.string ?? ""
        comment = json["comment"]?.string ?? ""
        collectionID = json["collectionId"]?.string
        createdAt = Date(milliseconds: Int64(json["createdAt"]?.number ?? 0))
    }

    /// The address if it is safe to open. The file it came from can be edited by anything.
    public var link: URL? { Self.normalise(url).flatMap(URL.init(string:)) }
    public var domain: String { Self.domain(url) }

    /// Web addresses only, with https:// added when it is missing.
    public static func normalise(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || t.contains(where: \.isWhitespace) { return nil }
        let hasScheme = t.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) != nil
        guard let url = URL(string: hasScheme ? t : "https://\(t)"), let host = url.host, !host.isEmpty,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url.absoluteString
    }

    public static func domain(_ url: String) -> String {
        guard let host = URL(string: url)?.host else { return url }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// Bookmarks and their collections: `.deckle/bookmarks.json`.
public struct Bookmarks: Equatable, Sendable {
    static let empty: JSONValue = .object(["version": .number(1), "bookmarks": .array([]), "collections": .array([])])

    static func isValid(_ json: JSONValue) -> Bool {
        json["version"]?.int == 1 && json["bookmarks"]?.array != nil && json["collections"]?.array != nil
    }

    /// Newest first.
    public let all: [Bookmark]
    public let collections: [ColorLabel]

    init(_ json: JSONValue) {
        all = (json["bookmarks"]?.array ?? []).compactMap(Bookmark.init).sorted { $0.createdAt > $1.createdAt }
        collections = (json["collections"]?.array ?? []).compactMap(ColorLabel.init)
    }
}

// MARK: - Changes

/// Changes are made to the JSON itself, so everything else in a record is kept.
extension JSONValue {
    mutating func append(_ record: JSONValue, to list: String) {
        self[list] = .array((self[list]?.array ?? []) + [record])
    }

    mutating func update(_ list: String, id: String? = nil, _ change: (inout JSONValue) -> Void) {
        self[list] = .array((self[list]?.array ?? []).map { item in
            guard id == nil || item["id"]?.string == id else { return item }
            var copy = item
            change(&copy)
            return copy
        })
    }

    mutating func remove(from list: String, where matches: (JSONValue) -> Bool) {
        self[list] = .array((self[list]?.array ?? []).filter { !matches($0) })
    }

    mutating func apply(_ draft: TaskDraft) {
        self["title"] = .string(draft.title.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        self["projectId"] = .optional(draft.projectID)
        self["due"] = .optional(draft.due)
        self["priority"] = .number(Double(draft.priority))
        // A repeat rolls the due date forward, so it means nothing without one.
        self["recurrence"] = draft.due == nil ? .null : draft.recurrence.map {
            .object(["freq": .string($0.frequency.rawValue), "interval": .number(Double($0.interval))])
        } ?? .null
        if let note = draft.sourceNote { self["source"] = .object(["noteId": .string(note)]) }
    }
}
