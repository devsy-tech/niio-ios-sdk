import UIKit

/// A floating "chat with us" button that opens the chat. Round with just the
/// icon, or a pill when given a title:
///
/// ```swift
/// let button = NiioChatButton(title: "Chat with us", color: .systemTeal)
/// view.addSubview(button)   // then pin it to a corner
/// ```
///
/// Before ``NiioChat/configure(_:tokenProvider:)`` a tap calls
/// ``onNotConfigured`` (if set) instead.
@MainActor
public final class NiioChatButton: UIButton {
    public static let defaultColor = UIColor(red: 0x0F / 255, green: 0x76 / 255, blue: 0x6E / 255, alpha: 1)

    /// Runs when tapped before the chat is configured (e.g. to sign the customer in).
    public var onNotConfigured: (() -> Void)?

    /// The button's text; nil for a round icon button.
    public var title: String? {
        didSet { update() }
    }

    /// The button's colour.
    public var color: UIColor {
        didSet { update() }
    }

    /// The icon and text colour.
    public var contentColor: UIColor {
        didSet { update() }
    }

    public init(title: String? = nil, color: UIColor = NiioChatButton.defaultColor, contentColor: UIColor = .white) {
        self.title = title
        self.color = color
        self.contentColor = contentColor
        super.init(frame: .zero)
        setUp()
    }

    public required init?(coder: NSCoder) {
        title = nil
        color = Self.defaultColor
        contentColor = .white
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 3)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(greaterThanOrEqualToConstant: 56),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 56),
        ])
        addAction(UIAction { [weak self] _ in self?.tapped() }, for: .touchUpInside)
        update()
    }

    private func update() {
        var configuration = UIButton.Configuration.filled()
        configuration.baseBackgroundColor = color
        configuration.baseForegroundColor = contentColor
        configuration.cornerStyle = .capsule
        configuration.image = UIImage(systemName: "message.fill",
                                      withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold))
        if let title, !title.isEmpty {
            var text = AttributedString(title)
            text.font = UIFont.systemFont(ofSize: 15, weight: .bold)
            configuration.attributedTitle = text
            configuration.imagePadding = 10
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 20)
        } else {
            configuration.attributedTitle = nil
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        }
        self.configuration = configuration
        accessibilityLabel = (title?.isEmpty == false) ? title : "Open chat"
    }

    private func tapped() {
        guard NiioChat.isConfigured else {
            onNotConfigured?()
            return
        }
        NiioChat.open(from: nearestViewController())
    }

    private func nearestViewController() -> UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let screen = current as? UIViewController { return screen }
            responder = current.next
        }
        return nil
    }
}
