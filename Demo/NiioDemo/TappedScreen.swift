import NiioChat
import SwiftUI
import UIKit

/// What the demo opens when a customer taps a card in the chat. A real app
/// opens its product, restaurant or order screen here, by the event's name;
/// this one shows the name and the data that arrived.
@MainActor
enum TappedScreen {
    /// The portal can leave the chat open under the app's screen.
    static var chatIsOpen = false

    static func show(name: String, data: [String: String], chatId: String?) {
        guard let presenter = topViewController() else { return }
        let reopen = !chatIsOpen
        let screen = UIHostingController(rootView: TappedView(
            name: name,
            data: data,
            onBackToChat: { [weak presenter] in
                presenter?.dismiss(animated: true) {
                    if reopen { NiioChat.open(chatId: chatId) }
                }
            },
            // With a word from the customer, so the agent goes on from there:
            // "I changed my address", in a real app.
            onSayDone: { [weak presenter] in
                presenter?.dismiss(animated: true) {
                    NiioChat.sendMessage("Done: \(name)", options: try? NiioChatOptions(chatId: chatId))
                }
            },
            onClose: { [weak presenter] in
                presenter?.dismiss(animated: true)
            }
        ))
        presenter.present(screen, animated: true)
        // CI: launch with -returnToChat YES to go back, saying so, without a tap.
        if UserDefaults.standard.bool(forKey: "returnToChat") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { screen.rootView.onSayDone() }
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}

struct TappedView: View {
    let name: String
    let data: [String: String]
    let onBackToChat: () -> Void
    let onSayDone: () -> Void
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(name).font(.body.monospaced())
                } header: {
                    Text("Event")
                } footer: {
                    Text("A card was tapped in the chat. A real app opens its own screen for this event.")
                }
                Section("Data") {
                    if data.isEmpty {
                        Text("None").foregroundColor(.secondary)
                    }
                    ForEach(data.keys.sorted(), id: \.self) { key in
                        HStack {
                            Text(key)
                            Spacer()
                            Text(data[key] ?? "").foregroundColor(.secondary)
                        }
                    }
                }
                Section {
                    Button("Back to the chat") { onBackToChat() }
                    Button("Tell the chat it's done") { onSayDone() }
                }
            }
            .navigationTitle("Opened from the chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { onClose() } }
            }
        }
    }
}
