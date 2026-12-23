import Foundation

/// Which of the widget's colour sets the chat uses.
public enum NiioChatTheme: String, Sendable {
    case light
    case dark
    /// Follows the phone's light or dark mode.
    case system
}

/// Which widget the chat shows, and where from.
public struct NiioChatConfig: Sendable, Equatable {
    /// The Niio web app that serves the widget page.
    public static let defaultWidgetURL = URL(string: "https://app.niio.ai")!

    /// The iOS widget's ID, from the Niio portal (Deploy → iOS).
    public let deploymentId: String
    /// The Niio web app that serves the widget page.
    public let widgetURL: URL
    /// The Niio API, only if not the one the widget page uses by default.
    public let apiURL: URL?
    /// Light, dark, or the phone's mode.
    public let theme: NiioChatTheme

    /// Throws ``NiioChatError`` if the widget ID isn't a UUID or a URL isn't http(s).
    public init(
        deploymentId: String,
        widgetURL: URL = NiioChatConfig.defaultWidgetURL,
        apiURL: URL? = nil,
        theme: NiioChatTheme = .system
    ) throws {
        let id = deploymentId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard UUID(uuidString: id) != nil else { throw NiioChatError.invalidDeploymentId }
        guard let widget = Self.webURL(widgetURL) else { throw NiioChatError.invalidWidgetURL }
        var api: URL?
        if let apiURL {
            guard let checked = Self.webURL(apiURL) else { throw NiioChatError.invalidAPIURL }
            api = checked
        }
        self.deploymentId = id
        self.widgetURL = widget
        self.apiURL = api
        self.theme = theme
    }

    /// An http(s) URL with a host, without a trailing slash.
    static func webURL(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return nil }
        var text = url.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        return URL(string: text)
    }
}

/// Gets a Niio session token for the signed-in customer -- from YOUR server,
/// which mints it with `POST /v1/client/session-token/` and your API key.
/// Never put the API key in the app.
///
/// Called before the chat opens and again shortly before each token expires,
/// off the main thread. Throw if no token can be had.
public typealias NiioTokenProvider = @Sendable () async throws -> String

/// Something that happened in the chat, for logging or analytics.
public enum NiioChatEvent {
    /// The chat screen opened.
    case opened
    /// The chat screen closed (the widget's X, or the app closed it).
    case closed
    /// A token came from the token provider; `refresh` for a later one.
    case tokenReceived(refresh: Bool)
    /// The token provider failed. The first time, the chat closes.
    case tokenFailed(refresh: Bool, error: Error)
    /// A new chat was started, by your ``NiioChatOptions``, by the chat's own
    /// "New chat" button, or because the customer had none. Keep `chatId` with
    /// your order or ticket if you want to open that chat again by its id.
    /// `source` and `context` are the ones the chat was opened with.
    case chatStarted(chatId: String, source: String?, context: [String: String])
    /// The customer tapped something in the chat that your app handles, such as
    /// a product: open the screen `name` stands for, with `data` (its id...).
    /// Which cards do this, their names and their data are set in the Niio
    /// portal, on the agent. `chatId` is the chat it was tapped in.
    ///
    /// The chat has closed by now, unless the portal says to leave it open or
    /// it is a screen your app placed itself. ``NiioChat/open(chatId:from:)``
    /// with this `chatId` brings the customer back to it as they left it.
    case action(name: String, data: [String: String], chatId: String?)
    /// The widget page couldn't load.
    case pageFailed(String)
    /// This phone is registered with Niio for push notifications.
    /// (Push notifications come in a later version; not sent yet.)
    case pushRegistered
    /// Registering for push notifications failed. (Not sent yet.)
    case pushRegistrationFailed(Error)
}

public enum NiioChatError: Error, LocalizedError, Equatable {
    case invalidDeploymentId
    case invalidWidgetURL
    case invalidAPIURL
    case notASessionToken
    case invalidSource
    case invalidContext

    public var errorDescription: String? {
        switch self {
        case .invalidDeploymentId: return "deploymentId must be the widget's ID (a UUID)"
        case .invalidWidgetURL: return "widgetURL must be an http(s) URL"
        case .invalidAPIURL: return "apiURL must be an http(s) URL"
        case .notASessionToken: return "The token provider didn't return a session token"
        case .invalidSource: return "source must be up to 50 letters, digits, '-', '_' or '.'"
        case .invalidContext:
            return "context can have up to 20 entries, with names of up to 64 letters, digits, '-', '_' or '.'"
        }
    }
}
