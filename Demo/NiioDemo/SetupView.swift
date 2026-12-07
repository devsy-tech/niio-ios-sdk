import NiioChat
import SwiftUI
import VisionKit

/// Connecting the chat: QR code, pasted link or by hand; and the event log.
struct SetupView: View {
    /// Connected: close this screen and open the chat.
    let onConnected: () -> Void

    @ObservedObject private var settings = DemoSettings.shared
    @ObservedObject private var log = EventLog.shared
    @Environment(\.dismiss) private var dismiss
    @State private var scanning = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { scanning = true } label: { Label("Scan QR code", systemImage: "qrcode.viewfinder") }
                    Button { pasteLink() } label: { Label("Paste link", systemImage: "doc.on.clipboard") }
                } header: {
                    Text("Connect")
                } footer: {
                    Text("In the portal: Deploy → iOS (or Android) → Show QR code, for a customer.")
                }

                Section("Widget") {
                    TextField("Niio web app URL", text: $settings.widgetURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Widget (deployment) ID", text: $settings.deploymentId)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Niio API URL", text: $settings.apiURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Picker("Theme", selection: $settings.theme) {
                        ForEach(DemoSettings.themes, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                }

                Section("Session token") {
                    Picker("Token", selection: $settings.mintHere) {
                        Text("Scanned or pasted").tag(false)
                        Text("Mint here").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if settings.mintHere {
                        SecureField("API key (testing only)", text: $settings.apiKey)
                        TextField("Client user ID", text: $settings.clientUserId)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Stepper("Expires in \(settings.expiresMinutes) min", value: $settings.expiresMinutes, in: 1...1440)
                    } else {
                        TextField("Session token", text: $settings.pastedToken, axis: .vertical)
                            .lineLimit(1...4)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }

                Section {
                    Button("Open chat") { openChat() }.bold()
                }

                Section {
                    if log.lines.isEmpty {
                        Text("Nothing yet.").foregroundColor(.secondary)
                    } else {
                        ForEach(Array(log.lines.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.caption.monospaced())
                        }
                    }
                } header: {
                    HStack {
                        Text("Event log")
                        Spacer()
                        Button("Clear") { log.clear() }.font(.caption)
                    }
                }
            }
            .navigationTitle("Chat setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .sheet(isPresented: $scanning) {
                ScannerSheet { code in
                    scanning = false
                    use(code)
                }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func pasteLink() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            message = "The clipboard is empty: copy the link from the portal first"
            return
        }
        use(text)
    }

    private func use(_ link: String) {
        if let problem = settings.useWidgetLink(link) {
            message = problem
        } else {
            onConnected()
        }
    }

    private func openChat() {
        if let problem = settings.problem() {
            message = problem
            return
        }
        settings.connect()
        onConnected()
    }
}

/// The phone's camera reading the portal's QR code (VisionKit).
struct ScannerSheet: View {
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    QRScanner(onCode: onCode).ignoresSafeArea()
                } else {
                    Text("This device can't scan here (it needs a camera, and camera access for Niio Demo). Use Paste link.")
                        .multilineTextAlignment(.center).padding()
                }
            }
            .navigationTitle("Scan the QR code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

struct QRScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onCode: (String) -> Void
        private var done = false

        init(onCode: @escaping (String) -> Void) {
            self.onCode = onCode
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let text = code.payloadStringValue {
                    done = true
                    scanner.stopScanning()
                    onCode(text)
                    return
                }
            }
        }
    }
}
