import Foundation
import NiioChat

/// What the demo needs to open a widget, kept on the phone.
@MainActor
final class DemoSettings: ObservableObject {
    static let shared = DemoSettings()
    /// Scanning the portal's QR code sets the API the portal itself uses.
    static let defaultAPIURL = "https://api.niio.ai"
    static let themes = ["system", "light", "dark"]

    private let store = UserDefaults.standard

    @Published var widgetURL: String { didSet { store.set(widgetURL, forKey: "widgetURL") } }
    @Published var apiURL: String { didSet { store.set(apiURL, forKey: "apiURL") } }
    @Published var deploymentId: String { didSet { store.set(deploymentId, forKey: "deploymentId") } }
    @Published var theme: String { didSet { store.set(theme, forKey: "theme") } }
    /// true: mint tokens here with the API key. false: use the scanned or pasted token.
    @Published var mintHere: Bool { didSet { store.set(mintHere, forKey: "mintHere") } }
    @Published var apiKey: String { didSet { store.set(apiKey, forKey: "apiKey") } }
    @Published var clientUserId: String { didSet { store.set(clientUserId, forKey: "clientUserId") } }
    @Published var expiresMinutes: Int { didSet { store.set(expiresMinutes, forKey: "expiresMinutes") } }
    @Published var pastedToken: String { didSet { store.set(pastedToken, forKey: "pastedToken") } }
    /// The last chat that was started, to open it again by its id.
    @Published var lastChatId: String { didSet { store.set(lastChatId, forKey: "lastChatId") } }
    /// Set once the chat is connected (QR, link or by hand); Disconnect clears it.
    @Published var connected: Bool { didSet { store.set(connected, forKey: "connected") } }

    private init() {
        widgetURL = store.string(forKey: "widgetURL") ?? ""
        apiURL = store.string(forKey: "apiURL") ?? Self.defaultAPIURL
        deploymentId = store.string(forKey: "deploymentId") ?? ""
        theme = store.string(forKey: "theme") ?? "system"
        mintHere = store.object(forKey: "mintHere") as? Bool ?? false
        apiKey = store.string(forKey: "apiKey") ?? ""
        clientUserId = store.string(forKey: "clientUserId") ?? ""
        expiresMinutes = store.object(forKey: "expiresMinutes") as? Int ?? 5
        pastedToken = store.string(forKey: "pastedToken") ?? ""
        lastChatId = store.string(forKey: "lastChatId") ?? ""
        connected = store.bool(forKey: "connected")
    }

    /// The chat button opens the chat itself, not the setup screen.
    var isConnected: Bool { connected && problem() == nil }

    /// Hands the connection to the Niio SDK -- what a real app does once its
    /// customer signs in. The token provider stands in for the app's server.
    func configureNiio() {
        guard isConnected else { return }
        do {
            let config = try NiioChatConfig(
                deploymentId: deploymentId,
                widgetURL: URL(string: trimmed(widgetURL))!,
                apiURL: trimmed(apiURL).hasPrefix("http") ? URL(string: trimmed(apiURL)) : nil,
                theme: NiioChatTheme(rawValue: theme) ?? .system
            )
            let mint = mintHere, api = trimmed(apiURL), key = trimmed(apiKey)
            let customer = trimmed(clientUserId), widget = trimmed(deploymentId)
            let minutes = expiresMinutes, pasted = trimmed(pastedToken)
            NiioChat.configure(config) {
                guard mint else { return pasted }   // a day long, never renewed
                // Test only: a real app asks its own server, which holds the API key.
                let token = try await NiioAPI.mintSessionToken(
                    apiURL: api, apiKey: key, clientUserId: customer, deploymentId: widget, minutes: minutes)
                await EventLog.shared.add("Minted token: \(describeToken(token))")
                return token
            }
        } catch {
            EventLog.shared.add("Couldn't configure: \(error.localizedDescription)")
        }
    }

    /// Why the chat can't open yet, or nil when it can.
    func problem() -> String? {
        if !trimmed(widgetURL).hasPrefix("http") { return "Enter the Niio web app URL" }
        if UUID(uuidString: trimmed(deploymentId)) == nil { return "Enter the widget (deployment) ID" }
        if mintHere {
            if !trimmed(apiURL).hasPrefix("http") { return "Enter the Niio API URL" }
            if trimmed(apiKey).isEmpty { return "Enter the API key" }
            if UUID(uuidString: trimmed(clientUserId)) == nil { return "Enter the client user ID" }
        } else if trimmed(pastedToken).split(separator: ".", omittingEmptySubsequences: false).count != 3 {
            return "Paste a session token"
        }
        return nil
    }

    /// A widget link from the portal -- <web app>/widget?token=&deployment=&theme=&apiUrl=
    /// -- becomes the settings and connects. Returns what's wrong, or nil.
    func useWidgetLink(_ raw: String) -> String? {
        guard let components = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = components.scheme, scheme.hasPrefix("http"), let host = components.host,
              components.path.hasSuffix("/widget") else {
            EventLog.shared.add("Ignored link: \(raw.prefix(80))")
            return "Not a Niio widget link"
        }
        let query = Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
                               uniquingKeysWith: { first, _ in first })
        guard let token = query["token"], !token.isEmpty else { return "Not a Niio widget link" }
        guard let deployment = query["deployment"], !deployment.isEmpty else {
            return "This link has no widget (deployment) ID"
        }
        let port = components.port.map { ":\($0)" } ?? ""
        let base = components.path.dropLast("/widget".count)
        widgetURL = "\(scheme)://\(host)\(port)\(base)"
        deploymentId = deployment
        if let api = query["apiUrl"], !api.isEmpty { apiURL = api }
        if let mode = query["theme"], Self.themes.contains(mode) { theme = mode }
        pastedToken = token
        mintHere = false
        EventLog.shared.add("Widget link read: \(describeToken(token))")
        if let problem = problem() { return problem }
        connect()
        return nil
    }

    /// Connected from now on: the chat button opens the chat directly.
    func connect() {
        connected = true
        configureNiio()
        EventLog.shared.add("Chat connected")
    }

    /// Back to "not set up": signs the SDK out, then forgets the token and API key.
    func disconnect() {
        NiioChat.reset()
        connected = false
        pastedToken = ""
        apiKey = ""
        lastChatId = ""
        EventLog.shared.add("Chat disconnected")
    }

    private func trimmed(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        return value
    }
}
