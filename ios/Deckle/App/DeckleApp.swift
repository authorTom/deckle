import SwiftUI
import UserNotifications
import DeckleKit

@main
struct DeckleApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    init() { styleNavigationBars() }

    var body: some Scene {
        WindowGroup {
            Themed {
                if let library = model.library {
                    RootView()
                        .environment(library)
                        // A different library is a different set of screens.
                        .id(ObjectIdentifier(library))
                } else {
                    ConnectView()
                }
            }
            .environment(model)
        }
        .onChange(of: phase, initial: true) {
            switch phase {
            case .active: model.resume()
            case .background: model.suspend()
            default: break
            }
        }
        .backgroundTask(.appRefresh(AppModel.refreshTask)) {
            await AppModel.shared.refreshInBackground()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Tapping a notification opens the brief it is about.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["brief"] as? String else { return }
        await MainActor.run {
            AppModel.shared.tab = .agents
            AppModel.shared.opening = .brief(id)
        }
    }
}
