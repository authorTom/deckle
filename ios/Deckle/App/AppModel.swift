import BackgroundTasks
import CryptoKit
import Network
import Observation
import SwiftUI
import UserNotifications
import DeckleKit

/// Which server the app is connected to, and when it syncs.
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()
    static let refreshTask = "net.redacre.deckle.sync"

    private(set) var library: Library?
    private(set) var address: URL?
    var tab = Tab.notes
    /// Set to open something from outside the screen that shows it.
    var opening: Route?
    /// A note just made, which opens ready to type in.
    var startEditing: UUID?

    enum Tab: Hashable { case notes, tasks, agents, saved, search }

    private var server: DeckleServer?
    private var pending: Task<Void, Never>?
    private var live: Task<Void, Never>?
    private let network = NWPathMonitor()
    private var isActive = false

    private init() {
        if let saved = UserDefaults.standard.url(forKey: "server") {
            do { try open(saved, password: Keychain.password(for: saved.absoluteString)) }
            catch { NSLog("Deckle: couldn't open the library: \(error)") }
        }
        network.pathUpdateHandler = { path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in AppModel.shared.syncIfActive() }
        }
        network.start(queue: .global(qos: .utility))
    }

    // MARK: Connecting

    /// Signs in, then keeps the address and password for next time.
    func connect(to address: URL, password: String) async throws {
        let password = password.isEmpty ? nil : password
        _ = try await DeckleServer(address: address, password: password).info()
        Keychain.set(password, for: address.absoluteString)
        UserDefaults.standard.set(address, forKey: "server")
        try open(address, password: password)
        resume()
    }

    private func open(_ address: URL, password: String?) throws {
        let server = DeckleServer(address: address, password: password, client: Self.deviceID)
        let library = try Library(remote: server, folder: Self.folder(for: address), offlineFileLimit: Self.offlineLimit)
        library.onChange = { [weak self] in self?.syncSoon() }
        self.address = address
        self.server = server
        self.library = library
    }

    /// Forgets the server and removes its library from this device. The server keeps everything.
    func disconnect() async {
        pause()
        pending?.cancel()
        await server?.signOut()
        if let address {
            Keychain.set(nil, for: address.absoluteString)
            try? FileManager.default.removeItem(at: Self.folder(for: address))
        }
        UserDefaults.standard.removeObject(forKey: "server")
        library = nil
        server = nil
        address = nil
        tab = .notes
    }

    private static func folder(for address: URL) -> URL {
        let name = SHA256.hash(data: Data(address.absoluteString.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory.appending(path: "Libraries/\(name)")
    }

    private static var deviceID: String {
        if let id = UserDefaults.standard.string(forKey: "device") { return id }
        let id = "ios-\(UUID().uuidString)"
        UserDefaults.standard.set(id, forKey: "device")
        return id
    }

    /// The largest file kept for offline use, besides notes.
    static var offlineLimit: Int {
        get { UserDefaults.standard.object(forKey: "offlineLimit") as? Int ?? 20_000_000 }
        set {
            UserDefaults.standard.set(newValue, forKey: "offlineLimit")
            shared.library?.offlineFileLimit = newValue
        }
    }

    // MARK: Syncing

    func sync() async {
        guard let library else { return }
        pending?.cancel()
        await library.sync()
        updateBadge()
    }

    /// A moment after the last change, so a sentence is one upload rather than thirty.
    private func syncSoon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(1.5))
            // Past this point the sync runs to the end even if another change arrives.
            guard !Task.isCancelled else { return }
            Task { await library?.sync(); updateBadge() }
        }
    }

    private func syncIfActive() {
        if isActive { Task { await sync() } }
    }

    /// The app came to the front: catch up, then keep up.
    func resume() {
        isActive = true
        guard let server, live == nil else { return }
        live = Task {
            var wait = 2.0
            while !Task.isCancelled {
                await sync()
                let opened = Date()
                // Told of each change as it happens. Where something in between
                // won't carry the stream, this ends at once and it's asked for
                // again, a little less often each time, up to every 30 seconds.
                try? await server.follow { await AppModel.shared.nudged() }
                wait = Date().timeIntervalSince(opened) > 60 ? 2 : min(wait * 2, 30)
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    private var nudge: Task<Void, Never>?

    /// Several changes together are one reason to sync.
    private func nudged() {
        guard nudge == nil else { return }
        nudge = Task {
            try? await Task.sleep(for: .seconds(0.7))
            nudge = nil
            await library?.sync()
            updateBadge()
        }
    }

    private func pause() {
        isActive = false
        live?.cancel()
        live = nil
    }

    /// The app went away: finish sending what's waiting, and ask for time later.
    func suspend() {
        pause()
        Self.scheduleRefresh()
        guard let library, library.pendingChanges > 0 else { return }
        let app = UIApplication.shared
        var token = UIBackgroundTaskIdentifier.invalid
        token = app.beginBackgroundTask { app.endBackgroundTask(token); token = .invalid }
        Task {
            await library.sync()
            if token != .invalid { app.endBackgroundTask(token) }
        }
    }

    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// A refresh the system gave the app while it was away.
    func refreshInBackground() async {
        Self.scheduleRefresh()
        guard let library else { return }
        let before = Set(library.briefs.filter { $0.group == .needsYou }.map { "\($0.id)|\($0.status.rawValue)" })
        await library.sync()
        updateBadge()
        guard UserDefaults.standard.bool(forKey: "notifications") else { return }
        for brief in library.briefs where brief.group == .needsYou && !before.contains("\(brief.id)|\(brief.status.rawValue)") {
            let content = UNMutableNotificationContent()
            content.title = brief.title
            content.body = brief.status == .blocked ? "\(brief.agent ?? "An agent") needs an answer." : "Ready for you to review."
            content.sound = .default
            content.userInfo = ["brief": brief.id]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: brief.id, content: content, trigger: nil))
        }
    }

    /// Asks permission the first time. Returns whether notifications can be shown.
    func enableNotifications() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        UserDefaults.standard.set(granted, forKey: "notifications")
        updateBadge()
        return granted
    }

    func disableNotifications() {
        UserDefaults.standard.set(false, forKey: "notifications")
        UNUserNotificationCenter.current().setBadgeCount(0)
    }

    private func updateBadge() {
        guard UserDefaults.standard.bool(forKey: "notifications"), let library else { return }
        UNUserNotificationCenter.current().setBadgeCount(library.briefs.filter { $0.group == .needsYou }.count)
    }
}
