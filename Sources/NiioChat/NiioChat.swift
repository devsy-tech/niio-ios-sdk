import UIKit
import WebKit
import os

/// Niio chat support in an iOS app.
///
/// ```swift
/// try NiioChat.configure(NiioChatConfig(deploymentId: "...")) {
///     try await myBackend.fetchNiioSessionToken()
/// }
/// NiioChat.open()
/// ```
///
/// Configure once the customer is known (at start-up if they stay signed in),
/// and call ``reset()`` when they sign out.
@MainActor
public enum NiioChat {
    /// This SDK's version.
    public static let version = "1.0.0"

    static private(set) var config: NiioChatConfig?
    static private(set) var tokenProvider: NiioTokenProvider?

    /// Hears what happens in the chat (on the main thread).
    public static var onEvent: ((NiioChatEvent) -> Void)?

    public static var isConfigured: Bool { config != nil && tokenProvider != nil }

    /// The widget and how to get the customer's session tokens. Call it again
    /// to change widget or customer.
    public static func configure(_ config: NiioChatConfig, tokenProvider: @escaping NiioTokenProvider) {
        self.config = config
        self.tokenProvider = tokenProvider
    }

    /// Opens the chat full screen: `chatId` (from a notification), or the
    /// customer's latest. Presented from `presenter`, or from the app's
    /// top-most screen. Returns false (and opens nothing) before ``configure(_:tokenProvider:)``.
    @discardableResult
    public static func open(chatId: String? = nil, from presenter: UIViewController? = nil) -> Bool {
        guard isConfigured else {
            logger.warning("Call NiioChat.configure(...) before opening the chat")
            return false
        }
        // One chat screen: opening another chat while it shows reuses it.
        if let showing = NiioChatViewController.current {
            showing.show(chatId: chatId)
            return true
        }
        guard let screen = makeViewController(chatId: chatId),
              let from = presenter ?? topViewController() else {
            logger.warning("No screen to present the chat from")
            return false
        }
        screen.modalPresentationStyle = .fullScreen
        from.present(screen, animated: true)
        return true
    }

    /// The chat screen, for apps that show it themselves (pushed on a
    /// navigation controller, for example). Nil before ``configure(_:tokenProvider:)``.
    public static func makeViewController(chatId: String? = nil) -> UIViewController? {
        guard let config, let tokenProvider else { return nil }
        return NiioChatViewController(config: config, tokenProvider: tokenProvider, chatId: chatId)
    }

    /// Forgets the configuration and what the widget stored on the phone, and
    /// closes the chat if it is open. Call it when the customer signs out, so
    /// the next one starts afresh.
    public static func reset() {
        let host = config?.widgetURL.host
        config = nil
        tokenProvider = nil
        NiioChatViewController.current?.close()
        if let host { clearStoredData(host: host) }
    }

    // MARK: - Internal

    static let logger = Logger(subsystem: "ai.niio.chat", category: "NiioChat")

    static func emit(_ event: NiioChatEvent) {
        onEvent?(event)
    }

    /// The widget's cookies and storage (its chat session), for its site only.
    private static func clearStoredData(host: String) {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { records in
            let site = records.filter { host == $0.displayName || host.hasSuffix("." + $0.displayName) }
            guard !site.isEmpty else { return }
            store.removeData(ofTypes: types, for: site) {}
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}
