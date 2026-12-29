import AppKit
import WebKit

/// A website's alert, confirm, prompt or sign-in, drawn as Zigzag's own sheet over the page that asked: who's asking,
/// what they say, their fields, and Zigzag buttons. It belongs to that page, so it dims only its pane, never the
/// sidebar or another tab, goes with the tab when another is in front and comes back with it. From a page's second
/// dialog on, it offers to block the rest, so a page stuck showing dialogs can't take the window hostage.
final class PageDialogSheet: NSView {
    struct Field {
        let placeholder: String
        var value: String = ""
        var secure = false
    }

    enum Result {
        case confirmed([String])
        /// Answered another way (`answer(tag:with:)`), with these values.
        case given([String])
        case cancelled
        /// Nobody answered: the page or window it was about went, the load it was about was stopped, or it was settled
        /// elsewhere.
        case left
        /// Don't show this page's dialogs any more (until it loads something new).
        case blocked
        /// The picked index, and whether "always" was on.
        case chose(index: Int, remember: Bool)
    }

    /// What a question is about, and so when it goes unanswered.
    enum Subject {
        /// The page, until another is in its place.
        case page
        /// What the page is loading (a sign-in, a certificate), until that stops or another page is in its place.
        case load
        /// The proxy every page goes through, until it's answered or its page closes: others wait on it.
        case proxy
    }

    /// An entry in a choice list (e.g. a certificate a site asks for).
    struct Choice {
        let title: String
        let detail: String
    }

    /// Saved passwords a sign-in sheet offers, behind a quiet button: picking one fills the fields with what `fill`
    /// gives (nil leaves them as they are).
    struct SavedLogins {
        let logins: [Credential]
        let origin: Origin
        let fill: (Credential) async -> [String]?
    }

    private let panel = FloatingPanelView()
    private let header: DialogHeader
    private let body: NSTextField
    /// The message again, never shown, for measuring it cut to a number of lines.
    private let bodyRuler: NSTextField
    private let bodyScroll = OverlayScrollView()
    private var inputs: [FilledField] = []
    private let buttons = DialogButtons()
    private let confirm: PillButton
    private let cancel = PillButton(title: String(localized: "Cancel", comment: "Button in a page's JavaScript dialog sheet."), style: .plain)
    private let block = PillButton(title: String(localized: "Block Dialogs", comment: "Button in a page's JavaScript dialog sheet, once it has shown a second dialog."), style: .quiet)
    private let saved = PillButton(title: String(localized: "Saved Passwords", comment: "Button in a site's HTTP sign-in sheet: lists the passwords saved for the site, to fill one in."), style: .quiet)
    private var savedLogins: SavedLogins?
    private var choiceRows: [ChoiceRow] = []
    private let choiceScroll = NSScrollView()
    private let choiceList = FlippedView()
    private var chosen = 0 { didSet { for (index, row) in choiceRows.enumerated() { row.isSelected = index == chosen } } }
    private var rememberPill: ChoicePill?
    private var savedMenu: AutofillMenu?
    /// Says which question it answers, so another way of answering it (an extension) can close it.
    private var answers: String?
    private var subject = Subject.page
    private var monitor: Any?
    private var closeObserver: Any?
    /// The page that asked, when a page did: the sheet sits on it, and goes when the page does.
    private weak var page: WKWebView?
    /// The window it was asked in: closing that window answers it, even while its tab isn't in front.
    private weak var homeWindow: NSWindow?
    private static var open: [WeakBox] = []
    private struct WeakBox { weak var sheet: PageDialogSheet? }
    private var completion: (Result) -> Void
    /// Wider when its buttons need it, narrower in a narrow pane, so it never runs past the page it belongs to.
    private var width: CGFloat { min(buttons.dialogWidth(), max(240, bounds.width - Tokens.Space.x4 * 2)) }
    private let pad = Tokens.Dialog.padding

    private init(title: String, message: String, fields: [Field], confirmTitle: String, cancelTitle: String?, showsCancel: Bool, offersBlock: Bool,
                 savedLogins: SavedLogins?, choices: [Choice], remember: String?, completion: @escaping (Result) -> Void) {
        header = DialogHeader(title: title)
        let shown = message.prefix(Self.longestMessage), text = shown.endIndex < message.endIndex ? String(shown) + "…" : message
        body = NSTextField(wrappingLabelWithString: text)
        bodyRuler = NSTextField(wrappingLabelWithString: text)
        confirm = PillButton(title: confirmTitle, style: .prominent)
        self.completion = completion
        super.init(frame: .zero)
        if let cancelTitle { cancel.title = cancelTitle }
        wantsLayer = true
        [body, bodyRuler].forEach { $0.font = Tokens.Font.body() }
        body.textColor = Tokens.Color.textPrimary
        body.isSelectable = true
        bodyScroll.drawsBackground = false
        bodyScroll.borderType = .noBorder
        bodyScroll.useSlimScroller()
        bodyScroll.documentView = body
        addSubview(panel)
        [header, bodyScroll, buttons].forEach { panel.addSubview($0) }
        for field in fields {
            let input = FilledField(placeholder: field.placeholder, secure: field.secure)
            input.stringValue = field.value
            panel.addSubview(input)
            inputs.append(input)
        }
        if !choices.isEmpty {
            choiceScroll.drawsBackground = false
            choiceScroll.borderType = .noBorder
            choiceScroll.useSlimScroller()
            choiceScroll.documentView = choiceList
            panel.addSubview(choiceScroll)
            for (index, choice) in choices.enumerated() {
                let row = ChoiceRow(choice)
                row.onClick = { [weak self] _ in self?.chosen = index }
                row.onDoubleClick = { [weak self] in
                    self?.chosen = index
                    self?.accept()
                }
                choiceList.addSubview(row)
                choiceRows.append(row)
            }
            // Set directly: observers don't fire for properties set in their own class's init.
            choiceRows.first?.isSelected = true
            if let remember {
                let pill = ChoicePill(title: remember)
                pill.isOn = true
                panel.addSubview(pill)
                rememberPill = pill
            }
        }
        buttons.trailing = showsCancel ? [cancel, confirm] : [confirm]
        buttons.stacksWhenNarrow = true
        if offersBlock {
            block.toolTip = String(localized: "Don’t let this page show more dialogs", comment: "Tooltip of Block Dialogs in a page's JavaScript dialog sheet.")
            buttons.leading = [block]
        } else if let savedLogins, !savedLogins.logins.isEmpty {
            self.savedLogins = savedLogins
            buttons.leading = [saved]
            saved.onClick = { [weak self] _ in self?.toggleSavedMenu() }
        }
        confirm.onClick = { [weak self] _ in self?.accept() }
        cancel.onClick = { [weak self] _ in self?.finish(.cancelled) }
        block.onClick = { [weak self] _ in self?.finish(.blocked) }
        panel.onLayout = { [weak self] in self?.layoutPanel() }
        setAccessibilityRole(.sheet)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    /// Return, the main button or a double-click on a choice. A choice takes none in its first half second on screen:
    /// one meant for the page would send a certificate unread.
    private func accept() {
        guard choiceRows.isEmpty || Toast.acceptsAction(shownAt: shownAt) else { return }
        finishChoosing()
    }

    /// The selected choice if there's a list, else the fields' contents.
    private func finishChoosing() {
        if choiceRows.isEmpty { finish(.confirmed(inputs.map(\.stringValue))) }
        else { finish(.chose(index: chosen, remember: rememberPill?.isOn ?? false)) }
    }

    /// Arrow keys move the selection and keep it visible.
    private func moveChoice(_ step: Int) {
        guard !choiceRows.isEmpty else { return }
        chosen = min(max(0, chosen + step), choiceRows.count - 1)
        choiceList.scrollToVisible(choiceRows[chosen].frame)
    }

    @MainActor
    static func ask(in window: NSWindow, title: String, message: String, fields: [Field] = [], confirmTitle: String = String(localized: "OK", comment: "Button that answers a page's JavaScript dialog sheet."),
                    cancelTitle: String? = nil, showsCancel: Bool, offersBlock: Bool, page: WKWebView? = nil, about subject: Subject = .page, savedLogins: SavedLogins? = nil, tag: String? = nil,
                    choices: [Choice] = [], remember: String? = nil) async -> Result {
        // Over the page that asked, so it stays with its tab; a dialog without a page covers the window.
        guard let host = page ?? window.contentView else { return .cancelled }
        // One at a time on a page: a second question (two sign-ins at once) waits for the first, never stacks on it.
        let key = ObjectIdentifier(host)
        let turn = Turn(subject: subject, tag: tag, page: page.map(ObjectIdentifier.init))
        queue[key, default: []].append(turn)
        defer { end(turn, on: key) }
        if queue[key]?.first !== turn { await withCheckedContinuation { turn.start = $0 } }
        // What it was about went while it waited.
        guard !turn.isOver else { return .left }
        return await present(in: window, host: host, title: title, message: message, fields: fields, confirmTitle: confirmTitle,
                             cancelTitle: cancelTitle, showsCancel: showsCancel, offersBlock: offersBlock, page: page, subject: subject,
                             savedLogins: savedLogins, tag: tag, choices: choices, remember: remember)
    }

    /// A question's place among its page's.
    private final class Turn {
        let subject: Subject
        let tag: String?
        let page: ObjectIdentifier?
        /// Set while it waits.
        var start: CheckedContinuation<Void, Never>?
        var isOver = false
        init(subject: Subject, tag: String?, page: ObjectIdentifier?) {
            self.subject = subject
            self.tag = tag
            self.page = page
        }
        func begin() {
            start?.resume()
            start = nil
        }
    }

    /// Each page's questions, the one up first and then those waiting for it.
    private static var queue: [ObjectIdentifier: [Turn]] = [:]

    /// `turn` is done: the next on its page starts.
    private static func end(_ turn: Turn, on key: ObjectIdentifier) {
        let wasFirst = queue[key]?.first === turn
        queue[key]?.removeAll { $0 === turn }
        if wasFirst { queue[key]?.first?.begin() }
        if queue[key]?.isEmpty == true { queue[key] = nil }
    }

    /// Those of `turns` that match go without being shown, answered at once.
    private static func drop(_ turns: [Turn]?, where matches: (Turn) -> Bool) {
        for turn in turns ?? [] where matches(turn) {
            turn.isOver = true
            turn.begin()
        }
    }

    @MainActor
    private static func present(in window: NSWindow, host: NSView, title: String, message: String, fields: [Field], confirmTitle: String,
                                cancelTitle: String?, showsCancel: Bool, offersBlock: Bool, page: WKWebView?, subject: Subject, savedLogins: SavedLogins?, tag: String?,
                                choices: [Choice], remember: String?) async -> Result {
        return await withCheckedContinuation { continuation in
            let sheet = PageDialogSheet(title: title, message: message, fields: fields, confirmTitle: confirmTitle, cancelTitle: cancelTitle, showsCancel: showsCancel,
                                        offersBlock: offersBlock, savedLogins: savedLogins, choices: choices, remember: remember) { continuation.resume(returning: $0) }
            sheet.page = page
            sheet.matchPage()
            // The page turned dark or light while it asks: the sheet turns with it.
            sheet.pageToken = sheet.pageTab?.changed.observe { [weak sheet] change in
                if [.themeColor, .darkPage, .pdf, .settings, .webView].contains(change) { sheet?.matchPage() }
                if [.pdf, .settings, .reader].contains(change), let sheet, let page = sheet.page { sheet.place(over: page) }
            }
            sheet.answers = tag
            sheet.subject = subject
            sheet.homeWindow = window
            open = open.filter { $0.sheet != nil } + [WeakBox(sheet: sheet)]
            // Closing the window doesn't take its views down with it: its question goes unanswered, not on waiting. Its tab
            // may be out of sight, or have moved to another window, so it's the window it's on now, else where it asked.
            sheet.closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak sheet] note in
                let closing = ObjectIdentifier(note.object as AnyObject)
                MainActor.assumeIsolated {
                    guard let sheet, let window = sheet.window ?? sheet.homeWindow, ObjectIdentifier(window) == closing else { return }
                    sheet.finish(.left)
                }
            }
            sheet.layer?.backgroundColor = sheet.cgColor(Tokens.Color.scrim)
            sheet.monitor = EventMonitors.add(matching: .keyDown) { [weak sheet] event in
                guard let sheet, let window = sheet.window, event.window === window else { return event }
                return sheet.handle(event, in: window)
            }
            // A background tab's sheet waits until the tab is in front (`viewDidMoveToWindow` shows it). In front,
            // What's New makes way for it.
            WhatsNewSheet.makeRoom(in: host.window)
            sheet.place(over: host)
        }
    }

    /// Every key while it's on screen. Return answers (the page asked, and is waiting), or presses the button Tab
    /// reached; Escape cancels. Only when the keyboard is on its page: typing in the sidebar's address, or another pane,
    /// stays there.
    func handle(_ event: NSEvent, in window: NSWindow) -> NSEvent? {
        // A menu open in the window has the keys.
        guard ownsKeyboard, !MenuPanel.isOpen(in: window) else { return event }
        // Return that commits a word being composed (Chinese, Japanese) belongs to the field.
        if (window.firstResponder as? NSTextView)?.hasMarkedText() == true { return event }
        // While the saved passwords are listed, the keys choose among them.
        if let menu = savedMenu {
            switch event.keyCode {
            case 125: menu.move(1); return nil
            case 126: menu.move(-1); return nil
            case 36, 76: if case .login(let login)? = menu.selected { pickSaved(login) }; return nil
            case 53: closeSavedMenu(); return nil
            default: break
            }
        }
        let plain = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        switch event.keyCode {
        case 36, 76:
            // A button Tab reached takes Return itself.
            if plain, buttons.focused != nil { return event }
            // Held down since the page had it, Return never makes a choice.
            if choiceRows.isEmpty || !event.isARepeat { accept() }
            return nil
        case 125 where !choiceRows.isEmpty: moveChoice(1); return nil
        case 126 where !choiceRows.isEmpty: moveChoice(-1); return nil
        case 53: finish(cancel.superview == nil ? .confirmed([]) : .cancelled); return nil
        // The list of Zigzag Minis and Capture, over the page too, take keys of their own.
        case _ where MiniListPanel.isOpen(in: window) || (window.windowController as? BrowserWindowController)?.capture.isActive == true: return event
        case 48 where plain:
            window.moveFocus(among: inputs.map(\.field) + [rememberPill].compactMap { $0 } + buttons.onScreenOrder, backward: event.modifierFlags.contains(.shift))
            return nil
        default:
            guard page != nil, !Self.isShortcut(event) else { return event }
            // Typing stops here rather than go on to the page underneath, as it would from a button too. Only the
            // dialog's text and Space on a button take it.
            let focused = hasKeyboard ? window.firstResponder : nil
            return focused is NSTextView || (focused is InteractiveView && plain && event.keyCode == 49) ? event : nil
        }
    }

    /// Not typing: ⌘ or ⌃ with a key, a function key (F12), or keys a menu item or an extension answers to, as ⌥ alone
    /// also types characters (@ on a German keyboard).
    private static func isShortcut(_ event: NSEvent) -> Bool {
        if !event.modifierFlags.isDisjoint(with: [.command, .control]) { return true }
        guard let combo = Shortcuts.combo(from: event), let key = combo.key.unicodeScalars.first else { return false }
        return (NSF1FunctionKey...NSF35FunctionKey).contains(Int(key.value)) || BrowserWindow.menuItem(for: event, in: NSApp.mainMenu) != nil
            || ExtensionShortcuts.extensionUsing(combo) != nil
    }

    /// Into `host`, or where it's seen while `host` isn't: in what covers the page (`Tab.pageCover`), or over a page not
    /// shown yet, which is transparent with all in it (`Tab.hidePage`).
    private func place(over host: NSView) {
        let unseen = page?.alphaValue == 0 ? page?.superview : nil
        let base = pageTab?.pageCover ?? unseen ?? host
        guard superview !== base else { return }
        frame = base === unseen ? host.frame : base.bounds
        autoresizingMask = [.width, .height]
        base.addSubview(self)
        if liesOverPage { pageTab?.standInChanged() }
    }

    private var pageToken: SignalToken?
    private var pageTab: Tab? { page?.uiDelegate as? Tab }
    /// Over a page not shown yet, rather than in it.
    private var liesOverPage: Bool { superview != nil && superview === page?.superview }

    /// Light or dark as the page it covers, as the site's question card is (`PermissionPrompt.look`, #300): a light
    /// space's window doesn't put a light sheet on a dark page. Without a page, the window's.
    private func matchPage() {
        guard let page else { return }
        let name = Self.look(of: page)
        if appearance?.name != name { appearance = name.flatMap(NSAppearance.init(named:)) }
    }

    static func look(of page: WKWebView) -> NSAppearance.Name? {
        PermissionPrompt.look(pageColor: (page.uiDelegate as? Tab)?.pageColor, pageLook: page.appearance?.name)
    }

    /// The scrim's color is set once as a layer color: set again in the other mode.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.backgroundColor = cgColor(Tokens.Color.scrim)
    }

    /// Whether the keyboard is with this dialog: in one of its fields, or on the page or viewer it covers.
    private var ownsKeyboard: Bool {
        guard let responder = window?.firstResponder as? NSView else { return page == nil }
        if hasKeyboard { return true }
        guard let page else { return true }
        return responder.isDescendant(of: page) || pageTab?.pageCover.map { responder.isDescendant(of: $0) } == true
    }

    /// In one of its own fields or buttons.
    private var hasKeyboard: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }

    /// Where typing goes once it's answered: the page, which hands it on to a viewer over it, or Reader's article.
    private var typingPlace: NSView? { pageTab?.readerWebView ?? page }

    /// Answered another way (an extension gave the sign-in it asks for, or another page's sheet did): the sheets tagged
    /// so go, with these values. Whether one was up to answer.
    @discardableResult
    static func answer(tag: String, with values: [String]) -> Bool {
        let tagged = open.compactMap(\.sheet).filter { $0.answers == tag && $0.isUp }
        tagged.forEach { $0.finish(.given(values)) }
        open = open.filter { $0.sheet?.isUp == true }
        return !tagged.isEmpty
    }

    /// Nothing is left to ask: the question tagged so goes unanswered, also while it waits its turn.
    static func cancel(tag: String) {
        for turns in queue.values { drop(turns) { $0.tag == tag } }
        for box in open where box.sheet?.answers == tag && box.sheet?.isUp == true { box.sheet?.finish(.left) }
        open = open.filter { $0.sheet?.isUp == true }
    }

    /// The same for the one asked on `page` (nil: over a window); another page's stays.
    static func cancel(tag: String, on page: WKWebView?) {
        let asker = page.map(ObjectIdentifier.init)
        for turns in queue.values { drop(turns) { $0.tag == tag && $0.page == asker } }
        for box in open where box.sheet?.answers == tag && box.sheet?.isUp == true && box.sheet?.page === page { box.sheet?.finish(.left) }
        open = open.filter { $0.sheet?.isUp == true }
    }

    // MARK: Saved passwords

    /// The saved passwords, in the menu that fills a sign-in form, under the button.
    private func toggleSavedMenu() {
        if savedMenu != nil { closeSavedMenu(); return }
        guard let savedLogins else { return }
        let menu = AutofillMenu(items: savedLogins.logins.prefix(8).map { .login($0) }, origin: savedLogins.origin)
        menu.onPick = { [weak self] item in if case .login(let login) = item { self?.pickSaved(login) } }
        let anchor = convert(saved.bounds, from: saved)
        let width = min(max(anchor.width, 260), 360), height = menu.contentHeight
        var y = anchor.maxY + Tokens.Space.x1
        if y + height > bounds.maxY - Tokens.Space.x2 { y = anchor.minY - Tokens.Space.x1 - height }
        let x = min(max(anchor.minX, Tokens.Space.x2), bounds.maxX - width - Tokens.Space.x2)
        menu.frame = NSRect(x: x, y: max(Tokens.Space.x2, y), width: width, height: height)
        addSubview(menu)
        menu.grow(from: anchor)
        menu.present()
        savedMenu = menu
    }

    private func closeSavedMenu() {
        savedMenu?.removeFromSuperview()
        savedMenu = nil
    }

    private func pickSaved(_ login: Credential) {
        closeSavedMenu()
        guard let fill = savedLogins?.fill else { return }
        Task { @MainActor [weak self] in
            guard let values = await fill(login), let self, self.superview != nil else { return }
            for (input, value) in zip(self.inputs, values) { input.stringValue = value }
            self.window?.makeFirstResponder(self.inputs.last?.field)
        }
    }

    #if DEBUG
    /// For the debug bridge: each dialog showing, its title and fields, a secure field only as its length.
    static func debugState() -> [[String: Any]] {
        open.compactMap(\.sheet).filter(\.isUp).map { sheet in
            ["title": sheet.header.title.stringValue, "fields": sheet.inputs.map { $0.field is NSSecureTextField ? "\($0.stringValue.count) characters" : $0.stringValue },
             "savedButton": sheet.saved.superview != nil, "savedMenu": sheet.savedMenu != nil,
             "choices": sheet.choiceRows.map(\.choice.title), "chosen": sheet.chosen, "remember": sheet.rememberPill.map { $0.isOn } as Any]
        }
    }

    /// Opens the saved passwords' menu on the sign-in sheet showing.
    static func debugShowSaved() {
        open.compactMap(\.sheet).first { $0.savedMenu == nil && $0.saved.superview != nil }?.toggleSavedMenu()
    }

    /// Debug: picks a choice in the first choice sheet, sets "always" if given, and continues.
    static func debugChoose(_ index: Int, remember: Bool?) {
        guard let sheet = open.compactMap(\.sheet).first(where: { $0.isUp && !$0.choiceRows.isEmpty }) else { return }
        sheet.chosen = min(max(0, index), sheet.choiceRows.count - 1)
        if let remember { sheet.rememberPill?.isOn = remember }
        sheet.finishChoosing()
    }

    /// Debug: Cancel on every showing dialog (OK for an alert), like Escape.
    static func debugCancel() {
        for sheet in open.compactMap(\.sheet) where sheet.isUp { sheet.finish(sheet.cancel.superview == nil ? .confirmed([]) : .cancelled) }
    }

    /// Debug: the main button on every showing dialog, like Return.
    static func debugConfirm() {
        for sheet in open.compactMap(\.sheet) where sheet.isUp { sheet.finishChoosing() }
    }
    #endif

    /// A viewer can receive Escape before the sheet's local monitor. Only take it
    /// when the keyboard is in the covered viewer and nothing else is in front.
    static func takesViewerEscape(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.keyCode == 53, !open.isEmpty,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              let window = event.window, let controller = window.windowController as? BrowserWindowController,
              let responder = window.firstResponder as? NSView,
              let sheet = open.reversed().compactMap(\.sheet).first(where: { $0.isUp && $0.window === window }),
              let viewer = sheet.pageTab?.pageCover, sheet.superview === viewer,
              responder.isDescendant(of: viewer), !sheet.hasKeyboard,
              !controller.escIsForWhatsInFront else { return false }
        return sheet.handle(event, in: window) == nil
    }

    /// A page dialog (alert, sign-in) shows over `window` or over its front page.
    static func isShowing(in window: NSWindow?) -> Bool {
        guard let window else { return false }
        return open.contains { $0.sheet?.isUp == true && $0.sheet?.window === window }
    }

    /// A dialog of this page's is up, also while its tab is out of sight.
    static func isUp(on page: WKWebView) -> Bool {
        open.contains { $0.sheet?.isUp == true && $0.sheet?.page === page }
    }

    /// The loading card waits until the sheet leaves the page holder. Answering a sheet
    /// can remove it from `open` before the fade ends.
    static func blocksLoadingCard(on page: WKWebView) -> Bool {
        if isUp(on: page) { return true }
        return page.superview?.subviews.contains { ($0 as? PageDialogSheet)?.page === page } == true
    }

    /// The page closed (its tab, or a new process): its dialogs answer "cancel" and go, and those waiting their turn are
    /// never shown. As `left`, what's about `subjects` goes unanswered.
    static func cancel(for page: WKWebView, about subjects: Set<Subject> = [.page, .load, .proxy], as result: Result = .cancelled) {
        drop(queue[ObjectIdentifier(page)]) { subjects.contains($0.subject) }
        for sheet in open.compactMap(\.sheet) where sheet.page === page && subjects.contains(sheet.subject) { sheet.finish(result) }
        open = open.filter { $0.sheet?.isUp == true }
    }

    private func finish(_ result: Result) {
        if let monitor { EventMonitors.remove(monitor) }
        monitor = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        pageToken = nil
        // Typing goes back to the page, not nowhere.
        if let window, let responder = window.firstResponder as? NSView, responder.isDescendant(of: self) {
            window.makeFirstResponder(typingPlace)
        }
        let completion = self.completion
        self.completion = { _ in }
        let pageTab = liesOverPage ? self.pageTab : nil
        // The loading card takes the place back once the sheet has faded: over it, it would cut the fade short.
        let leave: @MainActor () -> Void = {
            self.removeFromSuperview()
            pageTab?.standInChanged()
        }
        // Fades out faster than it appeared and passes clicks through at once; instantly when hidden (tab behind,
        // window closing).
        if window != nil {
            isLeaving = true
            panel.dismiss()
            Tokens.Motion.fadeBackdrop(self, entering: false, completion: leave)
        } else {
            leave()
        }
        completion(result)
    }

    /// Set while fading out: no longer up, clicks reach the page.
    private var isLeaving = false
    private var isUp: Bool { superview != nil && !isLeaving }
    override func hitTest(_ point: NSPoint) -> NSView? { isLeaving ? nil : super.hitTest(point) }
    /// Reappears without animation when its tab comes back.
    private var hasShown = false
    /// When it last came on screen.
    var shownAt = Date.distantFuture

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard monitor != nil else { return }
        guard let window else {
            // Over the whole window, and that window went: the page hears "cancel" rather than waiting forever. On a
            // page, it's only that page's tab going out of sight; it waits for the tab to come back.
            if page == nil { finish(.cancelled) }
            return
        }
        shownAt = Date()
        needsLayout = true
        layoutSubtreeIfNeeded()
        // In the window only to be pictured: it arrives, and takes the keyboard, once its tab is shown.
        guard pageTab?.isHeldOutOfSight != true else { return }
        // First appearance: dimming fades in as the sheet grows from just below center.
        if hasShown {
            panel.present(arrival: .instant)
        } else {
            hasShown = true
            alphaValue = 0
            Tokens.Motion.fadeBackdrop(self, entering: true)
            panel.growsFrom = Tokens.Motion.sheetOrigin
            panel.present(arrival: .pop)
            Announcement.post(Words.sentences(header.title.stringValue, body.stringValue), priority: .high)
        }
        if bodyScrolls { bodyScroll.flashScrollers() }
        // The card puts the keyboard on the page as the tab comes in front; the dialog's field takes it after that.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window === window else { return }
            if let first = self.inputs.first {
                window.makeFirstResponder(first.field)
            } else if !(window.firstResponder is NSView), let place = self.typingPlace {
                // Nothing has the keyboard: the page does, so Return answers.
                window.makeFirstResponder(place)
            }
        }
    }

    // Clicks, scrolling and right-clicks on the backdrop don't reach the page underneath. A click there puts away the
    // saved passwords' menu.
    override func mouseDown(with event: NSEvent) { closeSavedMenu() }
    override func rightMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    /// A page can send any amount of text: past this many characters it ends in "…".
    private static let longestMessage = 10_000
    /// The message's height cut to `lines`, or whole for 0.
    private func bodyHeight(lines: Int) -> CGFloat {
        bodyRuler.maximumNumberOfLines = lines
        return ceil(bodyRuler.sizeThatFits(NSSize(width: width - pad * 2 + Label.inset * 2, height: 1_000_000)).height)
    }
    /// The message's height, and as shown: up to 12 lines, fewer in a short pane so the buttons stay in view. The rest
    /// scrolls, and what shows ends partway through a line, so it's seen to go on.
    private var bodyHeight: CGFloat = 0
    private var shownBodyHeight: CGFloat = 0
    private var bodyScrolls: Bool { bodyHeight > shownBodyHeight }
    private let fieldHeight = Tokens.Metric.controlHeight
    /// Up to four visible; more scroll.
    private var choicesHeight: CGFloat {
        choiceRows.isEmpty ? 0 : CGFloat(min(choiceRows.count, 4)) * ChoiceRow.height + Tokens.Space.x2
    }
    private var rememberHeight: CGFloat { rememberPill == nil ? 0 : Tokens.Metric.controlHeight + Tokens.Space.x2 }

    override func layout() {
        super.layout()
        let fields = CGFloat(inputs.count) * (fieldHeight + Tokens.Space.x2)
        let inner = width - pad * 2
        let rest = pad - header.topSlack(for: inner) + header.height(for: inner) + Tokens.Space.x2 + Tokens.Dialog.gap + fields
            + choicesHeight + rememberHeight + (inputs.isEmpty ? 0 : Tokens.Space.x2) + buttons.height(for: inner) + pad
        let line = ceil(NSLayoutManager().defaultLineHeight(for: body.font ?? Tokens.Font.body()))
        let room = min(bounds.height - Tokens.Space.x2 * 2 - rest, bodyHeight(lines: 12))
        bodyHeight = bodyHeight(lines: 0)
        shownBodyHeight = bodyHeight <= room ? bodyHeight : max(line, (floor(room / line - 0.5) + 0.5) * line)
        let height = rest + shownBodyHeight
        panel.frame = NSRect(x: round((bounds.width - width) / 2), y: max(0, round((bounds.height - height) / 2.4)), width: width, height: height)
    }

    private func layoutPanel() {
        let inner = panel.bounds.width - pad * 2
        // The title's caps as far from the top as the buttons are from the foot.
        header.frame = NSRect(x: pad, y: pad - header.topSlack(for: inner), width: inner, height: header.height(for: inner))
        // Set out by the label inset, so its first letter lines up with the title's; the scroller is in the padding.
        bodyScroll.frame = NSRect(x: pad - Label.inset, y: header.frame.maxY + Tokens.Space.x2, width: inner + Label.inset + CardRow.inset, height: shownBodyHeight)
        bodyScroll.verticalScrollElasticity = bodyScrolls ? .allowed : .none
        body.frame = NSRect(x: 0, y: 0, width: inner + Label.inset * 2, height: bodyHeight)
        var y = bodyScroll.frame.maxY + Tokens.Dialog.gap
        for input in inputs {
            input.frame = NSRect(x: pad, y: y, width: inner, height: fieldHeight)
            y += fieldHeight + Tokens.Space.x2
        }
        y += inputs.isEmpty ? 0 : Tokens.Space.x2
        if !choiceRows.isEmpty {
            // Row icons align with the message's first letter; fills extend into the padding.
            let listHeight = choicesHeight - Tokens.Space.x2
            choiceScroll.frame = NSRect(x: pad - CardRow.inset, y: y, width: inner + CardRow.inset * 2, height: listHeight)
            choiceList.frame = NSRect(x: 0, y: 0, width: choiceScroll.frame.width, height: CGFloat(choiceRows.count) * ChoiceRow.height)
            for (index, row) in choiceRows.enumerated() {
                row.frame = NSRect(x: 0, y: CGFloat(index) * ChoiceRow.height, width: choiceList.frame.width, height: ChoiceRow.height)
            }
            y += choicesHeight
        }
        if let rememberPill {
            // Aligns the pill's checkmark, not its edge, with the text above.
            rememberPill.frame = NSRect(x: pad - Tokens.Space.x2, y: y, width: min(inner + Tokens.Space.x2 * 2, rememberPill.fittingWidth),
                                        height: Tokens.Metric.controlHeight)
            y += rememberHeight
        }
        buttons.frame = NSRect(x: pad, y: y, width: inner, height: buttons.height(for: inner))
    }
}

/// Symbol, name and subtitle; the selected one gets the soft card.
private final class ChoiceRow: InteractiveView {
    static let height: CGFloat = 48
    let choice: PageDialogSheet.Choice
    private let icon = NSImageView()
    private let title: Label
    private let detail: Label

    init(_ choice: PageDialogSheet.Choice) {
        self.choice = choice
        title = Label(choice.title, font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
        detail = Label(choice.detail, font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
        super.init(frame: .zero)
        layer?.cornerRadius = Tokens.Radius.row
        layer?.cornerCurve = .continuous
        icon.image = Tokens.Symbol.image("person.text.rectangle", size: Tokens.Symbol.row)
        icon.imageScaling = .scaleNone
        [icon, title, detail].forEach { addSubview($0) }
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(choice.detail.isEmpty ? choice.title : "\(choice.title), \(choice.detail)")
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }
    override func accessibilityValue() -> Any? { isSelected ? 1 : 0 }

    override func layout() {
        super.layout()
        let side = Tokens.Metric.favicon
        icon.frame = NSRect(x: CardRow.inset, y: (bounds.height - side) / 2, width: side, height: side)
        let x = icon.frame.maxX + CardRow.inset - Label.inset
        let width = max(0, bounds.width - x - CardRow.inset + Label.inset)
        let gap: CGFloat = 2
        let text = title.lineHeight + (detail.stringValue.isEmpty ? 0 : gap + detail.lineHeight)
        let top = round((bounds.height - text) / 2)
        title.frame = NSRect(x: x, y: top, width: width, height: title.lineHeight)
        detail.frame = NSRect(x: x, y: title.frame.maxY + gap, width: width, height: detail.lineHeight)
    }

    override func stateDidChange(animated: Bool) {
        applyRowStyle(animated: animated)
        icon.contentTintColor = isSelected ? Brand.Theme.for(self).accent : Tokens.Color.icon
    }
}
