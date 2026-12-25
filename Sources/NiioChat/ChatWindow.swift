import UIKit

/// How the chat screen opens and closes, as set in the Niio portal (Deploy ->
/// iOS -> Appearance -> Chat window). The widget page says it once it has read
/// it ("niio-widget-window"); it is kept, so the next screen starts with it.
struct ChatWindow: Equatable {
    /// A bar at the top edge to drag the chat by.
    var dragBar = true
    /// Opens at the small size rather than over the whole screen.
    var opensSmall = false
    /// How much of the screen's height the small size takes, 0 to 1.
    var smallHeight: CGFloat = 0.6
    /// The chat's own background ("#rrggbb"), for the bar and while the page loads.
    var background: String?

    init() {}

    /// The page's message, or what ``stored`` gave.
    init(_ said: [String: Any]) {
        dragBar = said["dragBar"] as? Bool ?? true
        opensSmall = said["opens"] as? String == "small"
        let percent = (said["smallHeight"] as? NSNumber)?.doubleValue ?? 60
        smallHeight = min(max(CGFloat(percent) / 100, 0.4), 0.9)
        background = said["background"] as? String
    }

    var color: UIColor? {
        guard let background, background.count == 7, background.hasPrefix("#"),
              let value = UInt32(background.dropFirst(), radix: 16) else { return nil }
        return UIColor(red: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    // MARK: - Kept on the phone

    private var stored: [String: Any] {
        var all: [String: Any] = ["dragBar": dragBar, "opens": opensSmall ? "small" : "full",
                                  "smallHeight": Int((smallHeight * 100).rounded())]
        if let background { all["background"] = background }
        return all
    }

    private static func key(_ deploymentId: String, dark: Bool) -> String {
        "window.\(deploymentId).\(dark ? "dark" : "light")"
    }

    private static let defaults = UserDefaults(suiteName: "ai.niio.chat") ?? .standard

    static func load(deploymentId: String, dark: Bool) -> ChatWindow {
        defaults.dictionary(forKey: key(deploymentId, dark: dark)).map { ChatWindow($0) } ?? ChatWindow()
    }

    func save(deploymentId: String, dark: Bool) {
        Self.defaults.set(stored, forKey: Self.key(deploymentId, dark: dark))
    }
}

/// Where the chat's top edge comes to rest.
enum SheetStop {
    case full, small, closed
}

/// The places the chat's top edge rests at on a screen this tall, counted from
/// the top of the screen. There is no small size where it would be shorter than
/// `leastSmall` (a phone on its side): the chat is full or closed.
struct SheetStops {
    let height: CGFloat
    let small: CGFloat?

    init(height: CGFloat, smallHeight: CGFloat?, leastSmall: CGFloat) {
        self.height = height
        if let share = smallHeight, height * share >= leastSmall {
            small = height * (1 - share)
        } else {
            small = nil
        }
    }

    func top(_ stop: SheetStop) -> CGFloat {
        switch stop {
        case .full: return 0
        case .small: return small ?? 0
        case .closed: return height
        }
    }

    /// Where a chat let go of at `top` goes: with a flick to the next place that
    /// way (`velocity` is downwards; a flick is faster than `flick`), otherwise
    /// to the nearest one. It closes once a third of what showed is gone.
    func afterDrag(top: CGFloat, velocity: CGFloat, flick: CGFloat) -> SheetStop {
        if velocity < -flick {
            if let small, top > small { return .small }
            return .full
        }
        if velocity > flick {
            if let small, top < small { return .small }
            return .closed
        }
        let rest = small ?? 0
        if top > rest + (height - rest) / 3 { return .closed }
        if let small, top > small / 2 { return .small }
        return .full
    }
}
