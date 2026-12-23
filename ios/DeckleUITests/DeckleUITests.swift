import XCTest

/// Drives the real app against a real server (`ios/scripts/demo-server.mjs`),
/// starting from the connect screen as a person would.
@MainActor
final class DeckleUITests: XCTestCase {
    private var app: XCUIApplication!
    private let environment = ProcessInfo.processInfo.environment
    private static let british = ["-AppleLocale", "en_GB", "-AppleLanguages", "(en-GB)"]
    private struct Missing: Error, CustomStringConvertible { let description: String }
    private var port: Int { Int(environment["DECKLE_DEMO_PORT"] ?? "") ?? 8095 }

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    // MARK: Tests

    /// Everything a phone does on a train: read, write and tick things off with
    /// no server, then have it all arrive once there is one again.
    func testWorksOfflineAndSyncsLater() async throws {
        try launch()
        try await control("offline")

        app.tabBars.buttons["Tasks"].tap()
        let quick = app.textFields["quick-add"]
        try wait(quick)
        quick.tap()
        quick.typeText("Buy oat milk\n")
        try wait(app.staticTexts["Buy oat milk"])

        app.tabBars.buttons["Notes"].tap()
        try wait(app.navigationBars.buttons["New"]).tap()
        try wait(app.buttons["New note"]).tap()
        let editor = app.textViews["editor"]
        try wait(editor)
        editor.typeText("# Written on a train\nNo signal here.\n- first\nsecond\n")
        app.navigationBars.buttons["Done"].tap()
        try wait(app.navigationBars["Written on a train"])
        try wait(app.staticTexts["No signal here."])
        back()
        app.swipeDown()
        try wait(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Working offline'")).firstMatch)
        shot("offline")

        try await control("online")
        try await waitForFile("Written on a train.md", containing: "- first\n- second")
        try await waitForFile(".deckle/tasks.json", containing: "Buy oat milk")
    }

    /// Opens every screen, checks what should be on it, and photographs it.
    func testEveryScreen() async throws {
        try launch(screenshotsConnect: true)
        shot("notes")

        app.staticTexts["Welcome"].firstMatch.tap()
        try wait(app.navigationBars["Welcome"])
        shot("note")
        app.navigationBars.buttons["Edit"].tap()
        try wait(app.textViews["editor"])
        shot("editor")
        app.navigationBars.buttons["Done"].tap()
        back()

        app.tabBars.buttons["Tasks"].tap()
        try wait(app.staticTexts["Send invoice #42"])
        shot("tasks")
        app.staticTexts["Send invoice #42"].tap()
        try wait(app.navigationBars["Task"])
        shot("task")
        app.navigationBars.buttons["Cancel"].tap()

        app.tabBars.buttons["Agents"].tap()
        let blocked = app.staticTexts["Check the grant rules"].firstMatch
        try wait(blocked)
        shot("agents")
        blocked.tap()
        try wait(app.buttons["Answer"]).tap()
        let answer = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Your answer'")).firstMatch
        try wait(answer)
        answer.typeText("Yes, it was topped up in 2023.")
        app.navigationBars.buttons["Send"].tap()
        try wait(app.staticTexts["Queued"].firstMatch)
        back()
        try wait(app.staticTexts["Compare the heat pump quotes"].firstMatch).tap()
        try wait(app.buttons["Approve"])
        shot("brief")
        app.staticTexts["Recommendation.pdf"].firstMatch.tap()
        try wait(app.navigationBars["Recommendation.pdf"])
        try await Task.sleep(for: .seconds(2))
        shot("file")
        back()
        back()
        app.segmentedControls.buttons.element(boundBy: 1).tap()
        try wait(app.buttons["Compare"].firstMatch.exists ? app.buttons["Compare"].firstMatch : app.buttons["Everything"])
        shot("activity")
        app.navigationBars.buttons["New brief"].tap()
        try wait(app.navigationBars["New brief"])
        shot("new-brief")
        app.navigationBars.buttons["Cancel"].tap()

        app.tabBars.buttons["Saved"].tap()
        try wait(app.navigationBars["Saved"])
        shot("saved")

        app.tabBars.buttons["Search"].tap()
        let search = app.searchFields.firstMatch
        try wait(search).tap()
        search.typeText("warranty")
        try wait(app.staticTexts["Findings"].firstMatch)
        shot("search")

        app.terminate()
        app.launchArguments = ["-appearance", "dark"] + Self.british
        app.launch()
        try wait(app.buttons["Projects"].firstMatch).tap()
        try wait(app.staticTexts["Home energy upgrade"].firstMatch)
        shot("projects-dark")
        app.staticTexts["Home energy upgrade"].firstMatch.tap()
        try wait(app.staticTexts["Findings"].firstMatch)
        shot("project-dark")
        app.staticTexts["Findings"].firstMatch.tap()
        try wait(app.navigationBars["Findings"])
        try await Task.sleep(for: .seconds(1))
        shot("note-dark")
        back()
        back()
        back()
        app.navigationBars.buttons["Settings"].tap()
        try wait(app.navigationBars["Settings"])
        shot("settings-dark")
    }

    /// The sidebar and the page side by side on an iPad.
    func testiPad() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only on an iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        try launch()
        app.staticTexts["Findings"].firstMatch.tap()
        try wait(app.navigationBars["Findings"])
        shot("ipad")
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: Helpers

    /// Opens the app, connecting to the demo server if it isn't already.
    private func launch(screenshotsConnect: Bool = false) throws {
        app.launchArguments = ["-appearance", "light"] + Self.british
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
        try wait(app.staticTexts["Welcome"].firstMatch, 60)
        // iOS offers to keep the password; the demo's isn't worth keeping.
        let later = app.buttons["Not Now"]
        if later.waitForExistence(timeout: 2) { later.tap() }
    }

    @discardableResult
    private func wait(_ element: XCUIElement, _ seconds: TimeInterval = 15, line: UInt = #line) throws -> XCUIElement {
        if !element.waitForExistence(timeout: seconds) {
            shot("failure")
            throw Missing(description: "Line \(line): \(element) didn't appear.\n\(app.debugDescription)")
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
