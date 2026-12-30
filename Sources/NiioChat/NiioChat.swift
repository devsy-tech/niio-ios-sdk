import UIKit
import UserNotifications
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
    public static let version = "1.4.0"

    static private(set) var config: NiioChatConfig?
    static private(set) var tokenProvider: NiioTokenProvider?
    /// Counts ``configure(_:tokenProvider:)`` and ``reset()``: a chat kept from before one isn't shown after it.
    static private(set) var configuration = 0

    /// Hears what happens in the chat (on the main thread).
    public static var onEvent: ((NiioChatEvent) -> Void)?

    public static var isConfigured: Bool { config != nil && tokenProvider != nil }

    /// The widget and how to get the customer's session tokens. Call it again
    /// to change widget or customer.
    public static func configure(_ config: NiioChatConfig, tokenProvider: @escaping NiioTokenProvider) {
        self.config = config
        self.tokenProvider = tokenProvider
        configuration += 1
        NiioChatViewController.forgetKept()
        NiioPush.register()
        // A notification was tapped before the app configured: open it now.
        DispatchQueue.main.async { NiioPush.openPending() }
    }

    /// Opens the chat over your app: `chatId` (from a notification), or the
    /// customer's newest. It comes up on a panel the customer can drag to the
    /// whole screen, to a smaller size and away, as set in the Niio portal
    /// (Appearance -> Chat window). Presented from `presenter`, or from the app's
    /// top-most screen. Returns false (and opens nothing) before ``configure(_:tokenProvider:)``.
    ///
    /// A chat that closed in the last ten minutes comes back as the customer
    /// left it, without loading again: with its `chatId`, or opened the way it
    /// was then.
    @discardableResult
    public static func open(chatId: String? = nil, from presenter: UIViewController? = nil) -> Bool {
        show(chatId: chatId, options: nil, from: presenter) != nil
    }

    /// Opens the chat from a place in your app: an order, a ticket, search...
    /// See ``NiioChatOptions``. While the chat is on screen it moves to that
    /// chat. Returns false (and opens nothing) before ``configure(_:tokenProvider:)``.
    @discardableResult
    public static func open(options: NiioChatOptions, from presenter: UIViewController? = nil) -> Bool {
        show(chatId: options.chatId, options: options, from: presenter) != nil
    }

    /// Says `text` in the chat as the customer, and shows the chat: after they
    /// changed their address on your screen, for example, so the agent goes on
    /// from there. The agent answers it like any other message.
    ///
    /// Without `options` it is said in the chat on screen, or in the
    /// customer's newest; with them, in the chat they lead to: pass the `chatId`
    /// a tapped card came with. Unlike
    /// ``NiioChatOptions/initialMessage`` it is said however long the chat is.
    /// It waits for a chat that is loading and for a reply that is being
    /// written. Up to 4000 characters; a blank text only opens the chat.
    /// Returns false (and says nothing) before ``configure(_:tokenProvider:)``.
    @discardableResult
    public static func sendMessage(_ text: String, options: NiioChatOptions? = nil,
                                   from presenter: UIViewController? = nil) -> Bool {
        guard let screen = show(chatId: options?.chatId, options: options, from: presenter) else { return false }
        screen.say(text)
        return true
    }

    /// The chat screen on what is asked for, or nil if there is none to show.
    private static func show(chatId: String?, options: NiioChatOptions?,
                             from presenter: UIViewController?) -> NiioChatViewController? {
        guard isConfigured else {
            logger.warning("Call NiioChat.configure(...) before opening the chat")
            return nil
        }
        // One chat screen: opening another chat while it shows reuses it.
        if let showing = NiioChatViewController.current {
            showing.show(chatId: chatId, options: options)
            return showing
        }
        guard let screen = makeScreen(chatId: chatId, options: options, onPanel: true),
              let from = presenter ?? topViewController() else {
            logger.warning("No screen to present the chat from")
            return nil
        }
        // Your app stays in view behind the panel, which moves by itself.
        screen.modalPresentationStyle = .overFullScreen
        screen.modalPresentationCapturesStatusBarAppearance = true
        from.present(screen, animated: false)
        return screen
    }

    /// Closes the chat if it is open.
    public static func close() {
        NiioChatViewController.current?.close()
    }

    /// The chat screen, for apps that show it themselves (pushed on a
    /// navigation controller, for example): without the panel, and with the
    /// chat's X. Nil before ``configure(_:tokenProvider:)``.
    public static func makeViewController(chatId: String? = nil) -> UIViewController? {
        makeScreen(chatId: chatId, options: nil, onPanel: false)
    }

    /// The same, opened with `options`.
    public static func makeViewController(options: NiioChatOptions) -> UIViewController? {
        makeScreen(chatId: options.chatId, options: options, onPanel: false)
    }

    private static func makeScreen(chatId: String?, options: NiioChatOptions?,
                                   onPanel: Bool) -> NiioChatViewController? {
        guard let config, let tokenProvider else { return nil }
        if let kept = NiioChatViewController.takeKept(chatId: chatId, options: options, onPanel: onPanel) { return kept }
        return NiioChatViewController(config: config, tokenProvider: tokenProvider, chatId: chatId, options: options,
                                      onPanel: onPanel)
    }

    /// Forgets the configuration and what the widget stored on the phone,
    /// closes the chat if it is open, and stops push notifications to this
    /// phone for the customer. Call it when the customer signs out (before your
    /// app forgets their login, so the token provider can still answer).
    public static func reset() {
        let host = config?.widgetURL.host
        if let config, let tokenProvider {
            NiioPush.unregister(config: config, provider: tokenProvider)
        }
        NiioPush.pendingTap = false
        NiioPush.pendingChatId = nil
        config = nil
        tokenProvider = nil
        configuration += 1
        NiioChatViewController.forgetKept()
        NiioChatViewController.current?.close()
        if let host { clearStoredData(host: host) }
    }

    // MARK: - Push notifications

    /// The phone's Firebase Cloud Messaging token (`Messaging.messaging().token`,
    /// and from `messaging(_:didReceiveRegistrationToken:)` when it changes). It
    /// is kept, and registered with Niio for the configured widget and customer
    /// (again after each ``configure(_:tokenProvider:)``).
    public static func setPushToken(_ token: String?) {
        NiioPush.store(token)
        if NiioPush.storedToken != nil && isConfigured { NiioPush.register() }
    }

    /// Whether a notification (its `userInfo`) is a Niio reply notification.
    public nonisolated static func isNiioNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        NiioPush.isNiio(userInfo)
    }

    /// For your `UNUserNotificationCenterDelegate`'s `willPresent`: how to show
    /// a Niio notification while the app is open. Nothing if its chat is on
    /// screen, else a banner with sound.
    ///
    /// ```swift
    /// let info = notification.request.content.userInfo
    /// if NiioChat.isNiioNotification(info) {
    ///     completionHandler(NiioChat.presentationOptions(for: info))
    /// }
    /// ```
    public static func presentationOptions(for userInfo: [AnyHashable: Any]) -> UNNotificationPresentationOptions {
        NiioPush.presentationOptions(for: userInfo)
    }

    /// For your `UNUserNotificationCenterDelegate`'s `didReceive`: opens the
    /// chat a tapped Niio notification is for. Before ``configure(_:tokenProvider:)``
    /// it waits, and the chat opens once you configure. Returns false if the
    /// notification isn't Niio's.
    @discardableResult
    public static func handleNotificationTap(_ userInfo: [AnyHashable: Any]) -> Bool {
        NiioPush.handleTap(userInfo)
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
