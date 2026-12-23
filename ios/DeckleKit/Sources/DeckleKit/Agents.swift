import Foundation

// MARK: - Projects

/// A folder inside the projects folder. Mirrors `src/projects/projects.ts`.
public struct Project: Identifiable, Hashable, Sendable {
    public static let statuses = ["active", "paused", "done", "archived"]
    static let overviewNames = ["Overview.md", "README.md", "Readme.md", "readme.md", "index.md"]

    public var id: String { path }
    public let path: String
    public let name: String
    public let status: String?
    public let summary: String
    public let tags: [String]
    /// The note that describes it, if it has one.
    public let overview: String?
    public let log: String?
    public let notes: Int
    public let files: Int
    public let updatedAt: Date
}

// MARK: - Briefs

/// Work handed to an agent. Mirrors `src/briefs/briefs.ts`.
public struct Brief: Identifiable, Hashable, Sendable {
    public enum Status: String, CaseIterable, Sendable {
        case draft, queued, running, blocked, review
        case changesRequested = "changes-requested"
        case done, cancelled

        public var label: String {
            switch self {
            case .draft: return "Draft"
            case .queued: return "Queued"
            case .running: return "Running"
            case .blocked: return "Needs an answer"
            case .review: return "Ready for review"
            case .changesRequested: return "Changes requested"
            case .done: return "Done"
            case .cancelled: return "Cancelled"
            }
        }
    }

    public enum Group: String, CaseIterable, Sendable {
        case needsYou = "Needs you", running = "Running", queued = "Queued", drafts = "Drafts", finished = "Finished"
    }

    /// The brief's folder, which is also how an agent knows it.
    public let id: String
    public let project: String
    public let title: String
    public let status: Status
    public let agent: String?
    public let priority: Int
    public let due: String?
    public let start: String?
    public let repeats: Recurrence.Frequency?
    public let outputs: [String]
    public let context: [Entry]
    public let output: [Entry]
    public let updatedAt: Date

    public var briefPath: String { "\(id)/Brief.md" }
    public var runPath: String { "\(id)/Run.md" }

    public var group: Group {
        switch status {
        case .blocked, .review: return .needsYou
        case .running: return .running
        case .queued, .changesRequested: return .queued
        case .draft: return .drafts
        case .done, .cancelled: return .finished
        }
    }

    public static func byUrgency(_ a: Brief, _ b: Brief) -> Bool {
        func key(_ x: Brief) -> (Int, Int, String, String) {
            (x.status == .changesRequested ? 0 : 1, x.priority, x.due ?? "9999", x.id)
        }
        return key(a) < key(b)
    }
}

/// The decisions a person makes about a brief.
public enum BriefAction: Codable, Equatable, Sendable {
    case queue, toDraft, approve, cancel
    case requestChanges(String)
    case answer(String)
    case rerun(String)

    /// The states it makes sense in. Checked again when it reaches the server,
    /// because an agent may have moved the brief on while the phone was offline.
    public func applies(to status: Brief.Status) -> Bool {
        switch self {
        case .queue: return status == .draft
        case .toDraft: return status == .queued
        case .approve, .requestChanges: return status == .review
        case .answer: return status == .blocked
        case .cancel: return [.draft, .queued, .running, .blocked, .changesRequested].contains(status)
        case .rerun: return [.done, .cancelled].contains(status)
        }
    }

    /// The change to Brief.md and the line for Run.md, as the web app writes them.
    func outcome(for text: String, today: String) -> (text: String, line: String)? {
        let fields = FrontMatter.fields(text)
        let status = fields["status"].flatMap { Brief.Status(rawValue: $0.text) } ?? .draft
        guard applies(to: status) else { return nil }
        var patch: [(String, FrontMatter.Value?)]
        let line: String
        switch self {
        case .queue:
            (patch, line) = ([("status", .text("queued"))], "Queued.")
        case .toDraft:
            (patch, line) = ([("status", .text("draft"))], "Taken out of the queue, back to draft.")
        case .approve:
            // A repeating brief is a stream of work: approving one run waits for the next.
            if let repeats = fields["repeat"].flatMap({ Recurrence.Frequency(rawValue: $0.text) }), repeats != .yearly {
                patch = [("status", .text("queued"))]
                if (fields["start"]?.text ?? "") <= today {
                    patch.append(("start", .text(Days.next(after: today, Recurrence(repeats), today: today))))
                }
                line = "**Approved.** Next run as scheduled."
            } else {
                (patch, line) = ([("status", .text("done"))], "**Approved.**")
            }
        case .cancel:
            (patch, line) = ([("status", .text("cancelled"))], status == .running ? "Cancelled while it was running." : "Cancelled.")
        case .requestChanges(let comment):
            (patch, line) = ([("status", .text("changes-requested"))], "**Changes requested:** \(comment)")
        case .answer(let answer):
            (patch, line) = ([("status", .text("queued"))], "**Answer:** \(answer)")
        case .rerun(let note):
            (patch, line) = ([("status", .text("queued")), ("start", nil)],
                             note.isEmpty ? "Queued to run again." : "**Run again:** \(note)")
        }
        return (FrontMatter.setting(patch, in: text), line)
    }
}

/// Run.md: the dated record of a brief.
public enum RunLog {
    public struct Item: Identifiable, Equatable, Sendable {
        public let id: Int
        public let when: String
        public let who: String
        public let text: String
    }

    static func line(_ text: String, by actor: String = "you", at date: Date) -> String {
        let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines)
        return "- **\(Days.stamp(date))** · \(actor) — \(lines.joined(separator: "\n  "))\n"
    }

    static func adding(_ line: String, to log: String?, title: String) -> String {
        let current = log ?? "# Run log — \(title)\n\n"
        return current + (current.isEmpty || current.hasSuffix("\n") ? "" : "\n") + line
    }

    /// Oldest first.
    public static func items(_ log: String) -> [Item] {
        var raw: [String] = []
        for line in Merge.lines(log.replacingOccurrences(of: "\r\n", with: "\n")) {
            if line.hasPrefix("- ") { raw.append(String(line.dropFirst(2))) }
            else if line.hasPrefix("  "), !raw.isEmpty { raw[raw.count - 1] += "\n" + line.trimmingCharacters(in: .whitespaces) }
        }
        return raw.enumerated().map { i, entry in
            guard entry.hasPrefix("**"), let bold = entry.range(of: "**", range: entry.index(entry.startIndex, offsetBy: 2)..<entry.endIndex),
                  let dash = entry.range(of: " — ", range: bold.upperBound..<entry.endIndex)
            else { return Item(id: i, when: "", who: "", text: entry) }
            return Item(id: i,
                        when: String(entry[entry.index(entry.startIndex, offsetBy: 2)..<bold.lowerBound]),
                        who: entry[bold.upperBound..<dash.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " ·")),
                        text: String(entry[dash.upperBound...]))
        }
    }

    /// The agent's question, if nobody has answered it yet.
    public static func openQuestion(_ log: String) -> String? {
        for item in items(log).reversed() {
            if let q = item.text.range(of: "**Question:**") {
                return item.text[q.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if item.text.contains("**Answer:**") { return nil }
        }
        return nil
    }
}

/// `.deckle/runs.json`: what agents are doing right now. Written by the server only.
public struct AgentRuns: Equatable, Sendable {
    public struct Claim: Equatable, Sendable {
        public let agent: String
        public let progress: String?
        public let heartbeat: Date
        /// It hasn't reported for longer than the server allows.
        public let isStale: Bool
    }

    public struct Agent: Identifiable, Equatable, Sendable {
        public var id: String { name }
        public let name: String
        public let lastSeen: Date?
        public let current: String?
    }

    public let claims: [String: Claim]
    public let agents: [Agent]

    init(_ json: JSONValue?) {
        let lease = json?["leaseMs"]?.number ?? 30 * 60_000
        claims = (json?["claims"]?.object ?? [:]).compactMapValues { c in
            guard let agent = c["agent"]?.string else { return nil }
            let heartbeat = c["heartbeatAt"]?.number ?? 0
            return Claim(agent: agent, progress: c["progress"]?.string,
                         heartbeat: Date(milliseconds: Int64(heartbeat)),
                         isStale: heartbeat + lease < Double(Date().milliseconds))
        }
        agents = (json?["agents"]?.object ?? [:]).map { name, a in
            let seen = max(a["lastSeen"]?.number ?? 0, a["lastPoll"]?.number ?? 0)
            return Agent(name: name, lastSeen: seen > 0 ? Date(milliseconds: Int64(seen)) : nil, current: a["current"]?.string)
        }.sorted { $0.name < $1.name }
    }
}

public struct NewBrief: Sendable {
    public var project = ""
    public var title = ""
    public var instructions = ""
    public var agent = ""
    public var priority = 3
    public var due: String?
    public var start: String?
    public var repeats: Recurrence.Frequency?
    public var outputs: [String] = []
    public var files: [ImportFile] = []

    public init() {}

    public static let outputTypes = ["docx", "pptx", "xlsx", "pdf", "md", "csv", "png"]

    public struct Template: Identifiable, Sendable {
        public var id: String { label }
        public let label: String
        public let outputs: [String]
        public let instructions: String
    }

    public static let templates = [
        Template(label: "Blank", outputs: [], instructions: ""),
        Template(label: "Research report", outputs: ["docx", "md"], instructions: """
        ## Question
        What should this research answer?

        ## Scope
        - In:
        - Out:

        ## Sources
        Use the files in Context/ first. Bookmark any web source you rely on.

        ## Deliverable
        A report with a one-paragraph summary at the top, findings with sources, and a recommendation.
        """),
        Template(label: "Slide deck", outputs: ["pptx"], instructions: """
        ## Audience and purpose
        Who will see it, and what should they decide or understand afterwards?

        ## Content
        - Key messages:
        - Data to show:

        ## Format
        About 10 slides. One idea per slide; speaker notes on each. Use any template in Context/.
        """),
        Template(label: "Spreadsheet analysis", outputs: ["xlsx", "md"], instructions: """
        ## Data
        The data is in Context/. Describe what each file holds and anything known to be wrong with it.

        ## Questions
        1.

        ## Deliverable
        A workbook with the cleaned data, the analysis on its own sheet, and a short note of the findings.
        """),
        Template(label: "Document draft", outputs: ["docx"], instructions: """
        ## What it is
        The kind of document, who it is for, and roughly how long.

        ## Must include
        -

        ## Tone
        Plain and direct.
        """),
    ]

    func text(created: String) -> String {
        let body = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        func optional(_ s: String?) -> FrontMatter.Value? { s.flatMap { $0.isEmpty ? nil : .text($0) } }
        return FrontMatter.setting([
            ("type", .text("brief")),
            ("title", .text(title)),
            ("status", .text("queued")),
            ("agent", optional(agent.trimmingCharacters(in: .whitespaces))),
            ("priority", .number(priority)),
            ("due", optional(due)),
            ("start", optional(start)),
            ("repeat", optional(repeats?.rawValue)),
            ("outputs", outputs.isEmpty ? nil : .list(outputs)),
            ("created", .text(created)),
            ("created_by", .text("you")),
        ], in: "# \(title)\n\n\(body.isEmpty ? "" : body + "\n")")
    }
}

/// A file being brought into the library.
public struct ImportFile: Identifiable, Sendable {
    public let id = UUID()
    /// Relative to where it is being imported; folders are kept.
    public let path: String
    public let data: Data

    public init(path: String, data: Data) {
        self.path = path
        self.data = data
    }
}

// MARK: - Activity

/// One thing an agent did, from `.deckle/activity.jsonl`.
public struct ActivityEvent: Identifiable, Hashable, Sendable {
    public let id: String
    public let at: Date
    public let actor: String
    public let action: String
    public let kind: String?
    public let path: String?
    public let to: String?
    public let project: String?
    public let message: String?
    public let count: Int
    /// The version-history snapshot of what a note said before this.
    public let before: String?

    /// Where the thing it changed is now, as far as this event knows.
    public var target: String? { to ?? path }

    /// Work a person would want to look at: notes and files an agent wrote.
    public var isReviewable: Bool { (kind == "note" || kind == "file") && action != "erased" }

    /// Progress reports show on the brief itself, so the feed can leave them out of "new".
    public var isChatter: Bool { kind == "brief" && action == "reported progress on" }

    init?(_ json: JSONValue) {
        guard let at = json["at"]?.number, let action = json["action"]?.string else { return nil }
        let actor = json["actor"]?.string ?? "", path = json["path"]?.string, to = json["to"]?.string
        // Lines from before events had ids are told apart by what they say, as the web app does.
        id = json["id"]?.string ?? "\(Int64(at))|\(actor)|\(action)|\(path ?? "")|\(to ?? "")"
        self.at = Date(milliseconds: Int64(at))
        self.actor = actor
        self.action = action
        self.path = path
        self.to = to
        kind = json["kind"]?.string
        project = json["project"]?.string
        message = json["message"]?.string
        count = json["count"]?.int ?? 1
        before = json["before"]?.string
    }

    /// Newest first. A torn last line is skipped.
    static func parse(_ logs: [Data]) -> [ActivityEvent] {
        let events = logs.flatMap { $0.split(separator: UInt8(ascii: "\n")) }
            .compactMap { JSONValue.parse(Data($0)).flatMap(ActivityEvent.init) }
        return events.enumerated().sorted { ($0.element.at, $0.offset) > ($1.element.at, $1.offset) }.map(\.element)
    }
}

/// What the person has signed off: `.deckle/review.json`. Mirrors `src/activity/review.ts`.
public struct ReviewState: Equatable, Sendable {
    static let empty: JSONValue = .object(["version": .number(1), "reviewedThrough": .number(0), "reviewed": .array([])])

    let through: Int64
    let keys: Set<String>

    init(_ json: JSONValue) {
        through = Int64(json["reviewedThrough"]?.number ?? 0)
        keys = Set((json["reviewed"]?.array ?? []).compactMap(\.string))
    }

    public func isReviewed(_ event: ActivityEvent) -> Bool {
        event.at.milliseconds <= through || keys.contains(event.id)
    }

    /// Before anything has been reviewed, only the last two weeks wait.
    public func pending(_ events: [ActivityEvent], now: Date = Date()) -> [ActivityEvent] {
        let floor = through > 0 ? through : now.milliseconds - 14 * 86_400_000
        return events.filter { $0.isReviewable && $0.at.milliseconds > floor && !isReviewed($0) }
    }

    static func set(_ event: ActivityEvent, reviewed: Bool, in json: inout JSONValue, events: [ActivityEvent]) {
        let state = ReviewState(json)
        var keys = (json["reviewed"]?.array ?? []).compactMap(\.string)
        if reviewed {
            if !state.isReviewed(event) { keys.append(event.id) }
        } else {
            keys.removeAll { $0 == event.id }
            let at = event.at.milliseconds
            if at <= state.through {
                // Lower the mark to just below it, and list what it used to cover.
                keys += events.filter { $0.at.milliseconds >= at && $0.at.milliseconds <= state.through && $0.id != event.id }
                    .map(\.id).filter { !keys.contains($0) }
                json["reviewedThrough"] = .number(Double(at - 1))
            }
        }
        json["reviewed"] = .array(keys.map(JSONValue.string))
    }

    static func setAll(in json: inout JSONValue, events: [ActivityEvent]) {
        let newest = events.map(\.at.milliseconds).max() ?? 0
        json["reviewedThrough"] = .number(Double(max(ReviewState(json).through, newest)))
        json["reviewed"] = .array([])
    }

    static func merge(base: JSONValue?, mine: JSONValue, theirs: JSONValue) -> JSONValue {
        var out = Merge.json(base: base, mine: mine, theirs: theirs) ?? mine
        let b = base.map { ReviewState($0).through } ?? 0
        let m = ReviewState(mine).through, t = ReviewState(theirs).through
        // Both signed work off: the later mark holds.
        if m > b, t > b { out["reviewedThrough"] = .number(Double(max(m, t))) }
        return out
    }
}
