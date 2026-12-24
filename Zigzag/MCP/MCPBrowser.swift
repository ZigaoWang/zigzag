import AppKit
import WebKit

/// The tools, run on your windows and tabs: the same windows and tab ids AppleScript sees (never a private window,
/// nor Zigzag Mini), and only websites in them. In the background (Headless), only AI apps' own window, never yours.
nonisolated struct MCPBrowserRunner: MCPToolRunner {
    var tools: [JSON] { MCPTools.definitions(for: .current) }

    func call(_ name: String, arguments: [String: JSON], client: MCPClient) async -> MCPToolResult {
        switch MCPCommand.parse(name, arguments) {
        case .failure(let error): return .error(error.message)
        // Tool results contain page-written content: titles, text, links, fields.
        case .success(let command): return await MCPBrowser.run(command, client: client).markedAsPageContent()
        }
    }
}

@MainActor
enum MCPBrowser {
    static let loadTimeout: TimeInterval = 20

    static func run(_ command: MCPCommand, client: MCPClient) async -> MCPToolResult {
        // Turned off while the request was on its way: nothing happens.
        guard MCPService.isOn else { return .error("Zigzag's MCP server was turned off in Settings.") }
        switch command {
        case .listTabs:
            // With only tabs you give them there's no tab in front to show the bar over.
            if !givenOnly, case .success(let front) = locate(nil) { noteListing(front.tab, by: client) }
            return .data(["tabs": .array(listTabs())])
        case .openTab(let url, let background): return await openTab(url, background: background, client: client)
        case .requestSignIn(let site, let reason):
            guard Headless.isActive else { return .error("request_sign_in is only there while AI apps work in the background, in a window of their own.") }
            return await SignInRequests.shared.ask(site: site, reason: reason, client: client)
        case .upload where Headless.isActive: return .error(MCPUploadText.ownWindow)
        default: break
        }
        let found: Found
        switch locate(command.tabID) {
        case .failure(let error): return .error(error.message)
        case .success(let value): found = value
        }
        let tab = found.tab
        // Never continue after Stop, an off/on toggle or Take Back on this tab while waiting.
        let generation = AgentControl.shared.generation(of: tab.id)
        // Only tabs you give them: your view and your tabs stay yours.
        if givenOnly {
            switch command {
            case .activate: return .error(MCPSafety.activateRefused)
            case .close where !AgentControl.shared.isOpenedByApps(tab.id): return .error(MCPSafety.closeRefused)
            case .releaseTab:
                let given = info(tab, in: found.controller)
                AgentControl.shared.released(tab.id)
                return .data(["released": given])
            default: break
            }
        } else if case .releaseTab = command {
            return .error(MCPSafety.releaseOnlyGiven)
        }
        let actsOnPage: Bool
        switch command {
        case .activate, .close, .navigate, .goBack, .goForward, .reload, .releaseTab: actsOnPage = false
        default: actsOnPage = true
        }
        if let refusal = MCPSafety.refusal(url: tab.url, isPrivate: tab.isPrivate, stopped: AgentControl.shared.isStopped(tab.id),
                                           errorPage: actsOnPage && tab.showsErrorPage, outsideHeadless: outsideHeadless(tab),
                                           notGiven: notGiven(tab), needsPage: actsOnPage) {
            return .error(MCPSafety.message(refusal))
        }
        // The strip on the tab says what the tool does while it runs.
        AgentControl.shared.began(AIUseDoing(command), on: tab, by: client)
        defer { AgentControl.shared.ended(on: tab.id) }
        let wasGivenOnly = givenOnly
        let result = await act(command, on: found, since: generation, client: client)
        // Taken back while it ran: nothing of where the tab is now.
        if wasGivenOnly, !tab.isClosed, !AgentControl.shared.isGiven(tab.id) { return .error(MCPSafety.message(.notGiven)) }
        return told(result, about: tab)
    }

    /// What the page asked with no one there, reported once with the next answer.
    private static func told(_ result: MCPToolResult, about tab: Tab) -> MCPToolResult {
        telling(result, of: tab.takeUnanswered().map { ($0.kind.rawValue, $0.message, $0.page) })
    }

    /// Does what the tool asks on a tab it may use.
    private static func act(_ command: MCPCommand, on found: Found, since generation: Int, client: MCPClient) async -> MCPToolResult {
        let tab = found.tab
        switch command {
        case .activate:
            found.controller.tabManager.select(tab)
            // In front of Zigzag's other windows, keyboard left alone; their unseen window stays parked.
            if found.controller !== Headless.window { found.controller.window?.orderFront(nil) }
            return .data(info(tab, in: found.controller))
        case .close:
            let closed = info(tab, in: found.controller)
            found.controller.tabManager.close(tab)
            return .data(["closed": closed])
        case .navigate(_, let url):
            let before = tab.webView?.backForwardList.currentItem
            let navigation = tab.load(url)
            await waitForLoad(tab, from: before, navigation: navigation)
            return .data(info(tab, in: found.controller))
        case .goBack: return await go(back: true, in: found, since: generation)
        case .goForward: return await go(back: false, in: found, since: generation)
        case .reload:
            tab.reload()
            // A document is read again with no page load to wait for.
            if tab.quickLookViewer == nil { await waitForLoad(tab, from: nil, expectStart: true) }
            return .data(info(tab, in: found.controller))
        case .read(_, let maxChars):
            return await page(tab, since: generation) { webView in
                switch await MCPPageScript.run("read", ["maxChars": maxChars], in: webView) {
                case .failure(let error): return .pageError(error.message)
                case .success(let object): return .data(json(object))
                }
            }
        case .links(_, let max):
            return await page(tab, since: generation) { webView in
                switch await MCPPageScript.run("links", ["max": max], in: webView) {
                case .failure(let error): return .pageError(error.message)
                case .success(let object): return .data(json(object))
                }
            }
        case .snapshot(_, let filter, let depth, let ref, let maxChars):
            return await page(tab, since: generation) { webView in
                var args: [String: Any] = [:]
                if let ref { args["ref"] = ref }
                switch await MCPPageScript.run("snapshot", args, in: webView) {
                case .failure(let error): return .pageError(error.message)
                case .success(let object):
                    guard let answer = JSON(foundation: object), let snapshot = MCPSnapshot(answer) else { return .error("The page gave no snapshot.") }
                    let written = snapshot.text(filter: filter, depth: depth, maxChars: maxChars)
                    // The page's own text goes once, as text; the structured part only says what it is.
                    let about: JSON = ["title": .string(snapshot.title), "url": .string(MCPSnapshot.withoutFragment(snapshot.url)),
                                       "refs": .int(snapshot.refs), "truncated": .bool(written.truncated || snapshot.cut)]
                    return MCPToolResult(content: [["type": "text", "text": .string(written.text)]], structured: about)
                }
            }
        case .screenshot:
            return await page(tab, since: generation) { webView in
                // A background tab of their window, or a tab you gave them, is held out of sight for the picture.
                guard webView.window == nil, found.controller === Headless.window || givenOnly else {
                    return await screenshot(webView, tab: tab, in: found.controller)
                }
                return await screenshotOutOfSight(webView, tab: tab, in: found.controller)
            }
        case .click(_, let target):
            return await page(tab, since: generation) { webView in
                await name(target, in: webView, for: tab) { .clicking($0) }
                if let refusal = refusal(for: tab, webView: webView, since: generation) { return .error(MCPSafety.message(refusal)) }
                let before = webView.backForwardList.currentItem
                switch await MCPPageScript.run("click", target.args, in: webView) {
                case .failure(let error): return .pageError(error.message)
                case .success(let object):
                    if let input = object["fileInput"] as? [String: Any] { return .error(MCPUploadText.fileInput(input["ref"] as? String)) }
                    // A click often starts a page load: given a moment to begin, then waited for.
                    await waitForLoad(tab, from: before, grace: 0.6)
                    var result = json(object).object ?? [:]
                    noteRefused(in: tab, on: &result)
                    result["tab"] = info(tab, in: found.controller)
                    return .data(.object(result))
                }
            }
        case .type(_, let target, let text, let clear, let submit):
            return await page(tab, since: generation) { webView in
                await name(target, in: webView, for: tab) { .typing($0) }
                if let refusal = refusal(for: tab, webView: webView, since: generation) { return .error(MCPSafety.message(refusal)) }
                let before = webView.backForwardList.currentItem
                let args = target.args.merging(["text": text, "clear": clear, "submit": submit]) { $1 }
                switch await MCPPageScript.run("type", args, in: webView) {
                case .failure(let error):
                    if error.message == "password" { return .error("That's a password field. Zigzag never lets AI apps type passwords; ask the person to type it.") }
                    return .pageError(error.message)
                case .success(let object):
                    if let input = object["fileInput"] as? [String: Any] { return .error(MCPUploadText.fileInput(input["ref"] as? String)) }
                    if submit { await waitForLoad(tab, from: before, grace: 0.6) }
                    var result = json(object).object ?? [:]
                    noteRefused(in: tab, on: &result)
                    return .data(.object(result))
                }
            }
        case .scroll(_, let dy, let target):
            return await page(tab, since: generation) { webView in
                await waitForAnswer(from: webView)
                if let refusal = refusal(for: tab, webView: webView, since: generation) { return .error(MCPSafety.message(refusal)) }
                let args = (target?.args ?? [:]).merging(["dy": dy]) { $1 }
                switch await MCPPageScript.run("scroll", args, in: webView) {
                case .failure(let error): return .pageError(error.message)
                case .success(let object): return .data(json(object))
                }
            }
        case .waitFor(_, let condition, let timeoutMs):
            return await waitFor(condition, timeout: TimeInterval(timeoutMs) / 1000, in: tab, controller: found.controller, since: generation)
        case .pressKey(_, let press, let element):
            return await page(tab, since: generation) { webView in
                // Finding the element focuses it too.
                await waitForAnswer(from: webView)
                if let refusal = refusal(for: tab, webView: webView, since: generation) { return .error(MCPSafety.message(refusal)) }
                let before = webView.backForwardList.currentItem
                let target: [String: Any]
                switch await MCPPageScript.run("keyTarget", element?.args ?? [:], in: webView) {
                case .failure(let error): return .pageError(error.message)
                case .success(let object): target = object
                }
                if press.editsText, target["secret"] as? Bool == true {
                    return .error("The focus is in a password field. Zigzag never lets AI apps type passwords; ask the person to type it.")
                }
                if press.editsText || press.reachesFrame, target["inFrame"] as? Bool == true {
                    return .error("The focus is in a frame from another site inside the page, where Zigzag can't tell what the key would do. Click or focus something in the page itself first.")
                }
                // The page answered after a wait: still allowed, on the same kind of page?
                if let refusal = refusal(for: tab, webView: webView, since: generation) { return .error(MCPSafety.message(refusal)) }
                let after = await MCPKeyDelivery.press(press, in: webView)
                if press.mayNavigate { await waitForLoad(tab, from: before, grace: 0.6) }
                var result: [String: JSON] = ["pressed": .string(press.name)]
                result["target"] = target["focused"].flatMap { json($0) } ?? .null
                result["focused"] = after
                noteRefused(in: tab, on: &result)
                result["tab"] = info(tab, in: found.controller)
                return .data(.object(result))
            }
        case .upload(_, let target, let paths):
            return await upload(paths, to: target, in: found, client: client, since: generation)
        case .listTabs, .openTab, .requestSignIn, .releaseTab: return .error("Unexpected.")
        }
    }

    /// go_back and go_forward. A sleeping tab is woken first: its history comes with its page.
    private static func go(back: Bool, in found: Found, since generation: Int) async -> MCPToolResult {
        let tab = found.tab
        if tab.webView == nil, tab.interactionStateForSaving != nil {
            let webView = await awake(tab)
            if let refusal = refusal(for: tab, webView: webView, since: generation, actsOnPage: false) { return .error(MCPSafety.message(refusal)) }
        }
        guard let webView = tab.webView, back ? webView.canGoBack : webView.canGoForward else {
            return .error("There's no page to go \(back ? "back" : "forward") to.")
        }
        let before = webView.backForwardList.currentItem
        if back { tab.goBack() } else { tab.goForward() }
        await waitForLoad(tab, from: before)
        return .data(info(tab, in: found.controller))
    }

    /// What the page asked for while the tool acted and Zigzag refused: a file panel, a tab past the app's limits.
    private static func noteRefused(in tab: Tab, on result: inout [String: JSON]) {
        if AgentControl.shared.takeRefusedChooser(tab.id) { result["file_chooser"] = .string(MCPUploadText.chooserRefused) }
        if let reason = AgentControl.shared.takeRefusedTab(tab.id) { result["new_tab"] = .string(reason) }
    }

    /// upload_file: the files checked, the page's file input or drop zone found, the person asked (once per site
    /// if they say so), and only then the files read and handed to the page.
    private static func upload(_ paths: [String], to target: MCPTarget?, in found: Found, client: MCPClient, since generation: Int) async -> MCPToolResult {
        let tab = found.tab, start = Date()
        let files: [MCPUploadFiles.File]
        switch await Task.detached(priority: .userInitiated, operation: { MCPUploadFiles.check(paths) }).value {
        case .failure(let error): return .error(error.message)
        case .success(let checked): files = checked
        }
        return await page(tab, since: generation) { webView in
            var args = target?.args ?? [:]
            args["count"] = files.count
            args["check"] = true
            let place: [String: Any]
            switch await MCPPageScript.run("upload", args, in: webView) {
            case .failure(let error): return .pageError(error.message)
            case .success(let object): place = object
            }
            guard let origin = place["origin"] as? String, let host = webView.url?.host(), !host.isEmpty else {
                return .error("That page has no site to upload to.")
            }
            let site = host.withoutWWW
            let wait = MCPUploadFiles.answerTime(since: start)
            let answer = await MCPUpload.ask(client: client, origin: origin, site: site, files: files, tab: tab, in: found.controller, wait: wait) {
                refusal(for: tab, webView: webView, since: generation, givenUp: false) == nil
            }
            // Answered after a wait: still allowed, on a page a tool may use?
            if let refusal = refusal(for: tab, webView: webView, since: generation) { return .error(MCPSafety.message(refusal)) }
            switch answer {
            case .declined: return .error(MCPUploadText.declined(site: site))
            case .unanswered: return .error(MCPUploadText.unanswered(site: site, after: wait))
            case .allowed: break
            }
            switch await MCPUploadFiles.read(files) {
            case .failure(let error): return .error(error.message)
            case .success(let data):
                args["check"] = nil
                args["origin"] = origin
                args["files"] = data.map(\.args)
            }
            // Stopped or taken back while the files were read, or while the page was blocked.
            await waitForAnswer(from: webView)
            if let refusal = refusal(for: tab, webView: webView, since: generation) { return .error(MCPSafety.message(refusal)) }
            switch await MCPPageScript.run("upload", args, in: webView) {
            case .failure(let error): return error.message == "moved" ? .error(MCPUploadText.siteChanged) : .pageError(error.message)
            case .success(let object):
                Diagnostics.note("AI app uploaded files", site: host, "\(files.count) to \(object["via"] as? String ?? "")")
                var result = json(object).object ?? [:]
                result["names"] = .array(files.map { .string($0.name) })
                result["tab"] = info(tab, in: found.controller)
                return .data(.object(result))
            }
        }
    }

    /// wait_for: the tab woken if it slept, then the page watches for the condition, for `timeout` at most.
    private static func waitFor(_ condition: MCPWaitCondition, timeout: TimeInterval, in tab: Tab, controller: BrowserWindowController, since generation: Int) async -> MCPToolResult {
        let webView: WKWebView
        if let awakeView = tab.webView { webView = awakeView } else { webView = await awake(tab) }
        if let refusal = refusal(for: tab, webView: webView, since: generation) {
            return .error(MCPSafety.message(refusal))
        }
        let wait = MCPWait(condition, in: webView, timeout: timeout) { [weak tab, weak webView] in
            guard let tab, !tab.isClosed else { return "The tab was closed while waiting, so the wait ended." }
            guard let webView, tab.webView === webView else { return "The tab went to sleep while waiting, so the wait ended." }
            if !MCPService.isOn { return MCPWait.stoppedMessage }
            // Stopped, or now on a page no tool may use (the load it waited for went to one).
            if let refusal = refusal(for: tab, webView: webView, since: generation, givenUp: false) {
                return MCPSafety.message(refusal)
            }
            return nil
        }
        switch await wait.run() {
        case .failed(let message): return .error(message)
        case .matched(let object, let elapsedMs):
            var result: [String: JSON] = ["matched": .string(condition.name), "elapsed_ms": .int(elapsedMs)]
            if let value = condition.value { result["value"] = .string(value) }
            if let element = object["element"] { result["element"] = json(element) }
            result["tab"] = info(tab, in: controller)
            return .data(.object(result))
        }
    }

    // MARK: Tabs

    struct Found {
        let tab: Tab
        let controller: BrowserWindowController
    }

    /// The windows apps may use, front first, never private; in the background only theirs.
    private static var windows: [BrowserWindowController] {
        #if DEBUG
        if let testWindows { return testWindows }
        #endif
        guard Headless.isActive else { return Scripting.windows }
        return Headless.window.map { [$0] } ?? []
    }

    #if DEBUG
    /// Tests: the windows tools see, in place of the real ones.
    static var testWindows: [BrowserWindowController]?
    #endif

    /// AI apps work in the background, and the tab isn't one of theirs.
    private static func outsideHeadless(_ tab: Tab) -> Bool { Headless.isActive && !Headless.owns(tab) }

    /// Only tabs you give them (#607): apps reach the tabs you gave and the ones they opened, nothing else.
    static var givenOnly: Bool { AIAppsSetting.isGivenOnly }

    /// With only tabs you give them, a tab that isn't one of those.
    private static func notGiven(_ tab: Tab) -> Bool { givenOnly && !AgentControl.shared.isGiven(tab.id) }

    /// A window's tabs as apps list them; in the background only their profile's; with only tabs you give them,
    /// only those. The one gate every tool goes through.
    private static func tabs(of controller: BrowserWindowController) -> [Tab] {
        let all = Scripting.tabs(of: controller.tabManager)
        if Headless.isActive { return all.filter(\.profile.isHeadless) }
        if givenOnly { return all.filter { AgentControl.shared.isGiven($0.id) && !$0.isPrivate } }
        return all
    }

    /// A tab by its id, or with none, the one in front (with only tabs you give them, the only one list_tabs shows).
    static func locate(_ id: Int?) -> Result<Found, MCPArgumentError> {
        if id == nil, givenOnly {
            let reachable = windows.flatMap { controller in
                tabs(of: controller).filter { MCPSafety.isShown(url: $0.url, isPrivate: $0.isPrivate) }.map { Found(tab: $0, controller: controller) }
            }
            if reachable.count == 1, let only = reachable.first { return .success(only) }
            return .failure(.init(reachable.isEmpty ? MCPSafety.noGivenTab : MCPSafety.sayWhichTab))
        }
        guard let id else {
            guard let controller = windows.first, let tab = controller.tabManager.selectedTab else { return .failure(.init("No window is open. Use open_tab.")) }
            return .success(Found(tab: tab, controller: controller))
        }
        for controller in windows {
            if let tab = Scripting.tab(withID: id, in: tabs(of: controller), uuid: \.id) { return .success(Found(tab: tab, controller: controller)) }
        }
        // One of your tabs, while AI apps work in the background: said as such, not as gone.
        if Headless.isActive, (Scripting.windows + [Headless.window].compactMap { $0 }).contains(where: { Scripting.tab(withID: id, in: Scripting.tabs(of: $0.tabManager), uuid: \.id) != nil }) {
            return .failure(.init(MCPSafety.message(.notHeadless)))
        }
        return .failure(.init(MCPSafety.noTab(id)))
    }

    /// list_tabs shows on the bar like other tools, over the front tab unless tools can't use it.
    static func noteListing(_ front: Tab, by client: MCPClient, control: AgentControl = .shared) {
        guard MCPSafety.refusal(url: front.url, isPrivate: front.isPrivate, stopped: control.isStopped(front.id), outsideHeadless: outsideHeadless(front),
                                needsPage: false) == nil else { return }
        control.touch(front, by: client)
    }

    static func listTabs() -> [JSON] {
        var rows: [JSON] = []
        for (index, controller) in windows.enumerated() {
            for tab in tabs(of: controller) where MCPSafety.isShown(url: tab.url, isPrivate: tab.isPrivate) {
                rows.append(info(tab, in: controller, window: index + 1))
            }
        }
        return rows
    }

    static func info(_ tab: Tab, in controller: BrowserWindowController, window: Int? = nil) -> JSON {
        let manager = controller.tabManager
        let number = window ?? ((windows.firstIndex { $0 === controller } ?? 0) + 1)
        // A file or one of Zigzag's own pages: its title and address are never given.
        let shown = MCPSafety.isShown(url: tab.url, isPrivate: tab.isPrivate)
        var row: [String: JSON] = [
            "id": .int(Scripting.id(for: tab.id)),
            "title": .string(shown ? plain(tab.displayTitle, to: 500) : ""),
            "url": .string(shown ? tab.url?.absoluteString ?? "" : ""),
            "active": .bool(manager.selectedTab === tab),
            "window": .int(number),
            "space": .string(Library.shared.space(tab.spaceID)?.name ?? ""),
            "loading": .bool(tab.isLoading),
        ]
        if tab.isFavorite { row["favorite"] = true } else if tab.bookmarkID != nil { row["pinned"] = true }
        // Not to be used: a stopped tab, or (never listed) Settings, History, an extension's page, a file.
        if let refusal = MCPSafety.refusal(url: tab.url, isPrivate: tab.isPrivate, stopped: AgentControl.shared.isStopped(tab.id),
                                           outsideHeadless: outsideHeadless(tab), needsPage: false) {
            row["usable"] = false
            row["note"] = .string(MCPSafety.message(refusal))
        }
        return .object(row)
    }

    private static func openTab(_ url: URL, background: Bool, client: MCPClient) async -> MCPToolResult {
        // Only tabs you give them: a few of their own at most, never in front of you.
        let wasGivenOnly = givenOnly
        if wasGivenOnly, let refusal = AgentControl.shared.countNewTab() { return .error(refusal) }
        // While AI apps work in the background, in their own window, never one of yours.
        let controller: BrowserWindowController
        if Headless.isActive {
            controller = Headless.openWindow()
        } else if let front = windows.first {
            controller = front
        } else {
            // A new window would come in front of you.
            if wasGivenOnly { return .error(MCPSafety.noWindowForTab) }
            controller = WindowManager.shared.newWindowKeepingSession()
        }
        let tab = controller.tabManager.newTab(url: nil, select: !background && !wasGivenOnly)
        if wasGivenOnly {
            // In your window, but on the AI Apps profile: signed in only where you allowed it, never as you.
            tab.keepsToAIApps = true
            AgentControl.shared.noteOpened(tab)
        }
        AgentControl.shared.began(.opening, on: tab, by: client)
        defer { AgentControl.shared.ended(on: tab.id) }
        tab.load(url)
        await waitForLoad(tab, from: nil, expectStart: true)
        if wasGivenOnly, !AgentControl.shared.isGiven(tab.id) { return .error(MCPSafety.message(.notGiven)) }
        return told(.data(info(tab, in: controller)), about: tab)
    }

    /// Holds pages pictured out of sight, one per window, under everything where the page is.
    private static let pictureHostID = NSUserInterfaceItemIdentifier("zigzag.mcp.picture-host")

    private static func pictureHost(in controller: BrowserWindowController) -> NSView {
        let root = controller.root
        if let host = root.subviews.first(where: { $0.identifier == pictureHostID }) {
            host.frame = root.cardFrame
            return host
        }
        let host = NSView(frame: root.cardFrame)
        host.identifier = pictureHostID
        root.addSubview(host, positioned: .below, relativeTo: nil)
        return host
    }

    /// Pictures a tab that isn't in front by holding its page out of sight.
    private static func screenshotOutOfSight(_ webView: WKWebView, tab: Tab, in controller: BrowserWindowController) async -> MCPToolResult {
        let host = pictureHost(in: controller)
        guard let letGo = tab.holdOutOfSight(in: host, size: host.bounds.size) else {
            // Now in the window, or with no page yet: pictured as any tab.
            guard webView.window != nil else { return .error("That tab's page hasn't loaded enough to take a picture of yet. Wait for it (wait_for), then try again.") }
            return await screenshot(webView, tab: tab, in: controller)
        }
        defer { letGo() }
        // A moment in the window first, for it to draw.
        try? await Task.sleep(for: .milliseconds(250))
        return await screenshot(webView, tab: tab, in: controller)
    }

    // MARK: Pages

    /// Waits until the page answers, so a tool checks it may still act right before it does: a page that's blocked (a
    /// dialog up, a long script) does what it's sent only once it's free.
    private static func waitForAnswer(from webView: WKWebView) async { _ = await MCPPageScript.run("state", in: webView) }

    /// The element a click or typing is for, named on the tab's strip as the page names it, once the page has answered.
    private static func name(_ target: MCPTarget, in webView: WKWebView, for tab: Tab, _ doing: (String?) -> AIUseDoing) async {
        if let name = AIUseDoing.named(target) {
            AgentControl.shared.describe(doing(name), on: tab.id)
            await waitForAnswer(from: webView)
        } else if case .success(let found) = await MCPPageScript.run("targetName", target.args, in: webView),
                  let name = AIUseDoing.name(found["name"] as? String) {
            AgentControl.shared.describe(doing(name), on: tab.id)
        }
    }

    /// Runs `body` on the tab's page once it's awake and loaded, if it's still a page a tool may use by then.
    private static func page(_ tab: Tab, since generation: Int, _ body: @MainActor (WKWebView) async -> MCPToolResult) async -> MCPToolResult {
        // A page whose process ended while out of sight reloads now, not when someone looks.
        tab.reloadIfItStopped()
        let webView = await awake(tab)
        // Woken or done loading, it may be on another page now, or AI apps turned off meanwhile: checked again.
        if let refusal = refusal(for: tab, webView: webView, since: generation) {
            return .error(MCPSafety.message(refusal))
        }
        return await body(webView)
    }

    /// `result` with what was dismissed on which page, fenced as the page's own words.
    nonisolated static func telling(_ result: MCPToolResult, of asked: [(kind: String, message: String, page: String)]) -> MCPToolResult {
        guard !asked.isEmpty else { return result }
        var told = result
        told.fromPages = true
        let page = { (address: String) in MCPSnapshot.clipped(MCPSnapshot.withoutFragment(plain(address))) }
        let rows: [JSON] = asked.map { ["type": .string($0.kind), "message": .string(plain($0.message)), "page": .string(page($0.page)), "answer": "dismissed"] }
        if var object = result.structured?.object {
            object["dialogs"] = .array(rows)
            told.structured = .object(object)
        }
        let lines = asked.map {
            "- \($0.kind)" + ($0.message.isEmpty ? "" : " " + MCPSnapshot.quote(plain($0.message)))
                + ($0.page.isEmpty ? "" : " on " + MCPSnapshot.quote(page($0.page))) + ": dismissed"
        }
        told.content.append(["type": "text", "text": .string("No one was there to answer, so what the page asked was dismissed:\n" + lines.joined(separator: "\n"))])
        return told
    }

    /// A page's words for one line: no control characters, at most `limit`.
    nonisolated static func plain(_ text: String, to limit: Int = 200) -> String {
        let seen = String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            scalar.properties.generalCategory == .control || scalar.properties.generalCategory == .lineSeparator
                || scalar.properties.generalCategory == .paragraphSeparator ? " " : scalar
        }.filter { $0.properties.generalCategory != .format && !$0.properties.isDefaultIgnorableCodePoint }))
        return MCPSnapshot.clipped(seen.split(whereSeparator: \.isWhitespace).joined(separator: " "), to: limit)
    }

    /// Why a tool can't go on with the tab's page now, after a wait: checked again each time one ends.
    /// `actsOnPage`: false for one that only takes the tab elsewhere, as from an error page. `givenUp`: its call ran out
    /// of time (`MCPEndpoint.withTimeout`), which only the call's own task can say.
    private static func refusal(for tab: Tab, webView: WKWebView, since generation: Int, actsOnPage: Bool = true,
                                givenUp: Bool = Task.isCancelled) -> MCPSafety.Refusal? {
        MCPSafety.refusal(url: webView.url ?? tab.url, isPrivate: tab.isPrivate,
                          stopped: givenUp || AgentControl.shared.isStopped(tab.id) || AgentControl.shared.stopped(since: generation, on: tab.id),
                          errorPage: actsOnPage && tab.showsErrorPage, on: MCPService.isOn, outsideHeadless: outsideHeadless(tab),
                          notGiven: notGiven(tab), needsPage: actsOnPage)
    }

    /// The tab's web view, woken if it slept, once its page is done loading (or after a while if it never is).
    private static func awake(_ tab: Tab) async -> WKWebView {
        await withCheckedContinuation { continuation in
            Scripting.whenAwake(tab) { webView in continuation.resume(returning: webView) }
        }
    }

    /// Waits for a navigation to start (it may not: a click that only opens a menu) and then to finish, for a while at most.
    /// `navigation`: the load to wait for. A load still in flight before it keeps `isLoading` on, and WebKit can turn it off
    /// for a moment between that one ending and this one starting, so only this one starting counts.
    private static func waitForLoad(_ tab: Tab, from before: WKBackForwardListItem?, navigation: WKNavigation? = nil,
                                    grace: TimeInterval = 1.5, expectStart: Bool = false) async {
        let start = Date()
        var started = false
        while !Task.isCancelled, Date().timeIntervalSince(start) < loadTimeout {
            let item = tab.webView?.backForwardList.currentItem
            let begun = navigation.map(tab.hasStarted) ?? tab.isLoading
            if begun || (before != nil && item !== before) { started = true }
            if started, !tab.isLoading { break }
            if !started, Date().timeIntervalSince(start) > (expectStart ? 5 : grace) { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private static func screenshot(_ webView: WKWebView, tab: Tab, in controller: BrowserWindowController) async -> MCPToolResult {
        guard webView.window != nil, controller.window?.isVisible == true, webView.bounds.width > 0, webView.bounds.height > 0 else {
            // With tabs you give them, no app can bring a tab to the front.
            return .error(givenOnly ? MCPSafety.windowHidden : "That tab isn't on screen. Use activate_tab first, then take the screenshot.")
        }
        let configuration = WKSnapshotConfiguration()
        // At most 1600 pixels wide: plenty to read, small enough to send.
        let scale = controller.window?.backingScaleFactor ?? 2
        configuration.snapshotWidth = NSNumber(value: Double(min(webView.bounds.width, 1600 / scale)))
        guard let image = try? await webView.takeSnapshot(configuration: configuration),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .error("Zigzag couldn't take a picture of the page.")
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let png = rep.representation(using: .png, properties: [:]) else { return .error("Zigzag couldn't take a picture of the page.") }
        let note: JSON = ["type": "text", "text": .string("\(plain(tab.displayTitle, to: 500)) — \(webView.url?.absoluteString ?? "") (\(cgImage.width)×\(cgImage.height))")]
        return MCPToolResult(content: [["type": "image", "data": .string(png.base64EncodedString()), "mimeType": "image/png"], note])
    }

    private static func json(_ object: Any) -> JSON { JSON(foundation: object) ?? .null }
}
