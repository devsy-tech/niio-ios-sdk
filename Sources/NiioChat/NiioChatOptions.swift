import Foundation

/// What to open the chat on: which of your customer's chats, and what to tell
/// the agent about where they came from.
///
/// ```swift
/// let options = try NiioChatOptions(
///     source: "order",
///     context: ["order_id": order.id],
///     initialMessage: "Hi, I want help with my order #\(order.number)"
/// )
/// NiioChat.open(options: options)
/// ```
///
/// With a ``source`` or ``context``, the chat opens on the customer's latest
/// chat from that same place about that same thing, and starts one if there is
/// none.
public struct NiioChatOptions: Sendable, Equatable {
    /// Where in your app the chat is opened from: "order", "ticket", "search"...
    /// The agent reads it.
    public let source: String?
    /// What it is about, for the agent to read, such as an order id. The agent
    /// treats it as unverified: anyone can change what an app sends.
    public let context: [String: String]
    /// Start another chat even if the customer has one from there.
    public let newChat: Bool
    /// Sent as the customer's own first message, once, and only if nothing has
    /// been said in the chat yet.
    public let initialMessage: String?
    /// Open this chat (one you kept from ``NiioChatEvent/chatStarted(chatId:source:context:)``).
    /// If it isn't this customer's any more, the other options decide.
    public let chatId: String?
    /// The chat's heading this time, in place of the one set in the Niio
    /// portal. Up to 80 characters.
    public let title: String?

    /// Throws ``NiioChatError`` for a source or context the server would refuse:
    /// a source is up to 50 letters, digits, `-`, `_` and `.` (upper and lower
    /// case are the same); a context has up to 20 entries, with names of up to
    /// 64 of the same characters. A value is cut at 500 characters and blank
    /// ones are left out.
    public init(
        source: String? = nil,
        context: [String: String] = [:],
        newChat: Bool = false,
        initialMessage: String? = nil,
        chatId: String? = nil,
        title: String? = nil
    ) throws {
        let source = Self.text(source, max: .max)?.lowercased()
        if let source, !Self.isName(source, max: 50) { throw NiioChatError.invalidSource }
        guard context.count <= 20, context.keys.allSatisfy({ Self.isName($0, max: 64) }) else {
            throw NiioChatError.invalidContext
        }
        self.source = source
        self.context = context.compactMapValues { Self.text($0, max: 500) }
        self.newChat = newChat
        self.initialMessage = Self.message(initialMessage)
        self.chatId = Self.text(chatId, max: .max)
        self.title = Self.text(title, max: 80)
    }

    /// From options that were checked already.
    private init(checked source: String?, context: [String: String], newChat: Bool = false,
                 initialMessage: String? = nil, chatId: String? = nil, title: String?) {
        self.source = source
        self.context = context
        self.newChat = newChat
        self.initialMessage = initialMessage
        self.chatId = chatId
        self.title = title
    }

    /// The same place in the app, without what is done once: for a page loaded
    /// again, whose chat was already started and messaged.
    var afterOpening: NiioChatOptions { NiioChatOptions(checked: source, context: context, title: title) }

    /// `options` with another heading.
    static func titled(_ options: NiioChatOptions?, _ title: String?) -> NiioChatOptions {
        NiioChatOptions(checked: options?.source, context: options?.context ?? [:],
                        newChat: options?.newChat ?? false, initialMessage: options?.initialMessage,
                        chatId: options?.chatId, title: title)
    }

    /// What the widget page reads from its URL (niio-frontend,
    /// src/lib/widget-open-options.js), or nil when there is nothing to say.
    var json: String? { json(title: title) }

    /// What picks the chat: everything but its heading.
    var chatJSON: String? { json(title: nil) }

    private func json(title: String?) -> String? {
        var fields: [String: Any] = [:]
        if let source { fields["source"] = source }
        if !context.isEmpty { fields["context"] = context }
        if newChat { fields["newChat"] = true }
        if let initialMessage { fields["message"] = initialMessage }
        if let title { fields["title"] = title }
        guard !fields.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// What the customer says, as the page takes it: nil if that is nothing.
    static func message(_ value: String?) -> String? { text(value, max: 4000) }

    /// Trimmed and cut (in Unicode scalars, as the server counts); nil if
    /// nothing is left.
    private static func text(_ value: String?, max: Int) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed.unicodeScalars.count > max ? String(trimmed.unicodeScalars.prefix(max)) : trimmed
    }

    private static let nameCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.")

    private static func isName(_ text: String, max: Int) -> Bool {
        !text.isEmpty && text.count <= max && text.allSatisfy(nameCharacters.contains)
    }
}
