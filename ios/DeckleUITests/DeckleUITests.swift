import XCTest

/// Drives the real app against a real server (`ios/scripts/demo-server.mjs`),
/// starting from the connect screen as a person would.
@MainActor
final class DeckleUITests: XCTestCase {
    private var app: XCUIApplication!
    private let environment = ProcessInfo.processInfo.environment
    private var port: Int { Int(environment["DECKLE_DEMO_PORT"] ?? "") ?? 8095 }

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    // MARK: Tests

    /// Everything a phone does on a train: read, write and tick things off with
    /// no server, then have it all arrive once there is one again.
    func testWorksOfflineAndSyncsLater() async throws {
        launch()
        try await control("offline")

        app.tabBars.buttons["Tasks"].tap()
        let quick = app.textFields["quick-add"]
        wait(quick)
        quick.tap()
        quick.typeText("Buy oat milk\n")
        wait(app.staticTexts["Buy oat milk"])

        app.tabBars.buttons["Notes"].tap()
        wait(app.navigationBars.buttons["New"]).tap()
        wait(app.buttons["New note"]).tap()
        let editor = app.textViews["editor"]
        wait(editor)
        editor.typeText("# Written on a train\nNo signal here.\n- first\nsecond\n")
        app.navigationBars.buttons["Done"].tap()
        wait(app.navigationBars["Written on a train"])
        wait(app.staticTexts["No signal here."])
        back()
        app.swipeDown()
        wait(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Working offline'")).firstMatch)
        shot("offline")

        try await control("online")
        try await waitForFile("Written on a train.md", containing: "- first\n- second")
        try await waitForFile(".deckle/tasks.json", containing: "Buy oat milk")
    }

    /// Opens every screen, checks what should be on it, and photographs it.
    func testEveryScreen() async throws {
        launch(screenshotsConnect: true)
        shot("notes")

        app.staticTexts["Welcome"].firstMatch.tap()
        wait(app.navigationBars["Welcome"])
        shot("note")
        app.navigationBars.buttons["Edit"].tap()
        wait(app.textViews["editor"])
        shot("editor")
        app.navigationBars.buttons["Done"].tap()
        back()

        app.tabBars.buttons["Tasks"].tap()
        wait(app.staticTexts["Send invoice #42"])
        shot("tasks")
        app.staticTexts["Send invoice #42"].tap()
        wait(app.navigationBars["Task"])
        shot("task")
        app.navigationBars.buttons["Cancel"].tap()

        app.tabBars.buttons["Agents"].tap()
        let blocked = app.staticTexts["Check the grant rules"].firstMatch
        wait(blocked)
        shot("agents")
        blocked.tap()
        wait(app.buttons["Answer"]).tap()
        let answer = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Your answer'")).firstMatch
        wait(answer)
        answer.typeText("Yes, it was topped up in 2023.")
        app.navigationBars.buttons["Send"].tap()
        wait(app.staticTexts["Queued"].firstMatch)
        back()
        wait(app.staticTexts["Compare the heat pump quotes"].firstMatch).tap()
        wait(app.buttons["Approve"])
        shot("brief")
        app.staticTexts["Recommendation.pdf"].firstMatch.tap()
        wait(app.navigationBars["Recommendation.pdf"])
        try await Task.sleep(for: .seconds(2))
        shot("file")
        back()
        back()
        app.segmentedControls.buttons.element(boundBy: 1).tap()
        wait(app.buttons["Compare"].firstMatch.exists ? app.buttons["Compare"].firstMatch : app.buttons["Everything"])
        shot("activity")
        app.navigationBars.buttons["New brief"].tap()
        wait(app.navigationBars["New brief"])
        shot("new-brief")
        app.navigationBars.buttons["Cancel"].tap()

        app.tabBars.buttons["Saved"].tap()
        wait(app.navigationBars["Saved"])
        shot("saved")

        app.tabBars.buttons["Search"].tap()
        let search = app.searchFields.firstMatch
        wait(search).tap()
        search.typeText("warranty")
        wait(app.staticTexts["Findings"].firstMatch)
        shot("search")

        app.terminate()
        app.launchArguments = ["-appearance", "dark"]
        app.launch()
        wait(app.buttons["Projects"].firstMatch).tap()
        wait(app.staticTexts["Home energy upgrade"].firstMatch)
        shot("projects-dark")
        app.staticTexts["Home energy upgrade"].firstMatch.tap()
        wait(app.staticTexts["Findings"].firstMatch)
        shot("project-dark")
        app.staticTexts["Findings"].firstMatch.tap()
        wait(app.navigationBars["Findings"])
        try await Task.sleep(for: .seconds(1))
        shot("note-dark")
        back()
        back()
        back()
        app.navigationBars.buttons["Settings"].tap()
        wait(app.navigationBars["Settings"])
        shot("settings-dark")
    }

    /// The sidebar and the page side by side on an iPad.
    func testiPad() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only on an iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        app.staticTexts["Welcome"].firstMatch.tap()
        wait(app.navigationBars["Welcome"])
        shot("ipad")
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: Helpers

    /// Opens the app, connecting to the demo server if it isn't already.
    private func launch(screenshotsConnect: Bool = false) {
        app.launchArguments = ["-appearance", "light"]
        app.launch()
        let address = app.textFields["address"]
        if address.waitForExistence(timeout: 5) {
            address.tap()
            if let text = address.value as? String, text.contains("127") {} else { address.typeText("http://127.0.0.1:\(port)") }
            app.secureTextFields["password"].tap()
            app.secureTextFields["password"].typeText("demo-password")
            if screenshotsConnect { shot("connect") }
            app.buttons["Connect"].tap()
        }
        wait(app.staticTexts["Welcome"].firstMatch, 60)
        // iOS offers to keep the password; the demo's isn't worth keeping.
        let later = app.buttons["Not Now"]
        if later.waitForExistence(timeout: 2) { later.tap() }
    }

    @discardableResult
    private func wait(_ element: XCUIElement, _ seconds: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        if !element.waitForExistence(timeout: seconds) {
            shot("failure")
            XCTFail("\(element) didn't appear.\n\(app.debugDescription)", file: file, line: line)
        }
        return element
    }

    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    private func shot(_ name: String) {
        // Let the last animation finish.
        Thread.sleep(forTimeInterval: 0.8)
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = environment["DECKLE_SCREENSHOTS"] {
            try? image.pngRepresentation.write(to: URL(filePath: folder).appending(path: "\(name).png"))
        }
    }

    @discardableResult
    private func control(_ path: String) async throws -> String? {
        let url = URL(string: "http://127.0.0.1:\(port + 1)/\(path)")!
        let (data, response) = try await URLSession.shared.data(from: url)
        return (response as? HTTPURLResponse)?.statusCode == 200 ? String(decoding: data, as: UTF8.self) : nil
    }

    private func waitForFile(_ path: String, containing text: String) async throws {
        var found: String?
        for _ in 0..<60 {
            found = try await control("read?path=\(path.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)")
            if found?.contains(text) == true { return }
            try await Task.sleep(for: .seconds(1))
        }
        shot("failure")
        XCTFail("\(path) on the server is \(found ?? "missing"), without “\(text)”")
    }
}
