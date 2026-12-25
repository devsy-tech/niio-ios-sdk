import UserNotifications
import XCTest
@testable import NiioChat

final class NiioChatConfigTests: XCTestCase {
    private let id = "1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed"

    func testDefaults() throws {
        let config = try NiioChatConfig(deploymentId: "  \(id)\n")
        XCTAssertEqual(config.deploymentId, id)
        XCTAssertEqual(config.widgetURL.absoluteString, "https://app.niio.ai")
        XCTAssertNil(config.apiURL)
        XCTAssertEqual(config.theme, .system)
    }

    func testTrailingSlashesAreDropped() throws {
        let config = try NiioChatConfig(deploymentId: id,
                                        widgetURL: URL(string: "https://example.com/niio//")!,
                                        apiURL: URL(string: "https://api.example.com/")!)
        XCTAssertEqual(config.widgetURL.absoluteString, "https://example.com/niio")
        XCTAssertEqual(config.apiURL?.absoluteString, "https://api.example.com")
    }

    func testRejectsBadInput() {
        XCTAssertThrowsError(try NiioChatConfig(deploymentId: "not-a-uuid")) {
            XCTAssertEqual($0 as? NiioChatError, .invalidDeploymentId)
        }
        XCTAssertThrowsError(try NiioChatConfig(deploymentId: id, widgetURL: URL(string: "ftp://example.com")!)) {
            XCTAssertEqual($0 as? NiioChatError, .invalidWidgetURL)
        }
        XCTAssertThrowsError(try NiioChatConfig(deploymentId: id, apiURL: URL(string: "file:///tmp")!)) {
            XCTAssertEqual($0 as? NiioChatError, .invalidAPIURL)
        }
    }
}

final class NiioWidgetTests: XCTestCase {
    private let id = "1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed"

    private func query(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    func testWidgetURL() throws {
        let config = try NiioChatConfig(deploymentId: id, apiURL: URL(string: "https://api.example.com")!, theme: .dark)
        let url = NiioWidget.url(config: config, token: "a.b+c/d=.e", chatId: "chat-1")
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "app.niio.ai")
        XCTAssertEqual(url.path, "/widget")
        let q = query(url)
        XCTAssertEqual(q["token"], "a.b+c/d=.e")
        XCTAssertEqual(q["deployment"], id)
        XCTAssertEqual(q["theme"], "dark")
        XCTAssertEqual(q["actions"], "1")
        XCTAssertEqual(q["apiUrl"], "https://api.example.com")
        XCTAssertEqual(q["chat"], "chat-1")
        // "+" must arrive as "+", not as a space.
        XCTAssertTrue(url.absoluteString.contains("token=a.b%2Bc%2Fd%3D.e"))
    }

    func testWidgetURLWithoutOptionalParts() throws {
        let config = try NiioChatConfig(deploymentId: id)
        let q = query(NiioWidget.url(config: config, token: "a.b.c", chatId: "  "))
        XCTAssertNil(q["apiUrl"])
        XCTAssertNil(q["chat"])
        XCTAssertEqual(q["theme"], "system")
    }

    func testOptionsGoInTheFragment() throws {
        let config = try NiioChatConfig(deploymentId: id)
        let options = try NiioChatOptions(source: " Order ", context: ["order_id": "5", "note": " "], newChat: true,
                                          initialMessage: "Help with #5 & 50% off + أهلا")
        let url = NiioWidget.url(config: config, token: "a.b.c", chatId: nil, options: options, openId: "one")
        XCTAssertEqual(query(url)["open"], "one")
        XCTAssertNil(query(url)["source"])
        let fragment = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment)
        XCTAssertTrue(fragment.hasPrefix("open=%7B"))
        // "+" and "&" must arrive as themselves in the page.
        XCTAssertTrue(fragment.contains("%26%2050%25%20off%20%2B%20"))
        let json = try XCTUnwrap(fragment.dropFirst("open=".count).removingPercentEncoding)
        let asked = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(asked["source"] as? String, "order")
        XCTAssertEqual(asked["context"] as? [String: String], ["order_id": "5"])
        XCTAssertEqual(asked["newChat"] as? Bool, true)
        XCTAssertEqual(asked["message"] as? String, "Help with #5 & 50% off + أهلا")
    }

    func testNoOptionsLeaveTheURLAsItWas() throws {
        let config = try NiioChatConfig(deploymentId: id)
        let plain = NiioWidget.url(config: config, token: "a.b.c", chatId: "chat-1")
        let empty = NiioWidget.url(config: config, token: "a.b.c", chatId: "chat-1", options: try NiioChatOptions(), openId: "one")
        XCTAssertEqual(plain, empty)
        XCTAssertNil(plain.fragment)
    }

    func testAChatStartedMessage() {
        let event = NiioWidget.chatStarted(["chatId": "c1", "source": "order", "context": ["order_id": "5"]])
        guard case .chatStarted(let chatId, let source, let context)? = event else { return XCTFail("no event") }
        XCTAssertEqual(chatId, "c1")
        XCTAssertEqual(source, "order")
        XCTAssertEqual(context, ["order_id": "5"])
        guard case .chatStarted(_, let none, let empty)? = NiioWidget.chatStarted(["chatId": "c1", "source": ""]) else {
            return XCTFail("no event")
        }
        XCTAssertNil(none)
        XCTAssertEqual(empty, [:])
        XCTAssertNil(NiioWidget.chatStarted(["chatId": ""]))
    }

    func testATappedCard() {
        let body: [String: Any] = ["name": "open_product", "data": ["product_id": "42", "odd": 1]]
        guard case .action(let name, let data, let chatId)? = NiioWidget.action(body, chatId: "c1") else {
            return XCTFail("no event")
        }
        XCTAssertEqual(name, "open_product")
        XCTAssertEqual(data, ["product_id": "42"])
        XCTAssertEqual(chatId, "c1")
        guard case .action(_, let none, nil)? = NiioWidget.action(["name": "go"], chatId: nil) else {
            return XCTFail("no event")
        }
        XCTAssertEqual(none, [:])
        XCTAssertNil(NiioWidget.action(["name": ""], chatId: "c1"))
    }

    func testWhichOpeningsAKeptPageAnswers() throws {
        let order = try NiioChatOptions(source: "order", context: ["order_id": "5"], initialMessage: "Hi")
        let other = try NiioChatOptions(source: "order", context: ["order_id": "6"])
        let search = try NiioChatOptions(source: "search", newChat: true)
        func same(_ chatId: String?, _ options: NiioChatOptions?, opened: NiioChatOptions?,
                  openedChat: String? = nil, onPage: String = "c1") -> Bool {
            NiioWidget.isSameChat(asked: (chatId, options), opened: (openedChat, opened), openedOn: "c1", onPage: onPage)
        }
        // Back to the chat an event came from, however it was opened.
        XCTAssertTrue(same("c1", nil, opened: nil))
        XCTAssertTrue(same("c1", nil, opened: order))
        XCTAssertTrue(same("c1", nil, opened: search))
        XCTAssertFalse(same("c2", nil, opened: nil))
        // Opened again the same way.
        XCTAssertTrue(same(nil, nil, opened: nil))
        XCTAssertTrue(same(nil, order, opened: order))
        XCTAssertFalse(same(nil, other, opened: order))
        XCTAssertFalse(same(nil, nil, opened: order))
        XCTAssertFalse(same(nil, order, opened: nil))
        XCTAssertFalse(same(nil, nil, opened: nil, openedChat: "c1"))
        // The customer has moved to another chat since.
        XCTAssertFalse(same(nil, order, opened: order, onPage: "c2"))
        XCTAssertTrue(same("c2", nil, opened: order, onPage: "c2"))
        // A new chat each time.
        XCTAssertFalse(same(nil, search, opened: search))
    }

    func testSessionTokenShape() {
        XCTAssertTrue(NiioWidget.isSessionToken("aaa.bbb.ccc"))
        XCTAssertFalse(NiioWidget.isSessionToken("aaa.bbb"))
        XCTAssertFalse(NiioWidget.isSessionToken("aaa..ccc"))
        XCTAssertFalse(NiioWidget.isSessionToken("<html>error</html>"))
    }

    func testTokenMessageIsSafeJavaScript() {
        let js = NiioWidget.tokenMessage("a'b\"c</script>")
        XCTAssertTrue(js.hasPrefix("window.postMessage({type:'niio-widget-token',token:\""))
        XCTAssertTrue(js.contains("a'b\\\"c<\\/script>"))
        XCTAssertEqual(NiioWidget.jsString("x"), "\"x\"")
    }

    func testListenerNamesTheHandler() {
        XCTAssertTrue(NiioWidget.listenerScript.contains("messageHandlers.niio"))
        XCTAssertTrue(NiioWidget.listenerScript.contains("niio-widget-token-request"))
        XCTAssertTrue(NiioWidget.listenerScript.contains("niio-widget-chat"))
    }
}

final class NiioChatOptionsTests: XCTestCase {
    func testRejectsWhatTheServerWould() throws {
        for source in ["my order", "طلب", String(repeating: "x", count: 51)] {
            XCTAssertThrowsError(try NiioChatOptions(source: source)) {
                XCTAssertEqual($0 as? NiioChatError, .invalidSource)
            }
        }
        let many = Dictionary(uniqueKeysWithValues: (0...20).map { ("k\($0)", "v") })
        for context in [["order id": "5"], ["": "5"], many] {
            XCTAssertThrowsError(try NiioChatOptions(context: context)) {
                XCTAssertEqual($0 as? NiioChatError, .invalidContext)
            }
        }
    }

    func testBlankAndLongTextIsTidied() throws {
        let options = try NiioChatOptions(source: "  ", context: ["a": String(repeating: "x", count: 600), "b": ""],
                                          initialMessage: " \n ", chatId: " chat-1 ")
        XCTAssertNil(options.source)
        XCTAssertEqual(options.context.keys.sorted(), ["a"])
        XCTAssertEqual(options.context["a"]?.count, 500)
        XCTAssertNil(options.initialMessage)
        XCTAssertEqual(options.chatId, "chat-1")
        XCTAssertNil(try NiioChatOptions().json)
    }

    func testAPageLoadedAgainStartsNothing() throws {
        let options = try NiioChatOptions(source: "order", context: ["order_id": "5"], newChat: true, initialMessage: "Hi")
        XCTAssertEqual(options.afterOpening, try NiioChatOptions(source: "order", context: ["order_id": "5"]))
        XCTAssertNil(try NiioChatOptions(newChat: true, initialMessage: "Hi").afterOpening.json)
    }
}

final class NiioChatTests: XCTestCase {
    @MainActor
    func testConfigureAndReset() throws {
        XCTAssertFalse(NiioChat.isConfigured)
        XCTAssertNil(NiioChat.makeViewController())
        XCTAssertFalse(NiioChat.open())
        try NiioChat.configure(NiioChatConfig(deploymentId: "1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed")) { "a.b.c" }
        XCTAssertTrue(NiioChat.isConfigured)
        XCTAssertNotNil(NiioChat.makeViewController(chatId: "chat-1"))
        NiioChat.reset()
        XCTAssertFalse(NiioChat.isConfigured)
    }
}

final class NiioPushTests: XCTestCase {
    func testWhichNotificationsAreNiios() {
        XCTAssertTrue(NiioChat.isNiioNotification(["niio": "1", "niioChatId": "c1"]))
        XCTAssertTrue(NiioChat.isNiioNotification(["niio": NSNumber(value: 1)]))
        XCTAssertFalse(NiioChat.isNiioNotification(["niio": "0"]))
        XCTAssertFalse(NiioChat.isNiioNotification(["aps": ["alert": "Sale!"]]))
        XCTAssertEqual(NiioPush.chatId(["niioChatId": "c1"]), "c1")
        XCTAssertNil(NiioPush.chatId(["niioChatId": ""]))
        XCTAssertNil(NiioPush.chatId([:]))
    }

    func testTheSessionTokensCustomer() {
        // {"client_user_id":"u-1"} as a JWT payload (base64url, no padding).
        let payload = Data(#"{"client_user_id":"u-1"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
        XCTAssertEqual(NiioPush.customer(of: "h.\(payload).s"), "u-1")
        XCTAssertEqual(NiioPush.customer(of: "not-a-token"), "")
    }

    @MainActor
    func testTheFirebaseTokenIsKeptTrimmed() {
        NiioPush.store("  fcm-token \n")
        XCTAssertEqual(NiioPush.storedToken, "fcm-token")
        NiioPush.store("   ")
        XCTAssertNil(NiioPush.storedToken)
    }

    @MainActor
    func testATapBeforeConfigureWaits() {
        NiioChat.reset()
        NiioPush.resetForTests()
        XCTAssertFalse(NiioChat.handleNotificationTap(["aps": [:]]))
        XCTAssertFalse(NiioPush.pendingTap)
        XCTAssertTrue(NiioChat.handleNotificationTap(["niio": "1", "niioChatId": "c9"]))
        XCTAssertTrue(NiioPush.pendingTap)
        XCTAssertEqual(NiioPush.pendingChatId, "c9")
        // Signing out forgets it.
        NiioChat.reset()
        XCTAssertFalse(NiioPush.pendingTap)
    }

    @MainActor
    func testShownWhileTheAppIsOpenUnlessItsChatIsOnScreen() {
        // No chat screen: shown as usual.
        XCTAssertEqual(NiioChat.presentationOptions(for: ["niio": "1", "niioChatId": "c1"]),
                       [.banner, .list, .sound])
    }
}
