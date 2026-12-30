import Foundation

/// The widget page and how the SDK talks to it -- kept apart from the screen
/// so it can be unit tested.
///
/// The page talks to its host with messages (the web embed script answers
/// them on a website): "niio-widget-token-request" shortly before its token
/// runs out, "niio-widget-close" from its X, "niio-widget-chat" when it shows
/// a chat, "niio-widget-chat-started" when it starts one, "niio-widget-window"
/// with how the portal says the chat's panel looks and opens, and
/// "niio-widget-action" when the customer taps something the app handles.
/// Loaded as the top page it posts them to itself, so a listener added to the
/// page passes them to the app; a fresh token goes back the same way.
enum NiioWidget {
    /// The name the page's messages arrive under (`window.webkit.messageHandlers.niio`).
    static let handlerName = "niio"

    /// The options go in the fragment, which browsers don't send: the
    /// customer's words and your ids stay out of server logs. `openId` differs
    /// for each opening, so the page loads afresh; a reload keeps it, and stays
    /// on the same chat. `dragBar`: the chat is on a panel (``ChatSheet``).
    static func url(config: NiioChatConfig, token: String, chatId: String?,
                    options: NiioChatOptions? = nil, openId: String = "", dragBar: Bool = false) -> URL {
        var items = [
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "deployment", value: config.deploymentId),
            URLQueryItem(name: "theme", value: config.theme.rawValue),
            // This SDK hears taps on cards ("niio-widget-action").
            URLQueryItem(name: "actions", value: "1"),
        ]
        // It has a bar to drag it away by: the page's X may be off.
        if dragBar { items.append(URLQueryItem(name: "drag", value: "1")) }
        if let api = config.apiURL { items.append(URLQueryItem(name: "apiUrl", value: api.absoluteString)) }
        if let chat = chatId?.trimmingCharacters(in: .whitespacesAndNewlines), !chat.isEmpty {
            items.append(URLQueryItem(name: "chat", value: chat))
        }
        let asked = options?.json
        if asked != nil { items.append(URLQueryItem(name: "open", value: openId)) }
        var components = URLComponents(url: config.widgetURL.appendingPathComponent("widget"),
                                       resolvingAgainstBaseURL: false)!
        components.percentEncodedQuery = items
            .map { "\(encode($0.name))=\(encode($0.value ?? ""))" }
            .joined(separator: "&")
        if let asked { components.percentEncodedFragment = "open=\(encode(asked))" }
        return components.url!
    }

    /// What a "niio-widget-chat-started" message says, or nil if it names no chat.
    static func chatStarted(_ body: [String: Any]) -> NiioChatEvent? {
        guard let id = body["chatId"] as? String, !id.isEmpty else { return nil }
        let source = body["source"] as? String
        return .chatStarted(chatId: id, source: source?.isEmpty == false ? source : nil,
                            context: body["context"] as? [String: String] ?? [:])
    }

    /// What a "niio-widget-action" message says, or nil if it has no name.
    static func action(_ body: [String: Any], chatId: String?) -> NiioChatEvent? {
        guard let name = body["name"] as? String, !name.isEmpty else { return nil }
        let data = (body["data"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
        return .action(name: name, data: data, chatId: chatId)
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

    /// The screen closed: the page says whether it can be kept (niio-frontend,
    /// src/app/widget/page.jsx). One that doesn't know how can't be.
    static let sleepScript = "!!(window.niioWidgetPage && window.niioWidgetPage.sleep())"
    /// The kept page is on screen again.
    static let wakeScript = "window.niioWidgetPage && window.niioWidgetPage.wake(); null"

    /// Moves a page that is there already to another chat, which it only has to
    /// look up. False, or nothing, from a page that can't: load it.
    static func openScript(chatId: String?, options: NiioChatOptions?, openId: String) -> String {
        let asked = "{chatId:\(chatId.map(jsString) ?? "null"),openId:\(jsString(openId)),options:\(options?.json ?? "null")}"
        return "!!(window.niioWidgetPage && window.niioWidgetPage.open && window.niioWidgetPage.open(\(asked)))"
    }

    /// The app's own heading, or nil for the portal's.
    static func titleScript(_ title: String?) -> String {
        "window.niioWidgetPage && window.niioWidgetPage.title && "
            + "window.niioWidgetPage.title(\(title.map(jsString) ?? "null")); null"
    }

    /// Says `text` in the page's chat as the customer. False, or nothing, from a
    /// page that can't.
    static func sendScript(_ text: String) -> String {
        "!!(window.niioWidgetPage && window.niioWidgetPage.send && window.niioWidgetPage.send(\(jsString(text))))"
    }

    /// Whether a page opened one way, and now on the chat `onPage`, already
    /// shows what is asked for: that chat, or the one the same options led to
    /// (`openedOn`). Never for options that start a new chat.
    static func isSameChat(asked: (chatId: String?, options: NiioChatOptions?),
                           opened: (chatId: String?, options: NiioChatOptions?),
                           openedOn: String, onPage: String) -> Bool {
        let wants = asked.options?.chatJSON
        if wants != nil, wants != opened.options?.chatJSON || asked.options?.newChat == true { return false }
        if let chatId = asked.chatId { return chatId == onPage }
        return opened.chatId == nil && wants == opened.options?.chatJSON && openedOn == onPage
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
        else if (type === 'niio-widget-chat-started') {
          host.postMessage({ type: type, chatId: String(e.data.chatId || ''), source: String(e.data.source || ''), context: e.data.context || {} });
        } else if (type === 'niio-widget-window') {
          host.postMessage({ type: type, dragBar: e.data.dragBar !== false, opens: String(e.data.opens || ''), smallHeight: Number(e.data.smallHeight) || 60, background: String(e.data.background || '') });
        } else if (type === 'niio-widget-action') {
          host.postMessage({ type: type, name: String(e.data.name || ''), data: e.data.data || {}, closeChat: e.data.closeChat !== false });
        }
      });
    })();
    """

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }
}
