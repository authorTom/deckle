import Foundation

// How a sync goes, in order:
//
//   1. Repeat what was done to files and folders here: moves, deletions,
//      restores, decisions about briefs.
//   2. Upload every changed file. If the server's copy changed too, merge the
//      two; if they changed the same lines, keep both.
//   3. Merge tasks, bookmarks and the review queue with the server's.
//   4. Read what the server has now, and fetch what's new.
//
// The first three only ever add to the server or do what was asked, and each
// step can be repeated safely, because a connection can drop after the server
// has done something and before it can say so. The fourth waits for the first
// three: until this device's changes are there, the server's list would look
// as if they had never been made.
//
// The person can go on working throughout. Everything here runs on the main
// actor and gives way only while waiting for the server, so after each wait it
// looks again at what it was working on.

extension Library {
    /// Syncs now. A call made while one is running makes it go round again.
    public func sync() async {
        if let running {
            again = true
            await running.value
            return
        }
        let task = Task { await self.run() }
        running = task
        await task.value
        running = nil
        if again {
            again = false
            await sync()
        }
    }

    private func run() async {
        status = .syncing
        do {
            let info = try await remote.info()
            state.libraryName = info.name
            state.projectsFolder = info.projectsDir ?? "Projects"
            try await push()
            try await pull()
            state.lastSync = Date()
            status = .idle
        } catch is CancellationError {
            status = .idle
        } catch let error as RemoteError where [.needsPassword, .wrongPassword, .tooManyAttempts].contains(error) {
            status = .needsPassword(error.localizedDescription)
        } catch {
            status = .offline(error.localizedDescription)
        }
        try? storage.save(state)
    }

    // MARK: - 1. Operations

    private func push() async throws {
        while let operation = state.operations.first {
            do {
                try await perform(operation)
            } catch let error as RemoteError where !error.isTemporary {
                // The server won't do this however often it's asked. Say so, and
                // let the rest of the queue through.
                notify("\(Self.describe(operation)) couldn't be done on the server. \(error.localizedDescription)")
            }
            state.operations.removeFirst()
            try storage.save(state)
        }

        // A brief's own note goes last, so an agent can't pick the brief up
        // before the files it needs are there.
        func order(_ e: Entry) -> (Int, String) { (e.name == "Brief.md" ? 1 : 0, e.path) }
        for id in state.entries.values.filter(\.isDirty).sorted(by: { order($0) < order($1) }).map(\.id) {
            guard state.operations.isEmpty else { return try await push() }
            do {
                try await upload(id)
            } catch let error as RemoteError where !error.isTemporary {
                notify("“\(state.entries[id]?.title ?? "A file")” couldn't be uploaded. \(error.localizedDescription)", id)
            }
            try storage.save(state)
        }
        for doc in Document.allCases where state.documents[doc]?.isDirty == true { try await pushDocument(doc) }
        if !state.operations.isEmpty { try await push() }
    }

    private static func describe(_ operation: Operation) -> String {
        switch operation {
        case .makeFolder(let path): return "Making the folder “\(Paths.name(path))”"
        case .move(let from, _, _): return "Moving “\(Paths.title(from))”"
        case .trash(let item, _, _): return "Deleting “\(item.title)”"
        case .removeFolder(let path): return "Deleting the folder “\(Paths.name(path))”"
        case .restore(_, let to): return "Restoring “\(Paths.title(to))”"
        case .erase: return "Emptying the recycle bin"
        case .brief(_, let title, _, _), .runLine(_, let title, _): return "Your decision on “\(title)”"
        }
    }

    private func perform(_ operation: Operation) async throws {
        switch operation {
        case .makeFolder(let path):
            try await remote.makeFolder(path)

        case .move(let from, let to, let isFolder):
            try await performMove(from, to, isFolder: isFolder)

        case .trash(let item, let upload, let expecting):
            try await performTrash(item, upload: upload, expecting: expecting)

        case .removeFolder(let path):
            // Anything still in it arrived after it was deleted here. Keep that.
            let tree: [RemoteNode]
            do { tree = try await remote.tree(path) } catch RemoteError.notFound { return }
            func hasFiles(_ nodes: [RemoteNode]) -> Bool { nodes.contains { $0.kind != "folder" || hasFiles($0.children ?? []) } }
            if hasFiles(tree) {
                notify("“\(Paths.name(path))” was kept, because something new had been added to it.")
            } else {
                try await remote.remove(path, recursive: true)
            }

        case .restore(let trashName, let to):
            var target = to
            if try await remote.stat(".trash/\(trashName)") != nil {
                target = try await moveSafely(".trash/\(trashName)", to, isFolder: false)
            } else if try await remote.stat(to) == nil {
                notify("“\(Paths.title(to))” was no longer in the recycle bin.")
            }
            let version = try await remote.stat(target)?.lastModified
            if let id = byPath[target], state.entries[id]?.remote == Entry.unknown {
                state.entries[id]!.remote = version
                // With no copy anywhere on the server, this device's is the one to keep.
                if version == nil, state.entries[id]!.isOnDevice { state.entries[id]!.isDirty = true }
            }
            try await editList(".trash/index.json", TrashItem.self) { $0.removeAll { $0.trashName == trashName } }

        case .erase(let names):
            for name in names { try await remote.remove(".trash/\(name)", recursive: false) }
            try await editList(".trash/index.json", TrashItem.self) { $0.removeAll { names.contains($0.trashName) } }

        case .brief(let id, let title, let action, let at):
            try await performAction(action, brief: id, title: title, at: Date(milliseconds: at))

        case .runLine(let brief, let title, let line):
            try await addRunLine(line, to: brief, title: title)
        }
    }

    /// Moves something, taking the next free name if the server has something
    /// there already. Returns where it went.
    private func moveSafely(_ from: String, _ to: String, isFolder: Bool) async throws -> String {
        var target = to
        while true {
            do {
                try await remote.move(from, to: target)
                break
            } catch RemoteError.exists {
                // The last attempt may have worked without us hearing.
                if try await remote.stat(from) == nil { break }
                let listing = Set(try await remote.list(Paths.folder(to)).map(\.name))
                target = Paths.unique(to, isFolder: isFolder) { listing.contains(Paths.name($0)) || ($0 != to && isTaken($0)) }
            }
        }
        if target != to {
            rebase(from: to, to: target)
            state.operations = state.operations.enumerated().map { $0 == 0 ? $1 : $1.rebased(from: to, to: target) }
            publishFiles()
        }
        return target
    }

    private func performMove(_ from: String, _ to: String, isFolder: Bool) async throws {
        let target: String
        do {
            target = try await moveSafely(from, to, isFolder: isFolder)
        } catch RemoteError.notFound {
            // Gone from there: either this already happened, or it was deleted or
            // moved elsewhere. The next step finds out which.
            return
        }
        // Its earlier versions follow it. Not worth failing a move over.
        guard isFolder || Paths.isNote(from) else { return }
        try? await editList(".history/index.json", Snapshot.self) { items in
            for i in items.indices { items[i].noteId = Paths.rebase(items[i].noteId, from: from, to: target) }
        }
    }

    private func performTrash(_ item: TrashItem, upload: UUID?, expecting: Int64?) async throws {
        var item = item
        try await remote.makeFolder(".trash")
        func freeName(_ name: String) async throws -> String {
            let taken = Set(try await remote.list(".trash").map(\.name))
            return Paths.unique(name) { taken.contains($0) || $0 == "index.json" }
        }

        let before = expecting == nil ? nil : try await remote.stat(item.originalPath)
        var binned: [TrashItem] = []
        /// The version now in the bin. Moving a file doesn't change it.
        var version = before?.lastModified
        if before != nil {
            let original = item.trashName
            do { try await remote.move(item.originalPath, to: ".trash/\(item.trashName)") }
            catch RemoteError.exists {
                item.trashName = try await freeName(item.trashName)
                try await remote.move(item.originalPath, to: ".trash/\(item.trashName)")
            }
            rename(binned: original, to: item.trashName)
            binned.append(item)
        } else if expecting != nil, let there = try await remote.stat(".trash/\(item.trashName)") {
            // It moved last time, but the index wasn't updated.
            version = there.lastModified
            binned.append(item)
        }

        // Changes the server never saw are kept in the bin too.
        if let upload, let data = storage.read(.content, upload.uuidString) {
            if version != nil, version == expecting {
                _ = try await remote.write(".trash/\(item.trashName)", data, expecting: nil)
            } else {
                var mine = item
                if let there = try await remote.read(".trash/\(item.trashName)"), there.data != data {
                    mine.trashName = try await freeName(item.trashName)
                }
                _ = try await remote.write(".trash/\(mine.trashName)", data, expecting: nil)
                if binned.isEmpty { rename(binned: item.trashName, to: mine.trashName) }
                if !binned.contains(mine) { binned.append(mine) }
            }
        }
        if binned.isEmpty { return }
        try await editList(".trash/index.json", TrashItem.self) { items in
            items += binned.filter { new in !items.contains { $0.trashName == new.trashName } }
        }
    }

    /// The bin already had something by this name, so ours goes by another.
    private func rename(binned from: String, to: String) {
        guard from != to else { return }
        if let i = state.trash.firstIndex(where: { $0.trashName == from }) { state.trash[i].trashName = to }
        state.trashed[to] = state.trashed.removeValue(forKey: from)
        state.operations = state.operations.map { op in
            switch op {
            case .restore(from, let path): return .restore(trashName: to, to: path)
            case .erase(let names): return .erase(names.map { $0 == from ? to : $0 })
            default: return op
            }
        }
    }

    /// Changes one of the server's index files without losing a change someone
    /// else makes at the same moment.
    private func editList<T: Codable & Equatable>(_ path: String, _ type: T.Type, _ change: (inout [T]) -> Void) async throws {
        for _ in 0..<5 {
            let current = try await remote.read(path)
            // An index that can't be read is left alone rather than replaced.
            guard let before = try? current.map({ try JSONDecoder().decode([T].self, from: $0.data) }) ?? [] else { return }
            var after = before
            change(&after)
            if after == before { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
            do {
                _ = try await remote.write(path, encoder.encode(after), expecting: current?.modified ?? 0)
                return
            } catch RemoteError.changed { continue }
        }
        throw RemoteError.offline("The server is busy. Trying again shortly.")
    }

    // MARK: Briefs

    private func performAction(_ action: BriefAction, brief: String, title: String, at: Date) async throws {
        let path = "\(brief)/Brief.md"
        for _ in 0..<5 {
            guard let current = try await remote.read(path) else {
                notify("“\(title)” is no longer on the server, so your decision couldn't be passed on.")
                return
            }
            let text = String(decoding: current.data, as: UTF8.self)
            guard let outcome = action.outcome(for: text, today: Days.string(at)) else {
                // Unless it did go through last time, and only the reply was lost.
                let log = try await remote.read("\(brief)/Run.md").map { String(decoding: $0.data, as: UTF8.self) } ?? ""
                if log.contains("- **\(Days.stamp(at))** · you — ") { return }
                let status = FrontMatter.fields(text)["status"].flatMap { Brief.Status(rawValue: $0.text) } ?? .draft
                notify("“\(title)” had already moved on to “\(status.label)”, so your decision wasn't applied.", byPath[path])
                return
            }
            // The words first, then the state: an agent that finds the brief back
            // in its queue must be able to read the answer.
            try await addRunLine(RunLog.line(outcome.line, at: at), to: brief, title: title)
            do {
                _ = try await remote.write(path, Data(outcome.text.utf8), expecting: current.modified)
                return
            } catch RemoteError.changed { continue }
        }
        throw RemoteError.offline("The server is busy. Trying again shortly.")
    }

    private func addRunLine(_ line: String, to brief: String, title: String) async throws {
        let path = "\(brief)/Run.md"
        for _ in 0..<5 {
            let current = try await remote.read(path)
            let log = current.map { String(decoding: $0.data, as: UTF8.self) }
            if log?.contains(line) == true { return }
            do {
                _ = try await remote.write(path, Data(RunLog.adding(line, to: log, title: title).utf8), expecting: current?.modified ?? 0)
                return
            } catch RemoteError.changed { continue }
        }
        throw RemoteError.offline("The server is busy. Trying again shortly.")
    }

    // MARK: - 2. Contents

    private func upload(_ id: UUID) async throws {
        for _ in 0..<5 {
            guard let entry = state.entries[id], entry.isDirty,
                  let data = storage.read(.content, id.uuidString) else { return }
            let revision = revisions[id]
            let theirs = try await remote.stat(entry.path)

            if let theirs, theirs.kind != "file" || theirs.lastModified != entry.remote {
                try await reconcile(entry, mine: data)
                continue
            }
            if theirs != nil { await snapshot(entry, replacedBy: data) }
            do {
                let version = try await remote.write(entry.path, data, expecting: theirs?.lastModified ?? 0)
                uploaded(entry, data, version, revision)
                return
            } catch RemoteError.changed { continue }
        }
    }

    /// The server has this exact content at this version now.
    private func uploaded(_ sent: Entry, _ data: Data, _ version: Int64, _ revision: Int?) {
        let id = sent.id
        guard let now = state.entries[id] else {
            // Deleted while it was uploading. The deletion was noted when there was
            // nothing on the server to delete; now there is.
            if sent.remote == nil {
                state.operations = state.operations.map { op in
                    if case .trash(let item, upload: id, _) = op { return .trash(item, upload: id, expecting: version) }
                    return op
                }
            }
            return
        }
        // Renamed while it was uploading, likewise.
        if now.path != sent.path, sent.remote == nil {
            state.operations.append(.move(from: sent.path, to: now.path, isFolder: false))
        }
        state.entries[id]!.remote = version
        state.entries[id]!.cached = version
        if revisions[id] == revision {
            state.entries[id]!.isDirty = false
            state.entries[id]!.updatedAt = Date(milliseconds: version)
            storage.remove(.base, id.uuidString)
        } else {
            // Typed in while it was uploading. The rest goes next time round.
            try? storage.write(.base, id.uuidString, data)
            again = true
        }
        publishFiles()
    }

    /// Both copies changed. Afterwards this device's is based on the server's
    /// current version, or has been set aside under another name.
    private func reconcile(_ entry: Entry, mine: Data) async throws {
        let id = entry.id
        guard let theirs = try await remote.read(entry.path) else { return }
        // Anything typed while waiting counts as ours.
        guard let now = state.entries[id], now.path == entry.path, let mine = storage.read(.content, id.uuidString) else { return }

        func rebase(on content: Data) throws {
            try storage.write(.base, id.uuidString, content)
            state.entries[id]!.remote = theirs.modified
            state.entries[id]!.cached = theirs.modified
        }

        if theirs.data == mine {
            state.entries[id]!.isDirty = false
            storage.remove(.base, id.uuidString)
            state.entries[id]!.remote = theirs.modified
            state.entries[id]!.cached = theirs.modified
            return
        }
        let base = storage.read(.base, id.uuidString)
        if base == theirs.data { return try rebase(on: theirs.data) }
        if entry.isNote, let base,
           let m = String(data: mine, encoding: .utf8), let t = String(data: theirs.data, encoding: .utf8),
           let b = String(data: base, encoding: .utf8), let merged = Merge.text(base: b, mine: m, theirs: t) {
            try storage.write(.content, id.uuidString, Data(merged.utf8))
            try rebase(on: theirs.data)
            revisions[id, default: 0] += 1
            contentVersion[id, default: 0] += 1
            return
        }

        if entry.remote == nil {
            // Two different things given the same name. Ours moves aside.
            let path = Paths.unique(entry.path) { isTaken($0) }
            state.entries[id]!.path = path
            publishFiles()
            return
        }
        // The same lines, or a file that can't be merged: keep both. The name
        // stays with the server's, which other devices already have.
        let (stem, ext) = Paths.split(entry.name)
        let copy = try create(at: Paths.join(entry.folder, "\(stem) (from this device)\(ext)"), mine)
        try storage.write(.content, id.uuidString, theirs.data)
        storage.remove(.base, id.uuidString)
        state.entries[id]!.isDirty = false
        state.entries[id]!.remote = theirs.modified
        state.entries[id]!.cached = theirs.modified
        state.entries[id]!.updatedAt = Date(milliseconds: theirs.modified)
        contentVersion[id, default: 0] += 1
        notify("“\(entry.title)” was changed in two places at once. Your version is kept beside it as “\(copy.title)”.", copy.id)
        publishFiles()
        again = true
    }

    // MARK: Version history

    private static let snapshotInterval: TimeInterval = 5 * 60
    private static let snapshotsKept = 20

    /// Keeps the version about to be replaced, at most every few minutes, as the
    /// web app does. History must never get in the way of the save it protects.
    private func snapshot(_ entry: Entry, replacedBy data: Data) async {
        guard entry.isNote, let before = storage.read(.base, entry.id.uuidString), before != data,
              !String(decoding: before, as: UTF8.self).allSatisfy(\.isWhitespace),
              Date().timeIntervalSince(lastSnapshot[entry.id] ?? .distantPast) > Self.snapshotInterval else { return }
        lastSnapshot[entry.id] = Date()
        try? await keep(before, of: entry.path, reason: "edit")
    }

    private func keep(_ data: Data, of path: String, reason: String) async throws {
        let now = Date().milliseconds
        let item = Snapshot(snapName: "\(now)_\(path.replacingOccurrences(of: "/", with: "__"))", noteId: path, savedAt: now, reason: reason)
        _ = try await remote.write(".history/\(item.snapName)", data, expecting: nil)
        var excess: [Snapshot] = []
        try await editList(".history/index.json", Snapshot.self) { items in
            items.append(item)
            excess = Array(items.filter { $0.noteId == path }.sorted { $0.savedAt > $1.savedAt }.dropFirst(Self.snapshotsKept))
            items.removeAll { excess.contains($0) }
        }
        for old in excess { try? await remote.remove(".history/\(old.snapName)", recursive: false) }
    }

    /// Earlier versions of a note, newest first. These live on the server only.
    public func history(of id: UUID) async throws -> [Snapshot] {
        guard let path = entry(id)?.path, let index = try await remote.read(".history/index.json") else { return [] }
        let items = (try? JSONDecoder().decode([Snapshot].self, from: index.data)) ?? []
        return items.filter { $0.noteId == path }.sorted { $0.savedAt > $1.savedAt }
    }

    public func text(of snapshot: Snapshot) async throws -> String { try await text(ofSnapshot: snapshot.snapName) }

    /// What a note said before an agent changed it.
    public func text(before event: ActivityEvent) async throws -> String {
        guard let name = event.before else { throw RemoteError.notFound }
        return try await text(ofSnapshot: name)
    }

    private func text(ofSnapshot name: String) async throws -> String {
        guard let file = try await remote.read(".history/\(name)") else { throw RemoteError.notFound }
        return String(decoding: file.data, as: UTF8.self)
    }

    /// Puts an earlier version back, keeping the current one as a version of its own.
    public func restore(_ snapshot: Snapshot, to id: UUID) async throws {
        let text = try await text(of: snapshot)
        guard let entry = entry(id) else { throw RemoteError.notFound }
        if let current = self.text(id), current != text, !current.allSatisfy(\.isWhitespace) {
            try await keep(Data(current.utf8), of: entry.path, reason: "restore")
            lastSnapshot[id] = Date()
        }
        try save(id, text: text)
    }

    // MARK: - 3. Tasks, bookmarks, review

    private func pushDocument(_ doc: Document) async throws {
        let path = ".deckle/\(doc.file)"
        for _ in 0..<5 {
            let current = try await remote.read(path)
            let mine = documents[doc]!
            var merged = mine
            if let current {
                guard let theirs = JSONValue.parse(current.data), doc.isValid(theirs) else {
                    // Damaged, or from a newer Deckle. Writing would lose it.
                    let message = "\(doc.rawValue.capitalized) on the server can't be read by this version of the app, so changes are being kept here."
                    if !state.notices.contains(where: { $0.message == message }) { notify(message) }
                    return
                }
                let base = storage.read(.data, doc.file + ".base").flatMap(JSONValue.parse)
                merged = doc.merge(base: base, mine: mine, theirs: theirs)
            }
            do {
                let version = try await remote.write(path, merged.data(), expecting: current?.modified ?? 0)
                try adopt(merged, version, for: doc, sent: mine)
                return
            } catch RemoteError.changed { continue }
        }
        throw RemoteError.offline("The server is busy. Trying again shortly.")
    }

    /// The server's copy is now `theirs`. Changes made here since `sent` are put on top.
    private func adopt(_ theirs: JSONValue, _ version: Int64, for doc: Document, sent: JSONValue?) throws {
        let mine = documents[doc]!
        let changed = sent != nil && mine != sent
        documents[doc] = changed ? doc.merge(base: sent, mine: mine, theirs: theirs) : theirs
        state.documents[doc] = .init(remote: version, isDirty: changed)
        try storage.write(.data, doc.file, documents[doc]!.data())
        if changed {
            try storage.write(.data, doc.file + ".base", theirs.data())
            again = true
        } else {
            storage.remove(.data, doc.file + ".base")
        }
        publishDocuments()
    }

    // MARK: - 4. What's new

    private func pull() async throws {
        let before = changes
        let tree = try await remote.tree("")
        // Something changed here while the list was on its way. It no longer
        // describes both sides, so send that first and ask again.
        guard changes == before else {
            again = true
            return
        }
        apply(tree)
        try storage.save(state)
        try await pullData()
        await fetchMissing()
    }

    private func apply(_ tree: [RemoteNode]) {
        var theirs: [String: (version: Int64, size: Int?)] = [:]
        var folders = Set<String>()
        func walk(_ nodes: [RemoteNode]) {
            for node in nodes {
                if node.kind == "folder" {
                    folders.insert(node.id)
                    walk(node.children ?? [])
                } else {
                    theirs[node.id] = (node.updatedAt ?? 0, node.size)
                }
            }
        }
        walk(tree)

        let known = Dictionary(state.entries.values.map { ($0.path, $0.id) }, uniquingKeysWith: { a, _ in a })
        // A rename keeps the modification time, so a file that vanished from one
        // place and turned up in another at the same version is the same file.
        // Recognising it keeps an open note open and saves fetching it again.
        var arrivals: [Int64: [String]] = [:]
        for (path, file) in theirs where known[path] == nil { arrivals[file.version, default: []].append(path) }
        var gone = state.entries.values.filter { theirs[$0.path] == nil }
        let departures = Dictionary(grouping: gone.filter { $0.remote != nil }, by: { $0.remote! })
        for (version, left) in departures {
            guard left.count == 1, let new = arrivals[version], new.count == 1, Paths.ext(left[0].path) == Paths.ext(new[0]) else { continue }
            state.entries[left[0].id]!.path = new[0]
            gone.removeAll { $0.id == left[0].id }
        }
        for entry in gone {
            if entry.isDirty {
                // Deleted there, changed here: the change brings it back.
                state.entries[entry.id]!.remote = nil
                folders.formUnion(Paths.ancestors(entry.path))
            } else {
                state.entries[entry.id] = nil
                storage.remove(.content, entry.id.uuidString)
                storage.remove(.base, entry.id.uuidString)
            }
        }

        let placed = Dictionary(state.entries.values.map { ($0.path, $0.id) }, uniquingKeysWith: { a, _ in a })
        for (path, file) in theirs {
            if let id = placed[path] {
                state.entries[id]!.size = file.size
                // A changed file still to be sent keeps the version it is based on.
                if state.entries[id]!.isDirty { continue }
                state.entries[id]!.remote = file.version
                state.entries[id]!.updatedAt = Date(milliseconds: file.version)
            } else {
                let entry = Entry(id: UUID(), path: path, updatedAt: Date(milliseconds: file.version), size: file.size,
                                  remote: file.version, cached: nil)
                state.entries[entry.id] = entry
            }
        }
        state.folders = folders
        publishFiles()
    }

    /// The files in `.deckle`, and the bin's index: whichever have changed.
    private func pullData() async throws {
        let listing = Dictionary(try await remote.list(".deckle").map { ($0.name, $0.lastModified ?? 0) }, uniquingKeysWith: { a, _ in a })
        for doc in Document.allCases {
            guard let version = listing[doc.file], version != state.documents[doc]?.remote,
                  state.documents[doc]?.isDirty != true, let file = try await remote.read(".deckle/\(doc.file)") else { continue }
            guard let json = JSONValue.parse(file.data), doc.isValid(json) else { continue }
            // An edit made while that was on its way is merged when it's pushed.
            if state.documents[doc]?.isDirty == true { again = true; continue }
            try adopt(json, file.modified, for: doc, sent: nil)
        }
        for name in ["activity.1.jsonl", "activity.jsonl", "runs.json"] {
            guard let version = listing[name], version != state.seen[name],
                  let file = try await remote.read(".deckle/\(name)") else { continue }
            try storage.write(.data, name, file.data)
            state.seen[name] = file.modified
        }
        publishLogs()

        let index = try await remote.stat(".trash/index.json")?.lastModified
        if index != state.seen["trash"] {
            let before = changes
            let file = try await remote.read(".trash/index.json")
            guard changes == before else { again = true; return }
            state.trash = file.flatMap { try? JSONDecoder().decode([TrashItem].self, from: $0.data) } ?? []
            state.seen["trash"] = file?.modified
            let names = Set(state.trash.map(\.trashName))
            for (name, entry) in state.trashed where !names.contains(name) {
                state.trashed[name] = nil
                if state.entries[entry.id] == nil { storage.remove(.content, entry.id.uuidString) }
            }
        }
    }

    /// Fetches every note, and other files up to the size limit, a few at a time.
    private func fetchMissing() async {
        var waiting = state.entries.values
            .filter { !$0.isCurrent && ($0.isNote || ($0.size ?? 0) <= offlineFileLimit) }
            // What's most likely to be opened comes first.
            .sorted { ($0.isNote ? 1 : 0, $0.updatedAt) < ($1.isNote ? 1 : 0, $1.updatedAt) }
            .map(\.id)
        if waiting.isEmpty { return }
        await withTaskGroup(of: Bool.self) { group in
            func next() {
                guard let id = waiting.popLast() else { return }
                group.addTask { (try? await self.download(id)) != nil }
            }
            for _ in 0..<4 { next() }
            var failures = 0
            for await ok in group {
                if !ok { failures += 1 }
                // One missing file is nothing; several in a row is a lost connection.
                if failures < 5 { next() }
            }
        }
        // Overviews and briefs show what their notes say.
        publishFiles()
    }

    func download(_ id: UUID) async throws {
        guard let entry = state.entries[id], !entry.isDirty else { return }
        guard let file = try await remote.read(entry.path) else { throw RemoteError.notFound }
        guard let now = state.entries[id], !now.isDirty, now.path == entry.path else { return }
        let changed = storage.read(.content, id.uuidString) != file.data
        try storage.write(.content, id.uuidString, file.data)
        state.entries[id]!.cached = file.modified
        state.entries[id]!.remote = file.modified
        state.entries[id]!.updatedAt = Date(milliseconds: file.modified)
        if changed { contentVersion[id, default: 0] += 1 }
    }
}
