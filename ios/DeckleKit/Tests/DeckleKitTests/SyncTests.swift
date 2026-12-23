import XCTest
@testable import DeckleKit

/// Two devices and one real Deckle server. `ios/scripts/test-kit.sh` starts the
/// server; without it these are skipped.
@MainActor
final class SyncTests: XCTestCase {
    /// A server connection that can be cut, or can lose the reply to a request
    /// that did go through.
    final class Connection: LibraryRemote, @unchecked Sendable {
        let server: DeckleServer
        var isDown = false
        /// Lose the reply to the nth write from now.
        var loseReplyAfter: Int?
        /// Runs once, just before the next upload reaches the server.
        var beforeWrite: (@MainActor () async -> Void)?
        var writes = 0

        init(_ server: DeckleServer) { self.server = server }

        private func ask<T>(_ body: () async throws -> T) async throws -> T {
            if isDown { throw RemoteError.offline("down") }
            return try await body()
        }

        private func change<T>(_ body: () async throws -> T) async throws -> T {
            let result = try await ask(body)
            writes += 1
            if let n = loseReplyAfter {
                loseReplyAfter = n > 0 ? n - 1 : nil
                if n == 0 { isDown = true; throw RemoteError.offline("lost") }
            }
            return result
        }

        func info() async throws -> ServerInfo { try await ask { try await server.info() } }
        func tree(_ p: String) async throws -> [RemoteNode] { try await ask { try await server.tree(p) } }
        func list(_ p: String) async throws -> [RemoteFile] { try await ask { try await server.list(p) } }
        func stat(_ p: String) async throws -> RemoteStat? { try await ask { try await server.stat(p) } }
        func read(_ p: String) async throws -> (data: Data, modified: Int64)? { try await ask { try await server.read(p) } }
        func write(_ p: String, _ d: Data, expecting: Int64?) async throws -> Int64 {
            if let hook = beforeWrite { beforeWrite = nil; await hook() }
            return try await change { try await server.write(p, d, expecting: expecting) }
        }
        func makeFolder(_ p: String) async throws { try await change { try await server.makeFolder(p) } }
        func move(_ a: String, to b: String) async throws { try await change { try await server.move(a, to: b) } }
        func remove(_ p: String, recursive: Bool) async throws { try await change { try await server.remove(p, recursive: recursive) } }
    }

    private var server: DeckleServer!
    private var folders: [URL] = []

    override func setUp() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let address = env["DECKLE_TEST_URL"].flatMap(URL.init(string:)) else { throw XCTSkip("No test server.") }
        server = DeckleServer(address: address, password: env["DECKLE_TEST_PASSWORD"])
        // These empty the library first, so make sure it is one meant for that.
        let info = try await server.info()
        guard info.name == "DeckleKit tests" else { return XCTFail("Refusing to empty “\(info.name)”.") }
        for item in try await server.list("") { try await server.remove(item.name, recursive: true) }
    }

    override func tearDown() async throws {
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
    }

    private func device() throws -> (Library, Connection) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("deckle-test-\(UUID().uuidString)")
        folders.append(folder)
        let connection = Connection(DeckleServer(address: server.address, password: ProcessInfo.processInfo.environment["DECKLE_TEST_PASSWORD"]))
        return (try Library(remote: connection, folder: folder), connection)
    }

    private func put(_ path: String, _ text: String) async throws { _ = try await server.write(path, Data(text.utf8), expecting: nil) }
    private func get(_ path: String) async throws -> String? { try await server.read(path).map { String(decoding: $0.data, as: UTF8.self) } }
    private func paths() async throws -> [String] {
        func walk(_ nodes: [RemoteNode]) -> [String] { nodes.flatMap { $0.kind == "folder" ? walk($0.children ?? []) : [$0.id] } }
        return walk(try await server.tree("")).sorted()
    }

    private func settled(_ library: Library, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(library.status, .idle, file: file, line: line)
        XCTAssertEqual(library.pendingChanges, 0, file: file, line: line)
    }

    private func text(_ library: Library, _ path: String) -> String? { library.entry(at: path).flatMap { library.text($0.id) } }

    // MARK: The basics

    func testBringsTheLibraryDownAndReadsItOffline() async throws {
        try await put("Welcome.md", "# Hello")
        try await put("Projects/Acme/data & more #1 (50%+).csv", "a,b")
        let (phone, link) = try device()
        await phone.sync()
        settled(phone)
        XCTAssertEqual(phone.root.folders.map(\.name), ["Projects"])
        link.isDown = true
        XCTAssertEqual(text(phone, "Welcome.md"), "# Hello")
        let file = try XCTUnwrap(phone.entry(at: "Projects/Acme/data & more #1 (50%+).csv"))
        let data = try await phone.contents(file.id)
        XCTAssertEqual(data, Data("a,b".utf8))
    }

    func testWorkDoneOfflineArrivesLater() async throws {
        try await put("Old.md", "old")
        try await put("Gone.md", "gone")
        try await put("Folder/In.md", "in")
        let (phone, link) = try device()
        await phone.sync()
        link.isDown = true

        let note = try phone.createNote(in: "Ideas/New", title: "Thought", text: "first")
        try phone.save(note.id, text: "first, then more")
        try phone.rename(note.id, to: "Better thought")
        let old = try XCTUnwrap(phone.entry(at: "Old.md"))
        try phone.save(old.id, text: "old, edited")
        try phone.rename(old.id, to: "Renamed")
        try phone.trash(XCTUnwrap(phone.entry(at: "Gone.md")).id)
        try phone.renameFolder("Folder", to: "Box")
        // A freed name can be used again straight away.
        _ = try phone.createNote(title: "Old", text: "a different note")
        await phone.sync()
        XCTAssertEqual(phone.status, .offline("down"))
        XCTAssertGreaterThan(phone.pendingChanges, 0)

        link.isDown = false
        await phone.sync()
        settled(phone)
        let all = try await paths()
        XCTAssertEqual(all, ["Box/In.md", "Ideas/New/Better thought.md", "Old.md", "Renamed.md"])
        let renamed = try await get("Renamed.md"), fresh = try await get("Old.md"), binned = try await get(".trash/Gone.md")
        XCTAssertEqual(renamed, "old, edited")
        XCTAssertEqual(fresh, "a different note")
        XCTAssertEqual(binned, "gone")
        // Renaming kept its identity.
        XCTAssertEqual(phone.entry(at: "Renamed.md")?.id, old.id)
        XCTAssertEqual(phone.notices, [])
    }

    func testUnsentWorkSurvivesARestart() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("deckle-test-\(UUID().uuidString)")
        folders.append(folder)
        var phone = try Library(remote: server, folder: folder)
        let note = try phone.createNote(title: "N", text: "one")
        await phone.sync()
        try phone.save(note.id, text: "two")
        try phone.addTask(TaskDraft(title: "Later"))
        phone = try Library(remote: server, folder: folder)
        XCTAssertEqual(phone.text(note.id), "two")
        XCTAssertEqual(phone.pendingChanges, 2)
        await phone.sync()
        settled(phone)
        let there = try await get("N.md")
        XCTAssertEqual(there, "two")
    }

    // MARK: Two devices

    func testMergesEditsToDifferentPartsOfANote() async throws {
        try await put("N.md", "# N\n\nalpha\nbeta\ngamma\n")
        let (phone, _) = try device(), (tablet, _) = try device()
        await phone.sync(); await tablet.sync()
        try phone.save(XCTUnwrap(phone.entry(at: "N.md")).id, text: "# N\n\nALPHA\nbeta\ngamma\n")
        try tablet.save(XCTUnwrap(tablet.entry(at: "N.md")).id, text: "# N\n\nalpha\nbeta\ngamma\ndelta\n")
        await phone.sync(); await tablet.sync(); await phone.sync()
        settled(phone); settled(tablet)
        XCTAssertEqual(text(phone, "N.md"), "# N\n\nALPHA\nbeta\ngamma\ndelta\n")
        XCTAssertEqual(text(tablet, "N.md"), text(phone, "N.md"))
        XCTAssertEqual(tablet.notices, [])
    }

    func testKeepsBothWhenTheSameLineChanged() async throws {
        try await put("N.md", "one\n")
        let (phone, _) = try device(), (tablet, _) = try device()
        await phone.sync(); await tablet.sync()
        try phone.save(XCTUnwrap(phone.entry(at: "N.md")).id, text: "phone\n")
        try tablet.save(XCTUnwrap(tablet.entry(at: "N.md")).id, text: "tablet\n")
        await phone.sync(); await tablet.sync()
        settled(tablet)
        XCTAssertEqual(tablet.notices.count, 1)
        let kept = try await get("N.md"), copy = try await get("N (from this device).md")
        XCTAssertEqual(kept, "phone\n")
        XCTAssertEqual(copy, "tablet\n")
        XCTAssertEqual(text(tablet, "N.md"), "phone\n")
    }

    func testTwoNewNotesWithOneNameAreBothKept() async throws {
        let (phone, _) = try device(), (tablet, _) = try device()
        _ = try phone.createNote(text: "phone")
        _ = try tablet.createNote(text: "tablet")
        await phone.sync(); await tablet.sync()
        settled(tablet)
        let first = try await get("Untitled.md"), second = try await get("Untitled 1.md")
        XCTAssertEqual([first, second], ["phone", "tablet"])
    }

    func testTodaysNoteMadeOnTwoDevicesBecomesOne() async throws {
        let (phone, _) = try device(), (tablet, _) = try device()
        for (device, line) in [(phone, "from the phone"), (tablet, "from the tablet")] {
            let note = try device.dailyNote()
            try device.save(note.id, text: device.text(note.id)! + line + "\n")
        }
        await phone.sync(); await tablet.sync()
        settled(tablet)
        let all = try await paths()
        XCTAssertEqual(all, ["Journal/\(Days.today()).md"])
        let note = try await get(all[0])!
        XCTAssertTrue(note.contains("from the phone") && note.contains("from the tablet"), note)
    }

    func testAnEditOutlivesADeletionElsewhere() async throws {
        try await put("N.md", "one")
        let (phone, _) = try device(), (tablet, _) = try device()
        await phone.sync(); await tablet.sync()
        try tablet.save(XCTUnwrap(tablet.entry(at: "N.md")).id, text: "still wanted")
        try phone.trash(XCTUnwrap(phone.entry(at: "N.md")).id)
        await phone.sync(); await tablet.sync()
        settled(tablet)
        let there = try await get("N.md")
        XCTAssertEqual(there, "still wanted")
    }

    func testFollowsAMoveMadeElsewhere() async throws {
        try await put("N.md", "one")
        let (phone, _) = try device()
        await phone.sync()
        let id = try XCTUnwrap(phone.entry(at: "N.md")).id
        try await server.move("N.md", to: "Archive/M.md")
        await phone.sync()
        XCTAssertEqual(phone.entry(id)?.path, "Archive/M.md")
        XCTAssertEqual(phone.text(id), "one")
    }

    func testAFolderDeletedHereKeepsWhatWasAddedThere() async throws {
        try await put("F/a.md", "a")
        let (phone, _) = try device()
        await phone.sync()
        try phone.trashFolder("F")
        try await put("F/new.md", "new")
        await phone.sync()
        settled(phone)
        let all = try await paths()
        XCTAssertEqual(all, ["F/new.md"])
        XCTAssertEqual(phone.notices.count, 1)
        XCTAssertEqual(phone.trash.map(\.originalPath), ["F/a.md"])
    }

    func testDestinationTakenOnTheServer() async throws {
        try await put("A.md", "a")
        let (phone, _) = try device()
        await phone.sync()
        try phone.rename(XCTUnwrap(phone.entry(at: "A.md")).id, to: "B")
        try await put("B.md", "someone else's")
        await phone.sync()
        settled(phone)
        let theirs = try await get("B.md"), ours = try await get("B 1.md")
        XCTAssertEqual([theirs, ours], ["someone else's", "a"])
        XCTAssertEqual(text(phone, "B 1.md"), "a")
    }

    // MARK: Recycle bin

    func testBinAndRestore() async throws {
        try await put("P/N.md", "one")
        let (phone, link) = try device()
        await phone.sync()
        link.isDown = true
        let id = try XCTUnwrap(phone.entry(at: "P/N.md")).id
        try phone.save(id, text: "edited, then binned")
        try phone.trash(id)
        link.isDown = false
        await phone.sync()
        settled(phone)
        let (tablet, _) = try device()
        await tablet.sync()
        XCTAssertEqual(tablet.trash.map(\.originalPath), ["P/N.md"])
        try tablet.restore(tablet.trash[0])
        await tablet.sync()
        settled(tablet)
        let back = try await get("P/N.md"), index = try await get(".trash/index.json")
        XCTAssertEqual(back, "edited, then binned")
        XCTAssertEqual(JSONValue.parse(Data(index!.utf8))?.array?.count, 0)
        XCTAssertEqual(text(tablet, "P/N.md"), "edited, then binned")
        await phone.sync()
        XCTAssertEqual(phone.trash, [])
    }

    func testBinAndRestoreWithoutEverConnecting() async throws {
        let (phone, link) = try device()
        link.isDown = true
        let note = try phone.createNote(title: "N", text: "mine")
        try phone.trash(note.id)
        try phone.restore(phone.trash[0])
        XCTAssertEqual(phone.text(note.id), "mine")
        try phone.save(note.id, text: "mine, edited")
        link.isDown = false
        await phone.sync()
        settled(phone)
        let there = try await get("N.md")
        XCTAssertEqual(there, "mine, edited")
        XCTAssertEqual(phone.notices, [])
    }

    func testEmptyingTheBinLeavesWhatWasNotShown() async throws {
        try await put("A.md", "a")
        try await put("B.md", "b")
        let (phone, _) = try device(), (tablet, _) = try device()
        await phone.sync(); await tablet.sync()
        try phone.trash(XCTUnwrap(phone.entry(at: "A.md")).id)
        await phone.sync()
        try tablet.trash(XCTUnwrap(tablet.entry(at: "B.md")).id)
        await tablet.sync()
        try phone.erase(phone.trash)
        await phone.sync()
        settled(phone)
        XCTAssertEqual(phone.trash.map(\.originalPath), ["B.md"])
    }

    // MARK: Interruptions

    /// Cuts the connection after each write in turn, with the reply lost, and
    /// checks the end result is the same as if it had all gone smoothly.
    func testLosingAnyReplyChangesNothing() async throws {
        for n in 0..<40 {
            for item in try await server.list("") { try await server.remove(item.name, recursive: true) }
            try await put("Edit.md", "one\n")
            try await put("Move.md", "move")
            try await put("Bin.md", "bin")
            try await put("Projects/P/Briefs/2026-12-01 B/Brief.md", "---\nstatus: blocked\ntitle: B\n---\n\n# B\n")
            let (phone, link) = try device()
            await phone.sync()
            try phone.save(XCTUnwrap(phone.entry(at: "Edit.md")).id, text: "one\ntwo\n")
            let moving = try XCTUnwrap(phone.entry(at: "Move.md"))
            try phone.save(moving.id, text: "moved")
            try phone.move(moving.id, toFolder: "Elsewhere")
            let binning = try XCTUnwrap(phone.entry(at: "Bin.md"))
            try phone.save(binning.id, text: "bin, edited")
            try phone.trash(binning.id)
            _ = try phone.createNote(title: "New", text: "new")
            try phone.addTask(TaskDraft(title: "Task"))
            try phone.perform(.answer("Yes"), on: XCTUnwrap(phone.briefs.first))

            link.loseReplyAfter = n
            await phone.sync()
            let interrupted = link.isDown
            link.isDown = false
            await phone.sync()
            settled(phone)
            XCTAssertEqual(phone.notices, [], "after \(n)")

            let all = try await paths()
            XCTAssertEqual(all.filter { !$0.hasPrefix("Projects") }, ["Edit.md", "Elsewhere/Move.md", "New.md"], "after \(n)")
            let edit = try await get("Edit.md"), move = try await get("Elsewhere/Move.md"), bin = try await get(".trash/Bin.md")
            XCTAssertEqual([edit, move, bin], ["one\ntwo\n", "moved", "bin, edited"], "after \(n)")
            let index = try await get(".trash/index.json")
            XCTAssertEqual(JSONValue.parse(Data(index!.utf8))?.array?.count, 1, "after \(n)")
            let tasks = try await get(".deckle/tasks.json")
            XCTAssertEqual(JSONValue.parse(Data(tasks!.utf8))?["tasks"]?.array?.count, 1, "after \(n)")
            let brief = try await get("Projects/P/Briefs/2026-12-01 B/Brief.md"), run = try await get("Projects/P/Briefs/2026-12-01 B/Run.md")
            XCTAssertTrue(brief!.contains("status: queued"), "after \(n)")
            XCTAssertEqual(run!.components(separatedBy: "**Answer:** Yes").count, 2, "after \(n)")
            if !interrupted { XCTAssertGreaterThan(n, 10); return }
        }
        XCTFail("Never ran out of writes to interrupt.")
    }

    func testTypingWhileItUploads() async throws {
        let (phone, link) = try device()
        let note = try phone.createNote(title: "N", text: "one")
        link.beforeWrite = { try? phone.save(note.id, text: "one two") }
        await phone.sync()
        settled(phone)
        let there = try await get("N.md")
        XCTAssertEqual(there, "one two")
        XCTAssertEqual(phone.text(note.id), "one two")
    }

    func testMovingAndDeletingWhileItUploads() async throws {
        let (phone, link) = try device()
        let note = try phone.createNote(title: "N", text: "one")
        link.beforeWrite = { try? phone.rename(note.id, to: "M") }
        await phone.sync()
        settled(phone)
        var all = try await paths()
        XCTAssertEqual(all, ["M.md"])

        let other = try phone.createNote(title: "O", text: "two")
        link.beforeWrite = { try? phone.trash(other.id) }
        await phone.sync()
        settled(phone)
        all = try await paths()
        XCTAssertEqual(all, ["M.md"])
        XCTAssertEqual(phone.trash.map(\.originalPath), ["O.md"])
    }

    func testAnotherDeviceSavesInTheSameInstant() async throws {
        try await put("N.md", "a\nb\nc\n")
        let (phone, link) = try device()
        await phone.sync()
        try phone.save(XCTUnwrap(phone.entry(at: "N.md")).id, text: "A\nb\nc\n")
        link.beforeWrite = { try? await self.put("N.md", "a\nb\nC\n") }
        await phone.sync()
        settled(phone)
        let there = try await get("N.md")
        XCTAssertEqual(there, "A\nb\nC\n")
    }

    // MARK: Tasks, bookmarks, agents

    func testTasksFromTwoDevicesAndTheWebMerge() async throws {
        try await put(".deckle/tasks.json", #"{"version":1,"tasks":[{"id":"a","title":"A","due":null,"priority":4,"projectId":null,"recurrence":null,"completedAt":null,"createdAt":1,"future":"kept"}],"projects":[],"labels":["x"]}"#)
        let (phone, _) = try device(), (tablet, _) = try device()
        await phone.sync(); await tablet.sync()
        try phone.toggleTask(phone.planner.tasks[0])
        try phone.addTask(TaskDraft(title: "From  the phone", due: "2026-12-24"))
        var draft = TaskDraft(tablet.planner.tasks[0])
        draft.title = "A, renamed"
        try tablet.updateTask("a", draft)
        try tablet.addComment("note", to: "a")
        await phone.sync(); await tablet.sync(); await phone.sync()
        settled(phone); settled(tablet)
        XCTAssertEqual(phone.planner, tablet.planner)
        let a = try XCTUnwrap(phone.planner.tasks.first { $0.id == "a" })
        XCTAssertEqual(a.title, "A, renamed")
        XCTAssertNotNil(a.completedAt)
        XCTAssertEqual(a.comments.map(\.body), ["note"])
        XCTAssertEqual(phone.planner.open.map(\.title), ["From the phone"])
        let raw = try await get(".deckle/tasks.json")!
        XCTAssertTrue(raw.contains("\"future\"") && raw.contains("\"labels\""), "fields it doesn't know were dropped")
    }

    func testNeverWritesOverATasksFileItCannotRead() async throws {
        let future = #"{"version":2,"items":[1]}"#
        try await put(".deckle/tasks.json", future)
        let (phone, _) = try device()
        await phone.sync()
        try phone.addTask(TaskDraft(title: "T"))
        await phone.sync()
        let there = try await get(".deckle/tasks.json")
        XCTAssertEqual(there, future)
        XCTAssertEqual(phone.notices.count, 1)
        XCTAssertEqual(phone.planner.open.count, 1)
    }

    func testADecisionThatCameTooLateIsReported() async throws {
        let path = "Projects/P/Briefs/2026-12-01 B/Brief.md"
        try await put(path, "---\nstatus: queued\ntitle: B\n---\n\n# B\n")
        let (phone, link) = try device()
        await phone.sync()
        link.isDown = true
        try phone.perform(.toDraft, on: XCTUnwrap(phone.briefs.first))
        XCTAssertEqual(phone.briefs.first?.status, .draft)
        // An agent finished it in the meantime.
        try await put(path, "---\nstatus: review\ntitle: B\n---\n\n# B\n")
        link.isDown = false
        await phone.sync()
        settled(phone)
        XCTAssertEqual(phone.briefs.first?.status, .review)
        XCTAssertEqual(phone.notices.count, 1)
    }

    func testMakesABriefAnAgentCanRead() async throws {
        try await put("Projects/Acme/Overview.md", "---\nstatus: active\nsummary: Things\ntags: [a, b]\n---\n\n# Acme\n")
        let (phone, _) = try device()
        await phone.sync()
        XCTAssertEqual(phone.projects.first?.summary, "Things")
        var new = NewBrief()
        new.project = "Acme"
        new.title = "Check the: numbers"
        new.instructions = "Please."
        new.outputs = ["xlsx"]
        new.repeats = .weekly
        new.files = [ImportFile(path: "in/data.csv", data: Data("1".utf8))]
        let id = try phone.createBrief(new)
        await phone.sync()
        settled(phone)
        let brief = try XCTUnwrap(phone.briefs.first)
        XCTAssertEqual(brief.id, id)
        XCTAssertEqual(brief.title, "Check the: numbers")
        XCTAssertEqual(brief.status, .queued)
        XCTAssertEqual(brief.context.map(\.name), ["data.csv"])
        let text = try await get(brief.briefPath)!
        XCTAssertTrue(text.contains("priority: 3\n") && text.contains("outputs: [xlsx]"), text)
    }

    func testReviewsAnAgentsWork() async throws {
        let now = Date().milliseconds
        let lines = (1...3).map { #"{"id":"e\#($0)","at":\#(now + Int64($0)),"actor":"hermes","action":"created","kind":"note","path":"N\#($0).md"}"# }
        try await put(".deckle/activity.jsonl", lines.joined(separator: "\n") + "\n{torn")
        let (phone, _) = try device()
        await phone.sync()
        XCTAssertEqual(phone.activity.map(\.id), ["e3", "e2", "e1"])
        try phone.setReviewed(phone.activity[0], true)
        XCTAssertEqual(phone.pendingReview.map(\.id), ["e2", "e1"])
        try phone.reviewAll()
        XCTAssertEqual(phone.pendingReview, [])
        try phone.setReviewed(phone.activity[1], false)
        XCTAssertEqual(phone.pendingReview.map(\.id), ["e2"])
        await phone.sync()
        settled(phone)
    }

    func testKeepsVersionsAndRestoresOne() async throws {
        try await put("N.md", "one")
        let (phone, _) = try device()
        await phone.sync()
        let id = try XCTUnwrap(phone.entry(at: "N.md")).id
        try phone.save(id, text: "two")
        await phone.sync()
        var versions = try await phone.history(of: id)
        XCTAssertEqual(versions.count, 1)
        try phone.rename(id, to: "M")
        await phone.sync()
        versions = try await phone.history(of: id)
        XCTAssertEqual(versions.count, 1, "history didn't follow the rename")
        try await phone.restore(versions[0], to: id)
        await phone.sync()
        let there = try await get("M.md")
        XCTAssertEqual(there, "one")
        versions = try await phone.history(of: id)
        XCTAssertEqual(versions.map(\.reason), ["restore", "edit"])
    }

    func testAttachesAndSearches() async throws {
        let (phone, _) = try device()
        let note = try phone.createNote(in: "P", title: "Trip", text: "Café by the harbour, see [[Packing]]")
        let packing = try phone.createNote(title: "Packing", text: "socks")
        let markdown = try phone.attach(Data([1, 2, 3]), name: "photo [1].jpg", to: note.id)
        XCTAssertEqual(markdown, "![photo -1-](Attachments/photo%20-1-.jpg)")
        XCTAssertEqual(phone.search("cafe harbour").map(\.id), [note.id])
        XCTAssertEqual(phone.search("trip nothing").count, 0)
        XCTAssertEqual(phone.backlinks(to: packing.id).map(\.id), [note.id])
        await phone.sync()
        settled(phone)
        let photo = try await server.read("P/Attachments/photo -1-.jpg")
        XCTAssertEqual(photo?.data, Data([1, 2, 3]))
    }

    func testWrongPassword() async throws {
        let bad = DeckleServer(address: server.address, password: "wrong")
        do {
            _ = try await bad.info()
            XCTFail("Signed in with the wrong password.")
        } catch {
            XCTAssertEqual(error as? RemoteError, .wrongPassword)
        }
    }
}
