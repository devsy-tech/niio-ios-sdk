import NiioChat
import SwiftUI

/// Niio Demo Mart: a pretend shop with a "Chat with us" button built on the SDK.
@main
struct NiioDemoApp: App {
    @UIApplicationDelegateAdaptor(DemoPush.self) private var push

    var body: some Scene {
        WindowGroup {
            HomeView()
        }
    }
}

@MainActor
enum DemoStartup {
    private static var done = false

    /// Configures the SDK at start-up when the demo is connected, the way an
    /// app does for a signed-in customer.
    static func run() {
        guard !done else { return }
        done = true
        NiioChat.onEvent = { EventLog.shared.add(describe($0)) }
        DemoSettings.shared.configureNiio()

        // CI and quick tests: launch with -widgetLink "<portal widget link>"
        // to connect and open the chat straight away.
        if let link = UserDefaults.standard.string(forKey: "widgetLink"), !link.isEmpty {
            if let problem = DemoSettings.shared.useWidgetLink(link) {
                EventLog.shared.add("Launch link not used: \(problem)")
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NiioChat.open() }
            }
        }
    }
}
