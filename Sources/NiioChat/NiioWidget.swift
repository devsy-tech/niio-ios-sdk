import Foundation

/// The widget page and how the SDK talks to it -- kept apart from the screen
/// so it can be unit tested.
///
/// The page talks to its host with messages (the web embed script answers
/// them on a website): "niio-widget-token-request" shortly before its token
/// runs out, "niio-widget-close" from its X, and "niio-widget-chat" when it
/// shows a chat. Loaded as the top page it posts them to itself, so a
/// listener added to the page passes them to the app; a fresh token goes back
/// the same way.
enum NiioWidget {
    /// The name the page's messages arrive under (`window.webkit.messageHandlers.niio`).
    static let handlerName = "niio"

    static func url(config: NiioChatConfig, token: String, chatId: String?) -> URL {
        var items = [
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "deployment", value: config.deploymentId),
            URLQueryItem(name: "theme", value: config.theme.rawValue),
        ]
        if let api = config.apiURL { items.append(URLQueryItem(name: "apiUrl", value: api.absoluteString)) }
        if let chat = chatId?.trimmingCharacters(in: .whitespacesAndNewlines), !chat.isEmpty {
            items.append(URLQueryItem(name: "chat", value: chat))
        }
        var components = URLComponents(url: config.widgetURL.appendingPathComponent("widget"),
                                       resolvingAgainstBaseURL: false)!
        components.percentEncodedQuery = items
            .map { "\(encode($0.name))=\(encode($0.value ?? ""))" }
            .joined(separator: "&")
        return components.url!
    }

    /// A JWT: three dot-separated parts.
    static func isSessionToken(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 3 && parts.allSatisfy { !$0.isEmpty }
    }

    /// A JavaScript string literal for `text`.
    static func jsString(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]),
              let array = String(data: data, encoding: .utf8) else { return "''" }
        return String(array.dropFirst().dropLast())
    }

    /// Hands a fresh token to the page.
    static func tokenMessage(_ token: String) -> String {
        "window.postMessage({type:'niio-widget-token',token:\(jsString(token))},'*');"
    }

    /// Passes the page's messages to the app.
    static let listenerScript = """
    (function () {
      if (window.__niioIOS) return;
      window.__niioIOS = true;
      window.addEventListener('message', function (e) {
        var type = e.data && e.data.type;
        var host = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(handlerName);
        if (!host) return;
        if (type === 'niio-widget-token-request' || type === 'niio-widget-close') host.postMessage({ type: type });
        else if (type === 'niio-widget-chat') host.postMessage({ type: type, chatId: String(e.data.chatId || '') });
      });
    })();
    """

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }
}
