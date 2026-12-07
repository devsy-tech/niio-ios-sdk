# Niio iOS SDK

Add your Niio chat agent to an iOS app as in-app chat support. The SDK shows the
same chat widget you set up in the Niio portal: its agent, permissions, colours and
empty-chat screen all come from the portal, so changes there reach your app without
an app update.

- iOS 15 or newer, Swift Package Manager
- No dependencies beyond Apple's frameworks
- Streaming replies, voice notes, voice calls, attachments, chat history, light and dark themes

## 1. Create an iOS widget

In the Niio portal, open **Deploy → iOS** and create a widget: pick its agent and
what customers may do. Copy its **widget ID**.

## 2. Make session tokens on your server

The chat runs as one of your customers, with a short-lived session token. Your
**server** makes it with your Niio API key. The key must never be in the app, because
anyone can read it out of an app.

```bash
curl -X POST "https://api.niio.ai/v1/client/session-token/" \
  -H "Content-Type: application/json" \
  -H "X-API-Key: YOUR_API_KEY" \
  -d '{
    "clientUserId": "THE_CUSTOMER_UUID",
    "deploymentId": "YOUR_WIDGET_ID",
    "expiresInMinutes": 30
  }'
# -> { "token": "eyJ...", "expiresAt": "..." }
```

Give your app an endpoint that returns a token for the signed-in customer.

## 3. Add the SDK

In Xcode: **File → Add Package Dependencies…**, enter
`https://github.com/devsy-tech/niio-ios-sdk` and choose the latest version. Or in a
`Package.swift`:

```swift
.package(url: "https://github.com/devsy-tech/niio-ios-sdk", from: "1.0.0")
```

Add to your app's **Info.plist** (the chat's voice notes, calls and photo attachments):

```xml
<key>NSMicrophoneUsageDescription</key>
<string>Record voice notes and talk to support in the chat.</string>
<key>NSCameraUsageDescription</key>
<string>Take photos to send in the chat.</string>
```

## 4. Open the chat

```swift
import NiioChat

// Once the customer is signed in (at start-up if they stay signed in):
try NiioChat.configure(
    NiioChatConfig(deploymentId: "YOUR_WIDGET_ID", theme: .system)   // or .light / .dark
) {
    // Runs off the main thread, before the chat opens and again shortly
    // before each token expires. Return a token from YOUR server.
    try await myBackend.fetchNiioSessionToken()
}

// Your "Chat with us" button (UIKit or SwiftUI):
NiioChat.open()

// When the customer signs out:
NiioChat.reset()
```

Or use the ready-made floating button (UIKit):

```swift
let button = NiioChatButton(title: "Chat with us")   // no title: a round icon button
button.onNotConfigured = { /* e.g. ask the customer to sign in */ }
button.translatesAutoresizingMaskIntoConstraints = false
view.addSubview(button)
NSLayoutConstraint.activate([
    button.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
    button.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
])
```

`NiioChat.open()` presents the chat full screen over your top screen. To show it
yourself (for example pushed on a navigation controller), use
`NiioChat.makeViewController()`.

## Reference

| | |
|---|---|
| `NiioChatConfig(deploymentId:widgetURL:apiURL:theme:)` | Throws if the ID isn't a UUID. `widgetURL` defaults to `https://app.niio.ai`; `apiURL` only for a non-default Niio API. |
| `NiioChat.configure(_:tokenProvider:)` | Call again to change widget or customer. |
| `NiioChat.open(chatId:from:)` | `chatId` is optional (the customer's latest chat). Returns false before `configure`. |
| `NiioChat.makeViewController(chatId:)` | The chat screen, to show yourself. |
| `NiioChat.reset()` | Forgets the configuration and the widget's stored data, and closes the chat. |
| `NiioChat.isConfigured` | |
| `NiioChat.onEvent` | `NiioChatEvent`s on the main thread: `.opened`, `.closed`, `.tokenReceived`, `.tokenFailed`, `.pageFailed`. |

**Look.** The chat screen's colours come from the widget's settings in the portal. It
keeps clear of the notch, the home indicator and the keyboard. Links in replies open
in Safari.

**Tokens.** If the token provider fails when the chat opens, the customer sees "Chat
is unavailable right now" and the chat closes, with a `.tokenFailed` event. If a
refresh fails, the widget asks again, and the customer sees "session expired" only
if the token runs out.

**Microphone.** The chat asks for the microphone only when the customer first records
a voice note or starts a call. Without `NSMicrophoneUsageDescription` voice notes and
calls are turned down (iOS would otherwise stop the app).

## Demo app

`Demo/` is **Niio Demo Mart**, a pretend shop with a *Chat with us* button built on
this SDK. Its Xcode project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
cd Demo && xcodegen generate && open NiioDemo.xcodeproj
```

To try a widget: tap **Chat with us**, then **Scan QR code**, and scan the QR code from
**Deploy → iOS → Show QR code** in the portal (or copy the widget link and use
**Paste link**). **Disconnect** goes back to the setup screen.

## Building and releasing

GitHub Actions builds the SDK, runs its tests, builds the demo app and runs it in the
iOS Simulator against a stand-in widget page (`scripts/smoke-test.sh`). To release,
set `NiioChat.version` in `Sources/NiioChat/NiioChat.swift`, then push a tag:
`git tag 1.0.1 && git push origin 1.0.1`. Swift Package Manager serves the tag, and
the Release workflow makes a GitHub release.
