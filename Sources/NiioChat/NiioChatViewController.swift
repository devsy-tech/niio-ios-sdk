import UIKit
import WebKit

/// The Niio chat widget in a WKWebView: on a panel over the app
/// (``ChatSheet``), or filling a screen the app shows itself. See
/// ``NiioWidget`` for how it talks to the page.
///
/// A screen that closed is kept for a while, with its page: a customer who
/// comes back from a product to the same chat finds it as they left it,
/// without loading it again.
@MainActor
final class NiioChatViewController: UIViewController {
    /// The chat screen while it is on screen.
    static weak var current: NiioChatViewController?
    /// The last screen that closed, and until when it is kept.
    private static var kept: NiioChatViewController?
    private static var keptUntil = Date.distantPast
    private static let keepFor: TimeInterval = 10 * 60

    private let config: NiioChatConfig
    private let tokenProvider: NiioTokenProvider
    /// The chat the page shows (it says so with "niio-widget-chat").
    private(set) var chatId: String?
    /// What the app asked for, and an id for this one opening.
    private var options: NiioChatOptions?
    private var askedChatId: String?
    private var openId = UUID().uuidString
    /// The chat that opening led to, once the page shows it: the customer may
    /// have moved to another since.
    private var openedOn: String?
    private var pageFailed = false
    /// Which ``NiioChat/configure(_:tokenProvider:)`` it was made after.
    private let configuration = NiioChat.configuration
    private var webView: WKWebView!
    /// ``NiioChat/open(chatId:from:)`` shows the chat on a panel;
    /// ``NiioChat/makeViewController(chatId:)`` doesn't.
    private let onPanel: Bool
    private var sheet: ChatSheet?
    /// The panel is on its way out; the screen goes once it is gone.
    private var leavingPanel = false
    private let waiting = UIActivityIndicatorView(style: .medium)
    /// The kept page was moved to another chat, which wakes it as well.
    private var awake = false
    private var currentToken: String?
    private var refreshing = false
    private var tokenTask: Task<Void, Never>?
    private var appeared = false
    /// The first token failed before the screen finished appearing.
    private var failedToOpen = false
    private var closedReported = false
    /// What the customer tapped, told to the app once this screen has gone.
    private var afterClosing: NiioChatEvent?
    /// What the app says for the customer, until the page shows the chat it is for.
    private var unsaid: [String] = []

    init(config: NiioChatConfig, tokenProvider: @escaping NiioTokenProvider, chatId: String?,
         options: NiioChatOptions? = nil, onPanel: Bool = false) {
        self.config = config
        self.onPanel = onPanel
        self.tokenProvider = tokenProvider
        self.chatId = chatId?.isEmpty == false ? chatId : nil
        askedChatId = self.chatId
        self.options = options
        super.init(nibName: nil, bundle: nil)
        switch config.theme {
        case .light: overrideUserInterfaceStyle = .light
        case .dark: overrideUserInterfaceStyle = .dark
        case .system: break
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use NiioChat.open() or NiioChat.makeViewController()") }

    private static let background = UIColor { traits in
        traits.userInterfaceStyle == .dark
            // The widget page's own (niio-frontend, src/lib/web-widget-theme.js).
            ? UIColor(red: 0x20 / 255, green: 0x21 / 255, blue: 0x23 / 255, alpha: 1)
            : .white
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let contents = WKUserContentController()
        contents.addUserScript(WKUserScript(source: NiioWidget.listenerScript,
                                            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        contents.add(WeakMessageHandler(self), name: NiioWidget.handlerName)

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = contents
        configuration.websiteDataStore = .default()
        // Voice notes and calls play in the page, not full screen.
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []

        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        // The page lays itself out; it is kept clear of the notch, the home
        // indicator and the keyboard by the constraints below.
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        #if DEBUG
        if #available(iOS 16.4, *) { web.isInspectable = true }
        #endif
        webView = web
        if onPanel { showOnPanel(web) } else { fill(with: web) }
        waiting.translatesAutoresizingMaskIntoConstraints = false
        web.addSubview(waiting)
        NSLayoutConstraint.activate([
            waiting.centerXAnchor.constraint(equalTo: web.centerXAnchor),
            waiting.centerYAnchor.constraint(equalTo: web.centerYAnchor),
        ])
        // Only if it takes a moment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, !self.painted else { return }
            self.waiting.startAnimating()
        }

        NiioChat.emit(.opened)
        fetchToken(refresh: false) { [weak self] token in
            guard let self else { return }
            self.currentToken = token
            self.loadPage(token: token)
        }
    }

    /// There is something to look at.
    private var painted = false {
        didSet { if painted { waiting.stopAnimating() } }
    }

    /// The whole screen, where the app shows it itself.
    private func fill(with web: WKWebView) {
        paint(Self.background)
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])
    }

    private func showOnPanel(_ web: WKWebView) {
        view.backgroundColor = .clear
        let look = ChatWindow.load(deploymentId: config.deploymentId, dark: isDark)
        let sheet = ChatSheet(look: look, background: Self.background, content: web)
        sheet.onDismiss = { [weak self] in self?.close() }
        sheet.onBarsChange = { [weak self] in self?.setNeedsStatusBarAppearanceUpdate() }
        sheet.frame = view.bounds
        sheet.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(sheet)
        self.sheet = sheet
        paint(sheet.paint)
    }

    private func paint(_ color: UIColor) {
        if !onPanel { view.backgroundColor = color }
        webView.backgroundColor = color
        webView.scrollView.backgroundColor = color
    }

    private var isDark: Bool {
        switch config.theme {
        case .light: return false
        case .dark: return true
        case .system: return traitCollection.userInterfaceStyle == .dark
        }
    }

    /// Dark on a light panel, light on a dark one. While the panel leaves the
    /// top of the screen free the status bar is on your app, dimmed: light.
    override var preferredStatusBarStyle: UIStatusBarStyle {
        guard let sheet else { return .default }
        return sheet.coversTop && sheet.isLight ? .darkContent : .lightContent
    }

    /// VoiceOver's two-finger scrub.
    override func accessibilityPerformEscape() -> Bool { close() }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Self.current = self
        if Self.kept === self { Self.kept = nil }
        guard closedReported else { return }
        // Back on screen after it closed.
        closedReported = false
        leavingPanel = false
        sheet?.reset()
        NiioChat.emit(.opened)
        if !awake { webView.evaluateJavaScript(NiioWidget.wakeScript, completionHandler: nil) }
        awake = false
        sayUnsaid()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appeared = true
        if !leavingPanel { sheet?.open() }
        if failedToOpen { showUnavailable() }
        NiioPush.clearDelivered(chatId: chatId)
    }

    /// Whether the customer is looking at `chatId` now (any chat, if the page
    /// hasn't said which yet or the notification names none).
    static func isShowing(_ chatId: String?) -> Bool {
        guard let screen = current, screen.isViewLoaded, screen.view.window != nil else { return false }
        guard let chatId, let onScreen = screen.chatId else { return true }
        return onScreen == chatId
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if Self.current === self { Self.current = nil }
        let leaving = isBeingDismissed || isMovingFromParent ||
            navigationController?.isBeingDismissed == true
        if leaving && !closedReported {
            closedReported = true
            unsaid = [] // The customer left before it could be said.
            tokenTask?.cancel()
            refreshing = false
            keep()
            NiioChat.emit(.closed)
            // On the next turn, when the app can show a screen of its own.
            if let event = afterClosing {
                afterClosing = nil
                DispatchQueue.main.async { NiioChat.emit(event) }
            }
        }
    }

    // MARK: - Kept after closing

    /// Keeps the screen for a while, if its page agrees to: one with a call or
    /// a recording going ends here.
    private func keep() {
        guard isReady else { return }
        Self.kept = self
        Self.keptUntil = Date().addingTimeInterval(Self.keepFor)
        webView.evaluateJavaScript(NiioWidget.sleepScript) { [weak self] answer, _ in
            if answer as? Bool != true { self?.drop() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.keepFor) { [weak self] in
            if Date() >= Self.keptUntil { self?.drop() }
        }
    }

    private func drop() {
        if Self.kept === self { Self.kept = nil }
    }

    /// The kept screen, on what is asked for: as the customer left it if that
    /// is what it shows, else moved to that chat.
    static func takeKept(chatId: String?, options: NiioChatOptions?, onPanel: Bool) -> NiioChatViewController? {
        guard let screen = kept else { return nil }
        kept = nil
        let free = screen.parent == nil && screen.presentingViewController == nil
        guard free, Date() < keptUntil, screen.onPanel == onPanel, screen.isReady else { return nil }
        let chatId = chatId?.isEmpty == false ? chatId : nil
        if screen.shows(chatId: chatId, options: options) {
            screen.retitle(chatId: chatId, options: options)
        } else {
            screen.awake = true
            screen.go(toChat: chatId, options: options)
        }
        return screen
    }

    /// Its page loaded, and shows the chat it was opened on.
    private var isReady: Bool {
        configuration == NiioChat.configuration && openedOn != nil && !pageFailed
    }

    /// Another customer or widget: a kept screen is not theirs.
    static func forgetKept() {
        kept = nil
    }

    /// Whether the page already shows what is asked for: that chat, or the one
    /// the same options led to. Never for options that start a new chat.
    private func shows(chatId requested: String?, options asked: NiioChatOptions?) -> Bool {
        guard isReady, let openedOn, let chatId else { return false }
        return NiioWidget.isSameChat(
            asked: (requested, asked),
            opened: (askedChatId, options), openedOn: openedOn, onPage: chatId
        )
    }

    /// A kept screen is the first thing to give back when memory runs short.
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        drop()
    }

    /// Opened again while on screen, for another chat (a notification) or from
    /// another place in the app: show that one. Opened as it was closing, it stays.
    func show(chatId requested: String?, options asked: NiioChatOptions? = nil) {
        if leavingPanel {
            leavingPanel = false
            sheet?.open()
            if let event = afterClosing {
                afterClosing = nil
                NiioChat.emit(event)
            }
        }
        let requested = requested?.isEmpty == false ? requested : nil
        if asked?.chatJSON == nil, requested == nil || requested == chatId {
            return retitle(chatId: requested, options: asked)
        }
        go(toChat: requested, options: asked)
        if let requested { NiioPush.clearDelivered(chatId: requested) }
    }

    /// Goes to a chat, or to the one that `asked` leads to. A page that is there
    /// already only looks up that chat; otherwise it is loaded.
    private func go(toChat requested: String?, options asked: NiioChatOptions?) {
        let ready = isReady
        chatId = requested
        askedChatId = requested
        options = asked
        openId = UUID().uuidString
        openedOn = nil
        // Without a token yet, the page loads with these once it comes.
        guard let token = currentToken else { return }
        guard ready else { return loadPage(token: token) }
        let opening = openId
        let script = NiioWidget.openScript(chatId: requested, options: asked, openId: opening)
        webView.evaluateJavaScript(script) { [weak self] answer, _ in
            guard let self, self.openId == opening, answer as? Bool != true else { return }
            self.loadPage(token: self.currentToken ?? token)
        }
    }

    /// The heading asked for with a chat that is there already. One opened by
    /// its id alone (a notification) keeps the heading it has.
    private func retitle(chatId requested: String?, options asked: NiioChatOptions?) {
        guard asked?.title != nil || requested == nil else { return }
        options = NiioChatOptions.titled(options, asked?.title)
        webView.evaluateJavaScript(NiioWidget.titleScript(asked?.title), completionHandler: nil)
    }

    /// Says `text` as the customer, in the chat asked for: now, or once the page
    /// shows it. From there the page waits for the chat's messages and for a
    /// reply being written.
    func say(_ text: String) {
        guard let text = NiioChatOptions.message(text) else { return }
        unsaid.append(text)
        sayUnsaid()
    }

    private func sayUnsaid() {
        // Closed: a kept screen, on its way back.
        guard isReady, !closedReported else { return }
        let texts = unsaid
        unsaid = []
        for text in texts {
            webView.evaluateJavaScript(NiioWidget.sendScript(text)) { answer, _ in
                if answer as? Bool != true { NiioChat.logger.warning("The chat page couldn't send the app's message") }
            }
        }
    }

    private func loadPage(token: String) {
        openedOn = nil
        pageFailed = false
        webView.load(URLRequest(url: NiioWidget.url(config: config, token: token, chatId: chatId,
                                                    options: options, openId: openId, dragBar: onPanel)))
    }

    /// Leaves the chat, however the app showed it. False if the app placed it
    /// where it can't leave by itself (a tab, for example).
    @discardableResult
    func close() -> Bool {
        if leavingPanel { return true }
        if let sheet, let presenter = presentingViewController, presentedViewController == nil {
            leavingPanel = true
            sheet.close { [weak self] in
                // Opened again meanwhile: it stays.
                if self?.leavingPanel == true { presenter.dismiss(animated: false) }
            }
        } else if let navigation = navigationController, navigation.viewControllers.first !== self {
            navigation.popViewController(animated: true)
        } else if let presenter = presentingViewController {
            // From the presenter: with anything this screen itself presents.
            presenter.dismiss(animated: true)
        } else {
            return false
        }
        return true
    }

    /// Tells the app what the customer tapped, after leaving the chat if asked to.
    private func tell(_ event: NiioChatEvent, closing: Bool) {
        guard closing else { return NiioChat.emit(event) }
        guard afterClosing == nil, !closedReported, !leavingPanel else { return }
        afterClosing = event
        if !close() {
            afterClosing = nil
            NiioChat.emit(event)
        }
    }

    // MARK: - Tokens

    /// A token from the app's token provider (which runs off the main thread).
    private func fetchToken(refresh: Bool, then use: @escaping (String) -> Void) {
        let provider = tokenProvider
        tokenTask = Task { [weak self] in
            let result: Result<String, Error>
            do {
                let token = try await provider().trimmingCharacters(in: .whitespacesAndNewlines)
                guard NiioWidget.isSessionToken(token) else { throw NiioChatError.notASessionToken }
                result = .success(token)
            } catch {
                result = .failure(error)
            }
            guard let self, !Task.isCancelled else { return }
            switch result {
            case .success(let token):
                NiioChat.emit(.tokenReceived(refresh: refresh))
                use(token)
            case .failure(let error):
                NiioChat.logger.warning("Token provider failed: \(error.localizedDescription, privacy: .public)")
                NiioChat.emit(.tokenFailed(refresh: refresh, error: error))
                if !refresh {
                    if self.appeared { self.showUnavailable() } else { self.failedToOpen = true }
                }
            }
        }
    }

    /// The widget asked for a new token shortly before its own runs out.
    private func refreshToken() {
        guard !refreshing else { return }
        refreshing = true
        fetchToken(refresh: true) { [weak self] token in
            guard let self else { return }
            self.refreshing = false
            guard token != self.currentToken else { return }
            self.currentToken = token
            self.webView.evaluateJavaScript(NiioWidget.tokenMessage(token), completionHandler: nil)
        }
        // A failed refresh: let the widget ask again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.refreshing = false }
    }

    private func showUnavailable() {
        failedToOpen = false
        let alert = UIAlertController(title: nil, message: "Chat is unavailable right now. Please try again.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in self?.close() })
        present(alert, animated: true)
    }

    // MARK: - Messages from the page

    fileprivate func received(_ message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.host == config.widgetURL.host,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        switch type {
        case "niio-widget-token-request":
            refreshToken()
        case "niio-widget-close":
            close()
        case "niio-widget-chat":
            let id = (body["chatId"] as? String) ?? ""
            chatId = id.isEmpty ? nil : id
            if openedOn == nil { openedOn = chatId }
            sayUnsaid()
            if chatId != nil, Self.kept !== self { NiioPush.clearDelivered(chatId: chatId) }
        case "niio-widget-window":
            let look = ChatWindow(body)
            look.save(deploymentId: config.deploymentId, dark: isDark)
            if let sheet {
                sheet.update(look)
                paint(sheet.paint)
            }
        case "niio-widget-chat-started":
            if let event = NiioWidget.chatStarted(body) { NiioChat.emit(event) }
        case "niio-widget-action":
            if let event = NiioWidget.action(body, chatId: chatId) {
                tell(event, closing: body["closeChat"] as? Bool ?? true)
            }
        default:
            break
        }
    }

    // MARK: - Links

    private func isWidgetPage(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        return url.host == config.widgetURL.host && url.port == config.widgetURL.port
    }

    /// Links in replies open in Safari (or their app), not in place of the chat.
    private func openOutside(_ url: URL) {
        UIApplication.shared.open(url)
    }
}

// MARK: - WKNavigationDelegate

extension NiioChatViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { return decisionHandler(.cancel) }
        let scheme = url.scheme?.lowercased() ?? ""
        if navigationAction.targetFrame?.isMainFrame == false || isWidgetPage(url) ||
            ["about", "blob", "data"].contains(scheme) {
            return decisionHandler(.allow)
        }
        decisionHandler(.cancel)
        openOutside(url)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        painted = true
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        reportFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        reportFailure(error)
    }

    /// iOS ended the page's process (memory pressure): load it again, on the
    /// chat it showed, without starting another or repeating the first message.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if Self.kept === self { return drop() }
        guard let token = currentToken else { return }
        if chatId != nil { options = options?.afterOpening }
        loadPage(token: token)
    }

    private func reportFailure(_ error: Error) {
        let error = error as NSError
        // Cancelled: a newer load, or a link sent to Safari.
        if error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain" && error.code == 102 { return }
        pageFailed = true
        painted = true
        NiioChat.emit(.pageFailed("\(error.localizedDescription) (\(config.widgetURL.host ?? ""))"))
    }
}

// MARK: - WKUIDelegate

extension NiioChatViewController: WKUIDelegate {
    /// Voice notes and calls: the widget's own page may use the microphone.
    /// iOS then asks the customer once, with the app's microphone reason.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard origin.host == config.widgetURL.host, type == .microphone else { return decisionHandler(.deny) }
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else {
            NiioChat.logger.error("Add NSMicrophoneUsageDescription to the app's Info.plist for voice notes and calls")
            return decisionHandler(.deny)
        }
        decisionHandler(.grant)
    }

    /// A link that opens a new window (target="_blank").
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { openOutside(url) }
        return nil
    }
}

/// The page's messages, without the content controller keeping the screen alive.
@MainActor
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var screen: NiioChatViewController?

    init(_ screen: NiioChatViewController) {
        self.screen = screen
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        screen?.received(message)
    }
}
