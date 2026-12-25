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

**The panel.** The chat comes up on a panel over your app. How the customer closes it is
set in the portal (your widget → Appearance → **Chat window**): the chat's X, a bar at the
top edge to drag, or both; and whether it opens over the whole screen or at a smaller
size. Dragged up it takes the whole screen, dragged down it gets small and then closes.
A phone on its side has no small size.

`NiioChat.open()` presents it over your top screen, which stays in view behind it: iOS
doesn't call that screen's `viewWillAppear` when the chat closes. If you refresh
something there, do it on the `.closed` event. To show the chat yourself (for example
pushed on a navigation controller), use `NiioChat.makeViewController()`: it fills the
screen you give it, without the panel and always with its X.

## 5. Open it from an order, a ticket, search... (optional)

Say where the chat is opened from and what it is about, and each place gets its own
chat:

```swift
let options = try NiioChatOptions(
    source: "order",
    context: ["order_id": order.id],
    initialMessage: "Hi, I want help with my order #\(order.number)"
)
NiioChat.open(options: options)
```

| Option | |
|---|---|
| `source` | Where in your app the chat is opened from: `order`, `ticket`, `search`... The agent sees it. |
| `context` | What it is about, such as an order id. The agent sees it. Up to 20 short values. |
| `newChat` | Start another chat even if the customer has one from there. |
| `initialMessage` | Sent as the customer's own first message, once, and only in a chat where nothing has been said yet. |
| `chatId` | Open this chat, one you kept. If it isn't this customer's any more, the other options decide. |
| `title` | The chat's heading this time, such as `Order #5`, in place of the one set in the portal. |

- **Which chat opens.** The customer's latest chat with the same `source` *and* `context`,
  so a second tap on the same order goes back to its chat. If there is none, a new one
  starts. Without options, `open` shows the customer's newest chat, wherever it was
  started from.
- **`context` isn't proof.** Anyone can change what an app sends, so the agent is told
  it is unverified. Don't let it decide what a customer may see.
- **The heading without an app update.** The portal's heading (Appearance → Heading) can
  name what you put in `context`: `Order #{order_id}`. A `title` from the app goes first.

You don't need to keep chat ids: the same `source` and `context` find the chat again. To
link the chat with your order or ticket on your side, listen for new chats:

```swift
NiioChat.onEvent = { event in
    if case .chatStarted(let chatId, let source, let context) = event, source == "order" {
        myBackend.linkChat(orderId: context["order_id"], chatId: chatId)
    }
}
```

## 6. Open your screens from the chat (optional)

The product and restaurant cards the agent shows can open a screen of your app. In the
portal, open the agent → **Tools → Tool Display → Carousels → When a customer taps a
card** → *Send an event*, and set:

- **Event name**, such as `open_product`: your app decides which screen that is.
- **Data**: names of your choosing, each filled from a field of the tapped item (its id,
  its restaurant's id...) or with the same text every time. Values arrive as text.

Your app hears it as an event (`NiioChat.onEvent` holds one listener, so handle every event you use in
the same one):

```swift
NiioChat.onEvent = { event in
    if case .action(let name, let data, _) = event {
        switch name {
        case "open_product": openProduct(data["product_id"])
        case "open_restaurant": openRestaurant(data["restaurant_id"])
        default: break
        }
    }
}
```

- **The chat closes first**, then your app gets the event, with its own screen back in
  front. Turn *Close the chat first* off in the portal if your app shows its screen over
  the chat.
- **Going back.** Open the event's `chatId` and the customer is back in that chat as they
  left it, without loading it again. The SDK keeps a closed chat for ten minutes, unless
  the phone runs short of memory or a call was going on in it. After that the same chat
  loads afresh.
- **Names you don't know.** Ignore them: more can be added in the portal without an app
  update.
- **Values come from the chat page.** Look the item up by its id, as you would for any
  link into your app; don't take a price or a permission from them.
- A card can also open a link instead: a web page, a phone number (`tel:`) or your app's
  own scheme. Those need no code here.

## 7. Push notifications (optional)

When support or the AI replies while the customer is out of the chat, their iPhone
gets a notification; tapping it opens that chat. Niio sends it with **your app's
Firebase project**, which passes it to Apple, so your app needs Firebase Cloud
Messaging (most apps already have it) with your **APNs key** uploaded to Firebase
(Firebase console → Project settings → Cloud Messaging → Apple app configuration).

**In the portal** (Deploy → iOS → your widget → Notifications): upload your Firebase
service-account key (Firebase console → Project settings → Service accounts →
Generate new private key), turn notifications on, and choose whether they show the
message text. **Send test notification** checks it end to end.

**In your app**, three hooks:

```swift
import FirebaseMessaging
import NiioChat
import UserNotifications

// 1. Give Niio the phone's Firebase token: at start-up, and when it changes.
Messaging.messaging().token { token, _ in NiioChat.setPushToken(token) }

extension AppDelegate: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken token: String?) {
        NiioChat.setPushToken(token)
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    // 2. While the app is open: shown unless that chat is on screen.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let info = notification.request.content.userInfo
        if NiioChat.isNiioNotification(info) {
            completionHandler(NiioChat.presentationOptions(for: info))
        } else {
            completionHandler([.banner, .sound])   // ...your own notifications
        }
    }

    // 3. A tapped notification opens its chat.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if !NiioChat.handleNotificationTap(response.notification.request.content.userInfo) {
            // ...your own notifications
        }
        completionHandler()
    }
}
```

- Ask for permission as you do for your other notifications
  (`UNUserNotificationCenter.current().requestAuthorization`), and register with
  `UIApplication.shared.registerForRemoteNotifications()`.
- The phone is registered for the configured widget and customer after each
  `configure`; `reset()` (sign-out) unregisters it, so the next customer doesn't get
  the last one's replies. Call `reset()` before your app forgets the customer's
  login, so your token provider can still answer.
- A tap before `configure` (the customer isn't signed in yet) waits: the chat opens
  when you configure.
- A later reply in the same chat replaces its notification, and opening the chat
  clears it.

## Reference

| | |
|---|---|
| `NiioChatConfig(deploymentId:widgetURL:apiURL:theme:)` | Throws if the ID isn't a UUID. `widgetURL` defaults to `https://app.niio.ai`; `apiURL` only for a non-default Niio API. |
| `NiioChat.configure(_:tokenProvider:)` | Call again to change widget or customer. |
| `NiioChat.open(chatId:from:)` | `chatId` is optional (the customer's newest chat). Returns false before `configure`. |
| `NiioChat.open(options:from:)` | From a place in your app: `NiioChatOptions(source:context:newChat:initialMessage:chatId:title:)`, which throws for a `source` or `context` name that isn't letters, digits, `-`, `_` and `.`. |
| `NiioChat.makeViewController(chatId:)`, `makeViewController(options:)` | The chat screen, to show yourself (without the panel). |
| `NiioChat.close()` | Closes the chat if it is open. |
| `NiioChat.reset()` | Forgets the configuration and the widget's stored data, closes the chat, and unregisters the phone from push notifications. |
| `NiioChat.setPushToken(_:)` | The phone's Firebase token. |
| `NiioChat.presentationOptions(for:)` | How to show a Niio notification while the app is open (`willPresent`). |
| `NiioChat.handleNotificationTap(_:)` | Opens the chat a tapped notification is for. False if it isn't Niio's. |
| `NiioChat.isNiioNotification(_:)` | Whether a notification is Niio's. |
| `NiioChat.isConfigured` | |
| `NiioChat.onEvent` | `NiioChatEvent`s on the main thread: `.opened`, `.closed`, `.tokenReceived`, `.tokenFailed`, `.chatStarted`, `.action`, `.pageFailed`, `.pushRegistered`, `.pushRegistrationFailed`. |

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

`Demo/` is the **NIIO** app, a pretend shop with a *Chat with us* button built on
this SDK. Its Xcode project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
cd Demo && xcodegen generate && open NiioDemo.xcodeproj
```

**On an iPhone without a paid Apple developer account:** download
`niio-iphone-unsigned-<version>.ipa` from a
[release](../../releases/latest) and install it with
[Sideloadly](https://sideloadly.io) (Windows or Mac, iPhone on USB) and a free Apple
ID. Then on the iPhone, trust your Apple ID once in Settings → General → VPN & Device
Management. It runs for 7 days, then install it again. Push notifications need a paid
account, so they won't arrive in this build.

To try a widget: tap **Chat with us**, then **Scan QR code**, and scan the QR code from
**Deploy → iOS → Show QR code** in the portal (or copy the widget link and use
**Paste link**). **Get help** on an order then opens that order's own chat, with
`source: "order"`; **Open the chat from** has the other sources, first messages and
opening a chat by its id. A tapped card that sends an event opens a screen with the
event's name and data, and **Back to the chat** returns to it as it was. **Disconnect** goes back to the setup screen.

## Building and releasing

GitHub Actions builds the SDK, runs its tests, builds the demo app and runs it in the
iOS Simulator against a stand-in widget page (`scripts/smoke-test.sh`). To release,
set `NiioChat.version` in `Sources/NiioChat/NiioChat.swift`, then push a tag:
`git tag 1.0.1 && git push origin 1.0.1`. Swift Package Manager serves the tag, and
the Release workflow makes a GitHub release.
