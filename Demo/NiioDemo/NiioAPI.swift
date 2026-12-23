import Foundation
import NiioChat

enum NiioAPI {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// POST /v1/client/session-token/ -- what a client's own server does.
    static func mintSessionToken(apiURL: String, apiKey: String, clientUserId: String,
                                 deploymentId: String, minutes: Int) async throws -> String {
        guard let url = URL(string: "\(apiURL)/v1/client/session-token/") else {
            throw Failure(errorDescription: "Bad API URL")
        }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "clientUserId": clientUserId,
            "deploymentId": deploymentId,
            "expiresInMinutes": minutes,
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard (200..<300).contains(status) else {
            throw Failure(errorDescription: "HTTP \(status): \(errorMessage(json) ?? String(decoding: data.prefix(200), as: UTF8.self))")
        }
        guard let token = json?["token"] as? String else { throw Failure(errorDescription: "No token in the answer") }
        return token
    }

    /// The server's own words for a failed request, whichever error shape it used.
    private static func errorMessage(_ json: [String: Any]?) -> String? {
        if let detail = json?["detail"] as? String { return detail }
        if let detail = json?["detail"] as? [[String: Any]] { return detail.first?["msg"] as? String }
        return json?["message"] as? String
    }
}

/// The event log shown on the setup screen.
@MainActor
final class EventLog: ObservableObject {
    static let shared = EventLog()
    @Published private(set) var lines: [String] = []
    private let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    func add(_ message: String) {
        // Unbuffered, so the CI smoke test sees it before the app is stopped.
        FileHandle.standardOutput.write(Data("NiioDemo: \(message)\n".utf8))
        lines.insert("\(time.string(from: Date()))  \(message)", at: 0)
        if lines.count > 200 { lines.removeLast(lines.count - 200) }
    }

    func clear() {
        lines.removeAll()
    }
}

/// What the SDK reports, in words for the event log.
func describe(_ event: NiioChatEvent) -> String {
    switch event {
    case .opened: return "Chat opened"
    case .closed: return "Chat closed"
    case .tokenReceived(let refresh): return refresh ? "Widget asked for a new token: sent" : "Token received"
    case .tokenFailed(let refresh, let error):
        return "\(refresh ? "Token refresh" : "Token") failed: \(error.localizedDescription)"
    case .chatStarted(let chatId, let source, let context):
        return "Chat started: \(chatId), from \(source ?? "no source") \(context.isEmpty ? "" : "\(context)")"
    case .action(let name, let data, _): return "Tapped: \(name) \(data.isEmpty ? "" : "\(data)")"
    case .pageFailed(let description): return "Page failed: \(description)"
    case .pushRegistered: return "Registered for push notifications"
    case .pushRegistrationFailed(let error): return "Push registration failed: \(error.localizedDescription)"
    }
}

/// A JWT's claims, read but not verified (the server verifies).
func tokenClaims(_ token: String) -> [String: Any]? {
    let parts = token.split(separator: ".")
    guard parts.count == 3 else { return nil }
    var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while base64.count % 4 != 0 { base64 += "=" }
    guard let data = Data(base64Encoded: base64) else { return nil }
    return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
}

func describeToken(_ token: String) -> String {
    guard let claims = tokenClaims(token) else { return "unreadable token" }
    var until = "?"
    if let exp = claims["exp"] as? Double {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        until = formatter.string(from: Date(timeIntervalSince1970: exp))
    }
    let widget = (claims["deployment_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "none (agent-only token)"
    return "valid until \(until), widget \(widget)"
}
