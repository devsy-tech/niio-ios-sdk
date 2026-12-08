import Foundation
import UIKit
import UserNotifications

/// Push notifications for support and AI replies.
///
/// Niio sends them through the app's own Firebase project, which passes them
/// to Apple. The app owns Firebase and the notification delegate; it hands
/// the SDK the phone's Firebase token, asks it how to present a Niio
/// notification while the app is open, and passes it taps. A Niio
/// notification carries `niio: "1"` and `niioChatId` in its userInfo.
@MainActor
enum NiioPush {
    static let defaultAPIURL = URL(string: "https://api.niio.ai")!

    private static let defaults = UserDefaults(suiteName: "ai.niio.chat") ?? .standard
    private static let tokenKey = "push_token"

    /// What was last registered this launch: token|widget|customer.
    private static var registered: String?
    /// The session token last used to register. Signing out unregisters with a
    /// fresh token from the app, or with this one if the app has already
    /// forgotten the customer.
    private static var lastSession: String?
    /// A tap that came before the app configured the SDK; `pendingChatId` nil
    /// opens the customer's latest chat.
    static var pendingTap = false
    static var pendingChatId: String?

    // MARK: - The notification's data

    nonisolated static func isNiio(_ userInfo: [AnyHashable: Any]) -> Bool {
        if let flag = userInfo["niio"] as? String { return flag == "1" }
        if let flag = userInfo["niio"] as? NSNumber { return flag.intValue == 1 }
        return false
    }

    nonisolated static func chatId(_ userInfo: [AnyHashable: Any]) -> String? {
        guard let id = userInfo["niioChatId"] as? String, !id.isEmpty else { return nil }
        return id
    }

    // MARK: - The Firebase token

    static var storedToken: String? {
        defaults.string(forKey: tokenKey)
    }

    static func store(_ token: String?) {
        let value = token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if value.isEmpty { defaults.removeObject(forKey: tokenKey) } else { defaults.set(value, forKey: tokenKey) }
    }

    // MARK: - Registering with Niio

    /// Registers the stored Firebase token for the configured widget and
    /// customer, once per launch.
    static func register() {
        guard let config = NiioChat.config, let provider = NiioChat.tokenProvider, let token = storedToken else { return }
        Task {
            do {
                let session = try await provider().trimmingCharacters(in: .whitespacesAndNewlines)
                lastSession = session
                let key = "\(token)|\(config.deploymentId)|\(customer(of: session))"
                guard key != registered else { return }
                try await post(config: config, session: session, path: "/v1/web-deployments/push-devices/",
                               body: ["token": token, "platform": "ios"])
                registered = key
                NiioChat.emit(.pushRegistered)
            } catch {
                NiioChat.logger.warning("Couldn't register for push notifications: \(error.localizedDescription, privacy: .public)")
                NiioChat.emit(.pushRegistrationFailed(error))
            }
        }
    }

    /// The customer signed out: stop notifying this phone for them. Best effort.
    static func unregister(config: NiioChatConfig, provider: @escaping NiioTokenProvider) {
        guard let token = storedToken else { return }
        registered = nil
        let cached = lastSession
        lastSession = nil
        Task {
            let fresh = try? await provider().trimmingCharacters(in: .whitespacesAndNewlines)
            var sessions: [String] = []
            for session in [fresh, cached].compactMap({ $0 }) where !session.isEmpty && !sessions.contains(session) {
                sessions.append(session)
            }
            var failure: Error?
            for session in sessions {
                do {
                    try await post(config: config, session: session, path: "/v1/web-deployments/push-devices/remove/",
                                   body: ["token": token])
                    return
                } catch {
                    failure = error
                }
            }
            if let failure {
                NiioChat.logger.warning("Couldn't unregister from push notifications: \(failure.localizedDescription, privacy: .public)")
            }
        }
    }

    struct RequestFailed: LocalizedError {
        let errorDescription: String?
    }

    nonisolated static func post(config: NiioChatConfig, session: String, path: String,
                                 body: [String: String]) async throws {
        let base = config.apiURL ?? defaultAPIURL
        guard let url = URL(string: base.absoluteString + path) else { throw RequestFailed(errorDescription: "Bad API URL") }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(session)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let detail = String(decoding: data.prefix(300), as: UTF8.self)
            throw RequestFailed(errorDescription: "Niio answered \(status): \(detail)")
        }
    }

    /// The session token's customer (from its claims), to notice a sign-in as someone else.
    nonisolated static func customer(of session: String) -> String {
        let parts = session.split(separator: ".")
        guard parts.count == 3 else { return "" }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        return claims["client_user_id"] as? String ?? ""
    }

    // MARK: - Showing and tapping

    /// How to show a Niio notification while the app is open: not at all if
    /// its chat is on screen (the reply is already there), else as usual.
    static func presentationOptions(for userInfo: [AnyHashable: Any]) -> UNNotificationPresentationOptions {
        let chat = chatId(userInfo)
        if NiioChatViewController.isShowing(chat) {
            clearDelivered(chatId: chat)
            return []
        }
        return [.banner, .list, .sound]
    }

    /// Opens the chat a tapped notification is for; before the app configures
    /// the SDK, once it does.
    static func handleTap(_ userInfo: [AnyHashable: Any]) -> Bool {
        guard isNiio(userInfo) else { return false }
        let chat = chatId(userInfo)
        if NiioChat.isConfigured {
            open(chat)
        } else {
            pendingTap = true
            pendingChatId = chat
        }
        return true
    }

    /// The app has just configured: open a chat a tap asked for before.
    static func openPending() {
        guard pendingTap else { return }
        pendingTap = false
        let chat = pendingChatId
        pendingChatId = nil
        open(chat)
    }

    /// Opens the chat, waiting a little for the app's first screen if it is
    /// still starting (a tap that launched it).
    static func open(_ chat: String?, attempt: Int = 0) {
        if NiioChat.open(chatId: chat) || !NiioChat.isConfigured || attempt >= 10 { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { open(chat, attempt: attempt + 1) }
    }

    /// Removes the notifications for `chatId` (all Niio ones when nil) from
    /// Notification Center: the customer is reading that chat.
    static func clearDelivered(chatId: String?) {
        // Only in an app: Notification Center isn't there for unit tests.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { notifications in
            let ids = notifications
                .filter { note in
                    let info = note.request.content.userInfo
                    return isNiio(info) && (chatId == nil || Self.chatId(info) == chatId)
                }
                .map { $0.request.identifier }
            if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
        }
    }

    /// For tests: forget what this launch registered.
    static func resetForTests() {
        registered = nil
        lastSession = nil
        pendingTap = false
        pendingChatId = nil
    }
}
