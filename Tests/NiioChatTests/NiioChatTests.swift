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
