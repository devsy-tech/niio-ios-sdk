# Niio iOS SDK

Add your Niio chat agent to an iOS app as in-app chat support. The SDK shows the
same chat widget you set up in the Niio portal: its agent, permissions, colours and
empty-chat screen all come from the portal, so changes there reach your app without
an app update.

- iOS 15 or newer, Swift Package Manager
- No dependencies beyond Apple's frameworks
- Streaming replies, voice notes, talk mode (speaking with the agent), attachments, chat history,
  product cards that open your own screens, push notifications, light and dark themes
- **Flutter** and **React Native** apps: use the plugin and package in the
  [Niio Android SDK's repository](https://github.com/devsy-tech/niio-android-sdk), which have this SDK inside

**In this guide:** [How it works](#how-it-works) · Set up: [widget](#1-create-an-ios-widget),
[tokens](#2-make-session-tokens-on-your-server), [SDK](#3-add-the-sdk), [open the chat](#4-open-the-chat) ·
Optional: [open it from an order](#5-open-it-from-an-order-a-ticket-search-optional),
[open your screens from it](#6-open-your-screens-from-the-chat-optional),
[push notifications](#7-push-notifications-optional) ·
[What the customer sees](#what-the-customer-sees) ·
[What you set in the portal](#what-you-set-in-the-portal) ·
[What happens when...](#what-happens-when) ·
[If something doesn't work](#if-something-doesnt-work) · [Reference](#reference) ·
[Versions](#versions)

## How it works

| Part | What it does |
|---|---|
| **The widget**, in the Niio portal | Decides everything about the chat: which agent answers, what customers may do, how it looks, what its notifications say. Your app has a change the next time the chat opens. |
| **Your server** | Keeps your Niio API key and makes a *session token* for the customer who is signed in to your app: a short-lived pass to that customer's chats, on that widget, and nothing else. |
| **The SDK**, in your app | Asks your server for the token, shows the chat on a panel over your app, and tells your app what happens in it. |

When a customer taps "Chat with us":

1. `NiioChat.open()` brings the panel up, and the SDK asks your *token provider* (the
   function you give to `configure`) for a token.
2. The chat loads with the widget's settings and the customer's chat: its last messages, and
   older ones as they scroll up.
3. The customer writes, and the agent's reply appears as it is written.
4. A minute before the token runs out the SDK asks your token provider for a fresh one, so a
   long chat goes on without a break.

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

`clientUserId` is the customer's ID in Niio. Add each customer once, from your server, and keep the
`id` you get with their account:

```bash
curl -X POST "https://api.niio.ai/v1/users/client/" \
  -H "Content-Type: application/json" \
  -H "X-API-Key: YOUR_API_KEY" \
  -d '{ "name": "Sara Ahmed", "email": "sara@example.com" }'
# -> { "id": "THE_CUSTOMER_UUID", ... }
```

`expiresInMinutes` is 1 to 1440 (30 if you leave it out). Short is fine: the SDK asks for a new token by itself.

## 3. Add the SDK

In Xcode: **File → Add Package Dependencies…**, enter
`https://github.com/devsy-tech/niio-ios-sdk` and choose the latest version. Or in a
`Package.swift`:

```swift
.package(url: "https://github.com/devsy-tech/niio-ios-sdk", from: "1.4.0")
```

Add to your app's **Info.plist** (the chat's voice notes, talk mode and photo attachments):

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

| | |
|---|---|
| `title` | The button's text. Without it, a round icon button. |
| `color` | The button's colour. Teal if you leave it out. |
| `contentColor` | The icon's and text's colour. White if you leave it out. |
| `onNotConfigured` | Runs on a tap before `configure`, for example to ask the customer to sign in. |

Its colours are your app's own: the portal's colours are for the chat.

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

If your project has chat webhooks, `conversation.message` carries the same two on its chat, as `appSource` and
`appContext`.

## 6. Open your screens from the chat (optional)

What the agent shows can open a screen of your app: a product or restaurant card when it
is tapped, and the buttons on its other cards, such as *Change address* or an order's
*View details*. In the portal, open the agent → **Tools → Tool Display**:

- **Carousels** → *When a customer taps a card*, for products and restaurants;
- **Cards** → a card's **Buttons**, for each button.

Choose *Send an event* there, and set:

- **Event name**, such as `open_product` or `change_address`: your app decides which screen
  that is.
- **Data**: names of your choosing, each filled from a field of the item (its id, its
  restaurant's id...) or with the same text every time. Values arrive as text.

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
  the phone runs short of memory. After that the same chat loads afresh.
- **Names you don't know.** Ignore them: more can be added in the portal without an app
  update.
- **Values come from the chat page.** Look the item up by its id, as you would for any
  link into your app; don't take a price or a permission from them.
- A card or button can also open a link instead: a web page, a phone number (`tel:`) or
  your app's own scheme. Those need no code here.

### Say something in the chat for the customer

When the customer has finished on your screen, tell the chat. It comes back, and the agent
answers the text as the customer's own message:

```swift
NiioChat.sendMessage("I changed my address", options: try NiioChatOptions(chatId: chatId))
```

- **Which chat.** The one your options lead to; here, the one the customer came from (the
  event's `chatId`). Without options it is the chat on screen, or the customer's newest.
- **When.** At once. If the chat is still loading, or the agent is writing a reply, it is
  sent as soon as that is done.
- It is sent every time, however long the chat is. `initialMessage`
  ([5](#5-open-it-from-an-order-a-ticket-search-optional)) is only for a chat where nothing
  has been said yet.
- Up to 4000 characters. A blank text only opens the chat.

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

## What the customer sees

From top to bottom. *Permission* names the switch in the widget's settings that hides it.

| In the chat | What it does |
|---|---|
| **Drag bar** | At the top edge of the panel. Pulled up, the chat fills the screen; pulled down, it gets small, then closes. The heading can be dragged too. With the chat small, a tap on your app above it closes it. |
| **Heading** | "Chat", the text set in the portal, or the one your app gives as it opens the chat. |
| **New chat** | Starts another chat. It shows once something has been said in this one. *Permission: New chat.* |
| **Your chats** | The list of the customer's chats, to go back to any of them. *Permission: Chat list.* |
| **X** | Closes the chat. |
| **Messages** | Replies appear as they are written. Links open in Safari. When a person from your team takes over, a line in the chat says so and they answer in the same chat. |
| **Round arrow button** | Shows while the customer has scrolled up, with the number of new messages. A tap goes to the latest one. The chat never jumps down by itself while they are reading. |
| **"Thinking", "Searching…"** | What the agent is doing before it answers. |
| **Suggested replies** | Ready answers some agents offer under a message. A tap sends one. |
| **Product and restaurant cards** | What the agent found, side by side. What a tap does is set on the agent: see [6](#6-open-your-screens-from-the-chat-optional). |
| **Other cards** | What you set up for the agent's tools: an order's status with its progress, a button that calls you, one that opens your address screen. Set on the agent, in Tool Display → Cards. |
| **Thumbs up / down** | Rate a reply; a small window then asks for a reason and a comment. *Permission: Like / dislike replies.* |
| **+** | Attaches pictures (up to 10, 20 MB each), a video or documents from the phone, or a photo taken there and then. One kind in a message; keep the message under 30 MB. |
| **Microphone** | Records a voice note. After stopping, the customer can listen to it, send it or throw it away. The agent gets its words as text. |
| **Talk** | Talk mode: the customer speaks with the agent and hears it answer, in the same chat, where what is said is also written. The bar at the bottom shows who is speaking, with Mute and End. *Permission: Talk mode;* the agent's own talk mode must be on as well. |
| **Send / Stop** | Send shows once there is something to send. While the agent answers it is Stop, which ends the reply there. |

## What you set in the portal

**Deploy → iOS → your widget.** Apps already installed get every change here the next time the
chat opens, without a new version of your app.

| Setting | What it does |
|---|---|
| **General** | |
| Name | For you, to tell your widgets apart. Customers don't see it. |
| Chat agent | The agent that answers. |
| Active | Off: the chat says it isn't available, and no new session tokens can be made for this widget. |
| **Permissions** | *What is off is hidden in the chat, and the server refuses it too.* |
| Like / dislike replies | The thumbs under replies. |
| Chat list | The list of the customer's chats. Off: they only see the chat that opens. |
| New chat | The button that starts another chat. Off: customers go on with the chat they have, one for each place in your app you open the chat from. |
| Talk mode | The Talk button. The agent must have it on too: the agent → **Talk mode** tab. |
| **Appearance** | |
| Heading | The text at the top. `Order #{order_id}` fills in what your app gives as `context`. |
| Chat window → Close button, Drag bar | How customers close the chat. One of the two always stays on. |
| Chat window → Opens, Small height | Whether the chat opens small or over the whole screen, and how tall small is (40 to 90% of the screen). |
| Carousel cards | How many cards show side by side: 1, 2 or 3. |
| Colours | Every colour in the chat, once for light and once for dark. Start with **Main colours**: the rest follows them until you give a part its own. The preview beside them shows the part you are changing. |
| **Empty chat** | The text and picture of a chat nothing has been said in, and where they sit. |
| **Notifications** | The Firebase key, on or off, the notification's heading, and whether it shows the message or always the same text. See [7](#7-push-notifications-optional). |

What a tap on a card does is set on the **agent**, not on the widget, so it is the same wherever that
agent is used.

## What happens when...

| | |
|---|---|
| **The customer closes the chat and opens it again** | For ten minutes it comes back as they left it, without loading. Talk mode ends when the chat closes; a voice note being recorded stops, and waits to be sent or thrown away. |
| **They leave while the agent is answering** | The reply is finished anyway. It is there when they come back, and a notification says so if those are on. |
| **You open the chat from somewhere else in the app** | It moves to that place's chat, without loading everything again. |
| **You ask for `newChat` but New chat is off** | The portal decides: the customer goes on with the chat they have from that place. |
| **The keyboard comes up in a small chat** | The chat takes the whole screen, and is small again after. |
| **Your token provider fails** | As the chat opens: a short message, a `.tokenFailed` event, and the chat closes. Later: the SDK is asked again every 15 seconds, and only when the token has run out does the chat say the session expired. Closing and opening it starts afresh. |
| **There is no internet** | The page can't load and your app gets `.pageFailed`. Opening the chat again tries again. |
| **The customer signs out** | Call `reset()`: it forgets the customer, clears what the chat stored on the phone, stops their notifications and closes the chat. |
| **Another customer signs in** | Call `configure` again. A chat kept from the last customer isn't shown to the next one. |

## If something doesn't work

| What you see | Why, and what to do |
|---|---|
| "Chat is unavailable right now" and the chat closes | Your token provider failed, or gave something that isn't a token. `.tokenFailed` has the error. Try the `curl` from [2](#2-make-session-tokens-on-your-server). |
| The token request answers 404 | The customer or the widget isn't in the project your API key belongs to. |
| The token request answers 403 or 409 | 403: the widget's **Active** is off, or your API key's role may not make tokens. 409: it has no agent; pick one in General. |
| `open` returns false and nothing opens | It was called before `configure`. |
| `NiioChatOptions` throws | A `source` or a name in `context` has a space or another character that isn't allowed. |
| No Talk button | It needs two switches: **Talk mode** in the widget's Permissions, and the agent's own **Talk mode** tab. |
| No New chat button | It shows after the first message, if the New chat permission is on. |
| Voice notes and talk mode are turned down | `NSMicrophoneUsageDescription` is missing from Info.plist, or the customer refused the microphone (Settings → your app). |
| A tapped card does nothing | *When a customer taps a card* isn't set for that tool on the agent, or the app has an SDK older than 1.2.0. |
| A card's button isn't there | It sends an event, and nothing would hear it: the app has an SDK older than 1.2.0, and no link is set for that case. |
| Your app doesn't hear the tap | There is one listener, and a later one replaces it. Handle every event in the same one. |
| Colours didn't change | They were set for the other theme. A phone in dark mode uses the Dark ones, unless you give `configure` a theme. |
| No notifications | Check, in order: **Send notifications** is on; the key is from the *same* Firebase project as your app; your APNs key is in Firebase; notifications are allowed on the phone; your app got `.pushRegistered`. Then **Send test notification** in the portal says what Firebase answered. |
| A tapped notification opens your app but not the chat | `handleNotificationTap` isn't called in `didReceive`, or another object is the notification centre's delegate. |

## Reference

| | |
|---|---|
| `NiioChatConfig(deploymentId:widgetURL:apiURL:theme:)` | `deploymentId` is the widget's ID; throws if it isn't a UUID. `theme` picks the widget's Light or Dark colours; `.system` follows the phone. `widgetURL` defaults to `https://app.niio.ai`; `apiURL` only for a non-default Niio API. |
| `NiioChat.configure(_:tokenProvider:)` | Call again to change widget or customer. |
| `NiioChat.open(chatId:from:)` | `chatId` is optional (the customer's newest chat). Returns false before `configure`. |
| `NiioChat.open(options:from:)` | From a place in your app: `NiioChatOptions(source:context:newChat:initialMessage:chatId:title:)`, which throws for a `source` or `context` name that isn't letters, digits, `-`, `_` and `.`. |
| `NiioChat.makeViewController(chatId:)`, `makeViewController(options:)` | The chat screen, to show yourself (without the panel). |
| `NiioChat.sendMessage(_:options:from:)` | Says a text in the chat as the customer, and shows the chat. `options` are optional: the chat to say it in. False if `configure` wasn't called. |
| `NiioChat.close()` | Closes the chat if it is open. |
| `NiioChat.reset()` | For sign-out: forgets the configuration and the widget's stored data, closes the chat, and unregisters the phone from push notifications. |
| `NiioChat.setPushToken(_:)` | The phone's Firebase token. |
| `NiioChat.presentationOptions(for:)` | How to show a Niio notification while the app is open (`willPresent`). |
| `NiioChat.handleNotificationTap(_:)` | Opens the chat a tapped notification is for. False if it isn't Niio's. |
| `NiioChat.isNiioNotification(_:)` | Whether a notification is Niio's. |
| `NiioChat.isConfigured` | Whether `configure` was called, and `reset` not since. |
| `NiioChat.version` | This SDK's version. |
| `NiioChat.onEvent` | Hears the events below, on the main thread. One listener. |

**Events** (`NiioChatEvent`)

| Event | When | What it carries |
|---|---|---|
| `.opened` | The chat came on screen. | |
| `.closed` | The chat closed: its X, a drag, or your app. | |
| `.chatStarted` | A new chat was started: by your options, by the New chat button, or because the customer had none. | `chatId`, `source`, `context` |
| `.action` | The customer tapped a card or button set to send an event. | `name`, `data`, `chatId` |
| `.tokenReceived` | Your token provider gave a token. | `refresh`: false for the first one of an opening |
| `.tokenFailed` | Your token provider failed. The first time, the chat closes. | `refresh`, `error` |
| `.pageFailed` | The chat page couldn't load. | What went wrong, as text |
| `.pushRegistered` | This phone gets the customer's notifications. | |
| `.pushRegistrationFailed` | It couldn't be registered. Tried again on the next `configure`. | The error |

Later versions can add events: give a `switch` over them a `default`.

**Look.** The chat screen's colours come from the widget's settings in the portal. It
keeps clear of the notch, the home indicator and the keyboard. Links in replies open
in Safari.

**Tokens.** If the token provider fails when the chat opens, the customer sees "Chat
is unavailable right now" and the chat closes, with a `.tokenFailed` event. If a
refresh fails, the widget asks again, and the customer sees "session expired" only
if the token runs out.

**Microphone.** The chat asks for the microphone only when the customer first records
a voice note or uses talk mode. Without `NSMicrophoneUsageDescription` voice notes and
talk mode are turned down (iOS would otherwise stop the app).

## Versions

Most settings in the portal work with every version. These need the SDK from:

| iOS SDK | What it added |
|---|---|
| 1.1.0 | Push notifications. |
| 1.2.0 | Opening the chat with `source`, `context`, `newChat` and `initialMessage`; `.chatStarted`; cards and buttons that open your screens. |
| 1.2.1 | A closed chat comes back as it was, without loading. |
| 1.3.0 | The panel with its drag bar and small size (older versions open full screen with the X); `title`; moving to another chat without loading the page again. |
| 1.4.0 | `sendMessage`. |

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
event's name and data, and **Back to the chat** returns to it as it was; **Tell the chat it's done** also
says so in the chat. **Disconnect** goes back to the setup screen.

## Building and releasing

GitHub Actions builds the SDK, runs its tests, builds the demo app and runs it in the
iOS Simulator against a stand-in widget page (`scripts/smoke-test.sh`). To release,
set `NiioChat.version` in `Sources/NiioChat/NiioChat.swift`, then push a tag:
`git tag 1.0.1 && git push origin 1.0.1`. Swift Package Manager serves the tag, and
the Release workflow makes a GitHub release.
