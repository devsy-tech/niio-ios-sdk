import UIKit

/// The chat on a panel that comes up from the bottom of the screen, over the
/// app. The customer drags it by the bar at its top edge (or by the chat's
/// heading): up to the whole screen, down to the small size and away.
///
/// Between those two sizes the panel gets shorter, so the message box stays in
/// view; further down it slides off the screen as it is.
@MainActor
final class ChatSheet: UIView {
    private enum Size {
        static let bar: CGFloat = 20
        /// The chat's own heading, right under the bar (niio-frontend, src/app/widget/page.jsx).
        static let heading: CGFloat = 48
        static let corner: CGFloat = 16
        static let leastSmall: CGFloat = 320
        static let flick: CGFloat = 700
        /// How far a finger goes before it counts as dragging.
        static let slop: CGFloat = 10
        static let dim: CGFloat = 0.43
    }

    /// The customer dragged the chat away, or tapped the app above it.
    var onDismiss: () -> Void = {}
    /// What is under the status bar changed.
    var onBarsChange: () -> Void = {}
    /// The panel reaches the very top of the screen, under the status bar.
    private(set) var coversTop = false

    private let defaultBackground: UIColor
    private let card = UIView()
    private let bar = UIView()
    private let pill = UIView()
    private let content: UIView
    private var cardTop: NSLayoutConstraint!
    private var barTop: NSLayoutConstraint!
    private var barHeight: NSLayoutConstraint!

    private var look: ChatWindow
    private var stops = SheetStops(height: 0, smallHeight: nil, leastSmall: 0)
    /// The panel's top edge, from the top of the screen.
    private var edge: CGFloat = 0
    /// Where it rests or is on its way to.
    private var stop = SheetStop.closed
    /// Counts its moves: one cut short by the next doesn't report its end.
    private var moves = 0
    private var dragging = false
    private var edgeAtStart: CGFloat = 0
    /// The customer has sized it: the portal's opening size is not for this one any more.
    private var sized = false
    /// Made full for the keyboard, and small again after it.
    private var raised = false
    private var keyboard = false

    init(look: ChatWindow, background: UIColor, content: UIView) {
        self.look = look
        self.defaultBackground = background
        self.content = content
        super.init(frame: .zero)
        accessibilityViewIsModal = true
        card.clipsToBounds = true
        card.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        card.layer.cornerCurve = .continuous
        // Seen on light and dark backgrounds alike.
        pill.backgroundColor = UIColor(white: 0.5, alpha: 0.5)
        pill.layer.cornerRadius = 2.5

        addSubview(card)
        card.addSubview(bar)
        bar.addSubview(pill)
        card.addSubview(content)
        for view in [card, bar, pill, content] { view.translatesAutoresizingMaskIntoConstraints = false }
        cardTop = card.topAnchor.constraint(equalTo: topAnchor)
        barTop = bar.topAnchor.constraint(equalTo: card.topAnchor)
        barHeight = bar.heightAnchor.constraint(equalToConstant: Size.bar)
        // Gives way while there is no room at all (before the first layout).
        let bottom = content.bottomAnchor.constraint(equalTo: keyboardLayoutGuide.topAnchor)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            cardTop, barTop, barHeight, bottom,
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            pill.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            pill.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            pill.widthAnchor.constraint(equalToConstant: 36),
            pill.heightAnchor.constraint(equalToConstant: 5),
            content.topAnchor.constraint(equalTo: bar.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tappedAbove))
        tap.delegate = self
        addGestureRecognizer(tap)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardShows),
                           name: UIResponder.keyboardWillShowNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardHides),
                           name: UIResponder.keyboardWillHideNotification, object: nil)
        dress()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    // MARK: - How it looks

    /// What the panel is painted with.
    var paint: UIColor { look.color ?? defaultBackground }

    /// Whether that is a light colour, for what the system draws on it.
    var isLight: Bool {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        paint.resolvedColor(with: traitCollection).getRed(&red, green: &green, blue: &blue, alpha: nil)
        return 0.299 * red + 0.587 * green + 0.114 * blue > 0.5
    }

    private func dress() {
        card.backgroundColor = paint
        bar.isHidden = !look.dragBar
        barHeight.constant = look.dragBar ? Size.bar : 0
    }

    /// The portal's settings, once the page has read them.
    func update(_ next: ChatWindow) {
        guard next != look else { return }
        var before = look
        before.background = next.background
        let sizesChange = before != next
        look = next
        dress()
        onBarsChange()
        guard sizesChange else { return }
        stops = stopsFor(height: stops.height)
        guard stop != .closed, !dragging, !raised, !keyboard else { return }
        let gone = stop == .small && stops.small == nil
        go(to: sized && !gone ? stop : openingStop)
    }

    // MARK: - Where it is

    private func stopsFor(height: CGFloat) -> SheetStops {
        SheetStops(height: height, smallHeight: look.dragBar ? look.smallHeight : nil, leastSmall: Size.leastSmall)
    }

    private var openingStop: SheetStop { look.opensSmall && stops.small != nil ? .small : .full }

    /// Below the screen, for the next opening.
    func reset() {
        moves += 1
        stop = .closed
        sized = false
        raised = false
        edge = stops.height
        place()
    }

    /// Comes up from the bottom, unless it is there already.
    func open() {
        guard stop == .closed else { return }
        layoutIfNeeded() // The first time, this measures the screen.
        go(to: openingStop)
    }

    /// Slides away, then calls `then`.
    func close(then: @escaping () -> Void) {
        raised = false
        endEditing(true)
        go(to: .closed, then: then)
    }

    private func go(to next: SheetStop, then: @escaping () -> Void = {}) {
        stop = next
        moves += 1
        let move = moves
        let target = stops.top(next)
        guard window != nil else {
            edge = target
            place()
            return then()
        }
        layoutIfNeeded()
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            self.edge = target
            self.place()
            self.layoutIfNeeded()
        }, completion: { _ in
            if self.moves == move { then() }
        })
    }

    /// Everything that goes by where the top edge is.
    private func place() {
        guard stops.height > 0 else { return } // Not measured yet.
        let rest = stops.small ?? 0
        cardTop.constant = min(edge, rest)
        // Layout doesn't see this: further down, the panel moves as it is.
        card.transform = CGAffineTransform(translationX: 0, y: max(0, edge - rest))
        barTop.constant = max(0, safeAreaInsets.top - edge)
        card.layer.cornerRadius = min(Size.corner, edge)
        let shown = stops.height > rest ? min(max((stops.height - edge) / (stops.height - rest), 0), 1) : 0
        backgroundColor = UIColor.black.withAlphaComponent(Size.dim * shown)
        let covers = edge < max(1, safeAreaInsets.top) / 2
        if covers != coversTop {
            coversTop = covers
            onBarsChange()
        }
    }

    override func layoutSubviews() {
        if bounds.height != stops.height {
            // The first time, or the phone was turned.
            stops = stopsFor(height: bounds.height)
            if stop == .small, stops.small == nil { stop = .full }
            edge = stops.top(stop)
            place()
        }
        super.layoutSubviews()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        place()
    }

    // MARK: - The keyboard

    @objc private func keyboardShows() {
        keyboard = true
        guard window != nil, stop == .small, !dragging else { return }
        raised = true
        go(to: .full)
    }

    @objc private func keyboardHides() {
        keyboard = false
        guard raised else { return }
        raised = false
        if stop == .full, !dragging, stops.small != nil { go(to: .small) }
    }

    // MARK: - Dragging

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            // Caught on its way: from where it is seen to be.
            edge = card.layer.presentation()?.frame.minY ?? edge
            moves += 1
            for view in [self, card, bar, content] { view.layer.removeAllAnimations() }
            dragging = true
            sized = true
            raised = false
            endEditing(true)
            edgeAtStart = edge
            // Without the bit it took to tell, so it doesn't jump. Only that bit: on a
            // slow phone the finger can already be a long way from where it began.
            let moved = pan.translation(in: self).y
            pan.setTranslation(CGPoint(x: 0, y: moved > 0 ? max(moved - Size.slop, 0) : min(moved + Size.slop, 0)),
                               in: self)
            follow(pan)
        case .changed:
            follow(pan)
        case .ended, .cancelled, .failed:
            if pan.state == .ended { follow(pan) }
            dragging = false
            let velocity = pan.state == .ended ? pan.velocity(in: self).y : 0
            let next = stops.afterDrag(top: edge, velocity: velocity, flick: Size.flick)
            if next == .closed { onDismiss() } else { go(to: next) }
        default:
            break
        }
    }

    /// The panel's top edge goes where the finger is.
    private func follow(_ pan: UIPanGestureRecognizer) {
        edge = min(max(edgeAtStart + pan.translation(in: self).y, 0), stops.height)
        place()
    }

    @objc private func tappedAbove() {
        onDismiss()
    }

    /// Up or down, not sideways.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer, pan.delegate === self else { return true }
        let moved = pan.velocity(in: self)
        return abs(moved.y) > abs(moved.x)
    }

    /// On the bar or the chat's heading.
    private func isOnHandle(_ touch: UITouch) -> Bool {
        let y = touch.location(in: card).y
        return y >= 0 && y < barTop.constant + Size.bar + Size.heading
    }
}

extension ChatSheet: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard stop != .closed else { return false }
        if gesture is UIPanGestureRecognizer { return look.dragBar && isOnHandle(touch) }
        return touch.location(in: card).y < 0
    }

    /// The page has recognizers of its own on every touch; they don't hold this up...
    func gestureRecognizer(_ gesture: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gesture is UIPanGestureRecognizer && !(other is UIPanGestureRecognizer)
    }

    /// ...and the page doesn't scroll while its panel is dragged.
    func gestureRecognizer(_ gesture: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gesture is UIPanGestureRecognizer && other is UIPanGestureRecognizer
    }
}
