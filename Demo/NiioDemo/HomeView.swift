import NiioChat
import SwiftUI

/// A place in an app that opens the chat, and what it tells the SDK.
private struct Place: Identifiable {
    let title: String
    let detail: String
    let options: NiioChatOptions?
    var id: String { title }
}

/// The demo store's home screen. "Chat with us" opens the setup screen until
/// the chat is connected, and the chat itself after that.
struct HomeView: View {
    @ObservedObject private var settings = DemoSettings.shared
    @State private var showSetup = false
    @State private var openChatAfterSetup = false
    @State private var confirmDisconnect = false
    @State private var sceneryTapped = false
    @State private var noChatYet = false

    private let teal = Color(red: 0x0F / 255, green: 0x76 / 255, blue: 0x6E / 255)

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    hero
                    Text("Your orders").font(.headline)
                    orders
                    Text("Open the chat from").font(.headline)
                    placeList
                    Text("Shop by category").font(.headline)
                    categories
                    Text("Popular this week").font(.headline)
                    products
                }
                .padding(20)
                .padding(.bottom, 80)
            }
            .background(Color(.systemGroupedBackground))

            // The SDK's own floating button.
            ChatButton(title: "Chat with us") { showSetup = true }
                .fixedSize()
                .padding(20)
        }
        .onAppear { DemoStartup.run() }
        .sheet(isPresented: $showSetup, onDismiss: {
            guard openChatAfterSetup else { return }
            openChatAfterSetup = false
            NiioChat.open()
        }) {
            SetupView {
                openChatAfterSetup = true
                showSetup = false
            }
        }
        .alert("Disconnect chat support?", isPresented: $confirmDisconnect) {
            Button("Cancel", role: .cancel) {}
            Button("Disconnect", role: .destructive) { settings.disconnect() }
        } message: {
            Text("The app forgets its token and API key. Chat with us will ask you to connect again.")
        }
        .alert("This is a demo store: try Chat with us", isPresented: $sceneryTapped) {
            Button("OK", role: .cancel) {}
        }
        .alert("No chat was started yet: open one of the others first", isPresented: $noChatYet) {
            Button("OK", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text("NIIO").font(.title2.bold())
                Text(settings.isConnected ? "● Chat connected" : "Chat not set up")
                    .font(.caption.bold())
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(settings.isConnected ? teal.opacity(0.15) : Color.gray.opacity(0.2))
                    .foregroundColor(settings.isConnected ? teal : .secondary)
                    .clipShape(Capsule())
            }
            Spacer()
            if settings.isConnected {
                Button("Disconnect") { confirmDisconnect = true }.font(.subheadline)
            }
            Button { showSetup = true } label: { Image(systemName: "gearshape") }
                .accessibilityLabel("Setup")
                .padding(.leading, 8)
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Fresh groceries, delivered today").font(.title3.bold()).foregroundColor(.white)
            Text("Free delivery on orders over 100").foregroundColor(.white.opacity(0.9))
            Button("Shop now") { sceneryTapped = true }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundColor(teal)
                .padding(.top, 4)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [teal, teal.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    /// "Get help" on an order: that order's own chat, answered by the agent set
    /// for the source "order" in the widget's settings.
    private var orders: some View {
        let items = [("1001", "Sourdough loaf, cold brew. On its way"), ("1002", "Avocados, 4 pack. Delivered yesterday")]
        return VStack(spacing: 10) {
            ForEach(items, id: \.0) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Order #\(item.0)").font(.subheadline.bold())
                        Text(item.1).font(.footnote).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Get help") { helpWithOrder(item.0) }.font(.subheadline.bold()).tint(teal)
                }
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func helpWithOrder(_ number: String) {
        openChat(try? NiioChatOptions(source: "order", context: ["order_id": number],
                                      initialMessage: "Hi, I want help with my order #\(number)",
                                      title: "Order #\(number)"))
    }

    // Each source has its own chat. Opening from the same place again returns to
    // it, so a first message is sent once.
    private var places: [Place] {
        [
            Place(title: "AI assistant", detail: "Source \"ai\"",
                  options: try? NiioChatOptions(source: "ai")),
            Place(title: "Search for pizza", detail: "Source \"search\": a new chat each time, starting with the search",
                  options: try? NiioChatOptions(source: "search", newChat: true, initialMessage: "pizza")),
            Place(title: "Live chat support", detail: "Source \"live_chat\", with a first message",
                  options: try? NiioChatOptions(source: "live_chat", initialMessage: "Connect me to a live agent")),
            Place(title: "Report an issue", detail: "Source \"report\", with a first message",
                  options: try? NiioChatOptions(source: "report", initialMessage: "I would like to report an issue")),
            Place(title: "Support ticket #501", detail: "Source \"ticket\", with the ticket's id",
                  options: try? NiioChatOptions(source: "ticket", context: ["ticket_id": "501"])),
            Place(title: "The last chat started", detail: "Opened by its chat id", options: lastChat),
        ]
    }

    private var lastChat: NiioChatOptions? {
        guard !settings.lastChatId.isEmpty else { return nil }
        return try? NiioChatOptions(chatId: settings.lastChatId)
    }

    private var placeList: some View {
        VStack(spacing: 10) {
            ForEach(places) { place in
                Button { openChat(place.options) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.title).font(.subheadline.bold()).foregroundColor(.primary)
                        Text(place.detail).font(.footnote).foregroundColor(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private func openChat(_ options: NiioChatOptions?) {
        if !NiioChat.isConfigured {
            showSetup = true
        } else if let options {
            NiioChat.open(options: options)
        } else {
            noChatYet = true
        }
    }

    private var categories: some View {
        let items: [(String, String, Color)] = [
            ("Bakery", "birthday.cake", .orange), ("Coffee", "cup.and.saucer", .brown),
            ("Fresh", "leaf", .green), ("Deals", "tag", .pink),
        ]
        return HStack(spacing: 12) {
            ForEach(items, id: \.0) { item in
                Button { sceneryTapped = true } label: {
                    VStack(spacing: 8) {
                        Image(systemName: item.1).font(.title2).foregroundColor(item.2)
                        Text(item.0).font(.caption).foregroundColor(.primary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private var products: some View {
        let items = [("Sourdough loaf", "12.00"), ("Cold brew, 1 L", "18.50"), ("Avocados, 4 pack", "9.75")]
        return VStack(spacing: 10) {
            ForEach(items, id: \.0) { item in
                Button { sceneryTapped = true } label: {
                    HStack {
                        Text(item.0).foregroundColor(.primary)
                        Spacer()
                        Text(item.1).foregroundColor(.secondary)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }
}

/// The SDK's NiioChatButton in SwiftUI.
struct ChatButton: UIViewRepresentable {
    let title: String?
    let onNotConfigured: () -> Void

    func makeUIView(context: Context) -> NiioChatButton {
        let button = NiioChatButton(title: title)
        button.onNotConfigured = onNotConfigured
        return button
    }

    func updateUIView(_ button: NiioChatButton, context: Context) {
        button.title = title
        button.onNotConfigured = onNotConfigured
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NiioChatButton, context: Context) -> CGSize? {
        uiView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }
}
