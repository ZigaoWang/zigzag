import AppKit
import WebKit

/// zigzag://bookmarks (#630): every bookmark of the window's profile, folders in a column on the left and the chosen
/// folder's bookmarks on the right, as Chrome's and Safari's managers keep them. Served and styled as History is.
@MainActor
enum BookmarksPage {
    static let host = "bookmarks"
    static let url = URL(string: "\(HistoryPage.scheme)://\(host)")!

    static func isBookmarks(_ url: URL?) -> Bool { HistoryPage.isInternal(url) && url?.host() == host }

    /// Used for the page, its tab and the address.
    static var title: String { String(localized: "Bookmarks", comment: "Title of the Bookmarks page; also its tab's name and a menu in the menu bar.") }
    static var showTitle: String { String(localized: "Show Bookmarks", comment: "Bookmarks menu item, with ⌥⌘B, and a command in the command bar: opens the Bookmarks page.") }

    /// The Bookmarks tab this space has, or a new one. Private windows keep
    /// nothing, so it opens in a normal window.
    static func open(in controller: BrowserWindowController) {
        _ = InternalPage.bookmarks.open(in: controller)
    }

    /// Every open Bookmarks page shows the bookmarks as they are now, where it was.
    static func refreshOpenPages() {
        for tab in WindowManager.shared.everyOpenTab where isBookmarks(tab.url) {
            tab.webView?.evaluateJavaScript("window.zigzagRefresh && window.zigzagRefresh()")
        }
    }

    private static var token: SignalToken?
    /// Open pages follow every change, made here or anywhere.
    static func watch() {
        guard token == nil else { return }
        token = BookmarkStore.shared.changed.observe { _ in refreshOpenPages() }
    }

    static func focusSearch(in webView: WKWebView) {
        webView.window?.makeFirstResponder(webView)
        webView.evaluateJavaScript("window.zigzagFocusSearch && window.zigzagFocusSearch()")
    }

    // MARK: The page's questions

    final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
        static let shared = Bridge()
        nonisolated static let messageName = PageBridgeName.random()

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            // Only the Bookmarks page itself, never a website or frame.
            guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.protocol == HistoryPage.scheme,
                  message.frameInfo.securityOrigin.host == BookmarksPage.host,
                  let body = message.body as? [String: Any], let action = body["action"] as? String else {
                replyHandler(nil, "Not allowed")
                return
            }
            let webView = message.webView
            let profile = HistoryPage.profile(of: webView).id
            let window = HistoryPage.controller(for: webView)
            func ids(_ key: String = "ids") -> [UUID] { ((body[key] as? [String]) ?? []).compactMap(UUID.init(uuidString:)) }
            func id(_ key: String) -> UUID? { (body[key] as? String).flatMap(UUID.init(uuidString:)) }
            /// A point in the page's own pixels, in the window's points at any page zoom.
            func point(in webView: WKWebView) -> NSPoint {
                let zoom = Double(webView.pageZoom * webView.magnification)
                return webView.convert(NSPoint(x: (body["x"] as? Double ?? 0) * zoom, y: (body["y"] as? Double ?? 0) * zoom), to: nil)
            }
            switch action {
            case "list":
                BookmarkStore.shared.whenLoaded {
                    replyHandler(BookmarksPage.list(profile: profile, folder: id("folder"), query: body["query"] as? String ?? ""), nil)
                }
                return
            case "open":
                let how = body["how"] as? String
                let urls = ids().compactMap { BookmarkStore.shared.tree(profile)[$0]?.url }
                for url in urls { window?.openBookmark(url, how == "front" ? .foregroundTab : how == "behind" ? .backgroundTab : .currentTab) }
            case "menu":
                if let window, let webView {
                    MenuPanel.show(menu: window.bookmarkMenu(for: ids(), profile: profile), from: webView, placement: .at(point(in: webView)))
                }
            case "folders":
                guard let webView else { break }
                let menu = BookmarksPage.folderMenu(profile: profile, shown: id("folder")) { [weak webView] folder in
                    webView?.evaluateJavaScript("window.zigzagShowFolder && window.zigzagShowFolder('\(folder.uuidString)')")
                }
                var corner = point(in: webView)
                corner.y -= Tokens.Space.x1
                // Answered once the menu is gone: the button looks open until then.
                MenuPanel.show(menu, from: webView, placement: .at(corner)) { replyHandler(true, nil) }
                return
            case "delete": window?.deleteBookmarks(ids())
            case "move":
                if let folder = id("folder") { window?.moveBookmarks(ids(), to: folder, at: body["index"] as? Int ?? .max) }
            case "newFolder":
                if let window, let folder = id("folder"), let made = window.newBookmarkFolder(in: folder) {
                    replyHandler(made.uuidString, nil)
                    window.renameBookmarkFolder(made)
                    return
                }
            case "import": if let window { BookmarkExchange.askToImport(in: window) }
            case "export": if let window { BookmarkExchange.export(from: window) }
            default:
                replyHandler(nil, "Unknown")
                return
            }
            replyHandler(true, nil)
        }
    }

    /// What the page draws: the column's folders, and the chosen folder's items, or what a search found.
    static func list(profile: UUID, folder asked: UUID?, query: String) -> [String: Any] {
        let store = BookmarkStore.shared
        let tree = store.tree(profile)
        let folder = asked.flatMap { tree[$0]?.isFolder == true ? $0 : nil } ?? tree.bar
        let paths = BookmarkPanel.folderChoices(in: tree)
        let path = Dictionary(paths.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        func row(_ item: BookmarkItem, showingWhere: Bool) -> [String: Any] {
            var row: [String: Any] = ["id": item.id.uuidString, "title": item.title]
            if let url = item.url {
                row["url"] = url.absoluteString
                // Without a name, its host in the secondary color, the address beside it as on every row.
                if item.title.isEmpty {
                    row["title"] = url.host().map { $0.withoutWWW } ?? CommandRanker.displayURL(url)
                    row["nameless"] = true
                }
            } else {
                row["folder"] = true
                row["count"] = tree.pages(in: item.id).count
            }
            if showingWhere, let parent = tree.parent(of: item.id) { row["where"] = path[parent] ?? "" }
            return row
        }
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let items = searching ? store.search(query, in: profile).map { row($0, showingWhere: true) }
            : tree.children(of: folder).map { row($0, showingWhere: false) }
        return [
            "bar": tree.bar.uuidString,
            "other": tree.other.uuidString,
            "folder": folder.uuidString,
            "name": BookmarkStore.name(of: folder, in: tree),
            "path": ([folder] + tree.ancestors(of: folder)).reversed().map(\.uuidString),
            "folders": tree.folders.map { entry -> [String: Any] in
                ["id": entry.item.id.uuidString, "name": BookmarkStore.name(of: entry.item.id, in: tree), "depth": entry.depth,
                 "parent": tree.parent(of: entry.item.id)?.uuidString ?? "", "inner": entry.item.children?.contains { tree[$0]?.isFolder == true } ?? false]
            },
            "items": items,
            "any": tree.count > 0,
        ]
    }

    /// The menu under the list's heading where the page has no room for the column: every folder, named with the
    /// folders it's in as in the panel's menu, the one shown checked.
    static func folderMenu(profile: UUID, shown: UUID?, choose: @escaping (UUID) -> Void) -> [MenuPanel.Entry] {
        BookmarkPanel.folderChoices(in: BookmarkStore.shared.tree(profile)).map { folder in
            .item(MenuPanel.Item(title: folder.title, image: Tokens.Symbol.image("folder", size: Tokens.Symbol.compactGlyph), isChecked: folder.id == shown) { choose(folder.id) })
        }
    }

    // MARK: The page

    /// The page, its one script allowed by `nonce` and nothing else loaded. `nonce` is fixed here only by tests.
    static func html(for webView: WKWebView, nonce: String = UUID().uuidString) -> String {
        let info = Library.shared.hasManyProfiles ? Library.shared.directory.profile(HistoryPage.profile(of: webView).id) : nil
        let heading = info.map { String(localized: "Bookmarks in \($0.displayName)", comment: "Title of the Bookmarks page when there's more than one profile. The placeholder is the profile's name.") } ?? title
        // Between tags in the title, and inside the column's aria-label: escaped for the attribute.
        let pageTitle = HTMLEscape.attribute(heading)
        return PageTemplate.fill(template, with: [
            "LANG": HTMLEscape.attribute(Bundle.main.preferredLocalizations.first ?? "en"),
            "CSP": HistoryPage.policy(nonce: nonce),
            "NONCE": HTMLEscape.attribute(nonce),
            "PAGETITLE": pageTitle,
            "NEWFOLDER": HTMLEscape.text(String(localized: "New Folder", comment: "Button on the Bookmarks page: makes a folder in the folder shown.")),
            "MORE": HTMLEscape.attribute(String(localized: "More", comment: "VoiceOver name of the ⋯ button on the Bookmarks page, whose menu imports and exports bookmarks.")),
            "IMPORT": HTMLEscape.text(BookmarkExchange.importTitle),
            "EXPORT": HTMLEscape.text(BookmarkExchange.exportTitle),
            "WORDS": words,
            "STYLE": PageStyle.css(theme: HistoryPage.theme(for: webView)),
            "TITLE": PageStyle.title(pageTitle),
            "SEARCH": PageStyle.search(id: "query", placeholder: HTMLEscape.attribute(String(localized: "Search bookmarks", comment: "Placeholder of the search field on the Bookmarks page."))),
            "MARK": WordmarkView.svg(class: "mark", label: nil),
            "GLOBE": HistoryPage.globe?.base64EncodedString() ?? "",
            "FOLDER": folderIcon?.base64EncodedString() ?? "",
            "HANDLER": Bridge.messageName,
        ])
    }

    /// The bookmarks bar's folder symbol, drawn at 2x in a favicon's slot and set in the page as a mask, as the globe is.
    private static let folderIcon: Data? = {
        let symbol = Tokens.Symbol.image("folder", size: Tokens.Sidebar.glyph), side = Tokens.Metric.favicon, scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side * scale), pixelsHigh: Int(side * scale), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        // At its size in points, so the symbol meets the pixels as it does on a 2x screen.
        rep.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let size = symbol.size
        symbol.draw(in: NSRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }()

    /// What the page's script says, in Zigzag's language; {n} and {query} stand for what it fills in.
    private static var words: String {
        let many = 1_000_000_007
        func counted(_ text: (Int) -> String) -> String {
            text(many).replacingOccurrences(of: String.localizedStringWithFormat("%lld", many), with: "{n}")
                .replacingOccurrences(of: String(many), with: "{n}")
        }
        func bookmarks(_ n: Int) -> String { String(localized: "\(n) bookmarks", comment: "Item in a list of what a browser holds or what came over, in the Import window.") }
        let words: [String: String] = [
            "one": bookmarks(1).replacingOccurrences(of: "1", with: "{n}"),
            "many": counted(bookmarks),
            "noMatch": String(localized: "No bookmarks match “\("{query}")”.", comment: "On the Bookmarks page when a search finds nothing. The placeholder is what was typed."),
            "empty": String(localized: "Pages you bookmark show up here.", comment: "On the Bookmarks page while there are no bookmarks at all, above a button that imports them."),
            "emptyFolder": String(localized: "Nothing in this folder yet.", comment: "On the Bookmarks page in a folder with nothing in it."),
            "importButton": BookmarkExchange.importTitle,
        ]
        let json = (try? JSONSerialization.data(withJSONObject: words, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return json.replacingOccurrences(of: "</", with: "<\\/")
    }

    static let template = #"""
<!doctype html>
<html lang="%LANG%">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="%CSP%">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>%PAGETITLE%</title>
<style>
%STYLE%
/* The Bookmarks page's own: the folders in a column, the chosen folder's rows beside it, under the shared header. */
main { max-width: calc(var(--max) + 2 * var(--gutter)); margin: 0 auto; padding: 4px calc(var(--gutter) - var(--row-inset)) 48px;
       display: grid; grid-template-columns: 208px minmax(0, 1fr); column-gap: var(--space-6); align-items: start; }
[hidden] { display: none !important; }
.more { position: relative; }
.more .button { width: var(--control-height); padding: 0 0 1px; }
.more svg { width: 14px; height: 14px; }

/* The column of folders: Bookmarks Bar, Other Bookmarks, and the folders in them, each indented under its own. */
nav { position: sticky; top: var(--header, 56px); max-height: calc(100vh - var(--header, 56px)); overflow: auto; padding-top: var(--space-1); }
/* Set as ListItem is, Settings' and Passwords' places. */
.place { display: flex; align-items: center; gap: 6px; width: 100%; height: var(--row); margin-bottom: var(--row-gap); padding: 0 var(--row-inset) 1px; border-radius: var(--radius-row);
         font-size: var(--row-text); text-align: left; color: var(--text); }
.place:hover { background: var(--hover); }
.place:active { background: var(--pressed); }
.place.chosen { background: color-mix(in srgb, var(--accent) var(--selection), transparent); }
.place .name { flex: 1; min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.place .fold { flex: none; width: 12px; height: 12px; color: var(--muted); transition: transform var(--motion-move) var(--ease-out); }
.place .fold.open { transform: rotate(90deg); }
.place .fold.none { visibility: hidden; }
.place .glyph { flex: none; width: var(--favicon); height: var(--favicon); color: var(--icon); }
.place.chosen .glyph { color: var(--accent); }
.place.target, .row.target { background: color-mix(in srgb, var(--accent) 14%, transparent); box-shadow: inset 0 0 0 1.5px var(--accent); }
.gap { height: var(--space-3); }

/* The chosen folder's rows: one grid down the list, so names and addresses line up at any width. */
.head { position: sticky; top: var(--header, 56px); z-index: 2; background: var(--bg); padding: var(--space-3) var(--row-inset) var(--space-1);
        color: var(--faint); font-size: var(--label); font-weight: 500; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.head .button { display: none; }
#rows { position: relative; }
.row { display: grid; grid-template-columns: var(--favicon) minmax(0, 1fr) minmax(0, 38%); align-items: center; column-gap: 10px;
       min-height: var(--row); padding: 0 var(--row-inset); border-radius: var(--radius-row); color: inherit; text-decoration: none; width: 100%; text-align: left;
       scroll-margin: calc(var(--header, 56px) + 36px) 0 var(--space-2); }
.searching .row { grid-template-columns: var(--favicon) minmax(0, 1fr) minmax(0, 30%) minmax(0, 22%); }
.row:hover { background: var(--hover); }
.row:active { background: var(--pressed); }
.row.selected { background: color-mix(in srgb, var(--accent) var(--selection), transparent); }
.row:focus-visible { outline: none; }
.row:focus-visible:not(.selected) { box-shadow: inset 0 0 0 2px color-mix(in srgb, var(--accent) var(--focus), transparent); }
.row.carried { opacity: .35; }
.row img, .row .dot, .row .glyph { width: var(--favicon); height: var(--favicon); border-radius: var(--radius-small); }
.row .dot { background: var(--muted); -webkit-mask: url(data:image/png;base64,%GLOBE%) center / 17px no-repeat; }
.row .glyph { color: var(--icon); }
.glyph.folder-icon { background: currentColor; -webkit-mask: url(data:image/png;base64,%FOLDER%) center / var(--favicon) no-repeat; }
.row .title { font-size: var(--row-text); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.row .title.nameless { color: var(--muted); }
.row .where, .row .folder { color: var(--muted); font-size: var(--label); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
mark { background: none; color: inherit; font-weight: 600; }
.row .where mark { color: var(--text); }
/* Where a carried row lands: a 2px accent line with round ends between rows. */
#line { position: absolute; left: var(--row-inset); right: var(--row-inset); height: 2px; border-radius: 1px; background: var(--accent); pointer-events: none; }
@media (max-width: 640px) {
  main { grid-template-columns: minmax(0, 1fr); }
  nav { display: none; }
  /* In the column's place, the heading is a button that opens a menu of every folder. */
  .head { display: flex; padding: var(--space-1) 0; overflow: visible; }
  .head > .name { display: none; }
  .head .button { display: inline-flex; gap: var(--space-1); max-width: 100%; padding: 0 var(--space-2) 1px var(--row-inset); }
  .head .button .name { min-width: 0; overflow: hidden; text-overflow: ellipsis; }
  .head .button svg { flex: none; width: 12px; height: 12px; color: var(--muted); transform: rotate(90deg); }
  .row, .searching .row { grid-template-columns: var(--favicon) minmax(0, 1fr) auto; }
  .row .where { display: none; }
}
.empty { text-align: center; padding: var(--no-match-top) 0; color: var(--muted); }
.empty.quiet svg { display: none; }
.empty svg { width: var(--empty-mark); height: auto; color: var(--text); opacity: var(--empty-mark-opacity); display: block; margin: 0 auto var(--empty-gap); }
.empty #emptyText { max-width: var(--empty-width); margin: 0 auto; text-wrap: balance; }
.empty .button { margin-top: var(--empty-action-gap); }
#more { height: 1px; }
</style>
</head>
<body>
<header class="page-header" id="bar"><div class="inner">
  %TITLE%
  %SEARCH%
  <button class="button" id="newFolder">%NEWFOLDER%</button>
  <div class="more">
    <button class="button" id="moreButton" aria-label="%MORE%" title="%MORE%" aria-haspopup="menu" aria-expanded="false" aria-controls="moreMenu"><svg viewBox="0 0 16 16" aria-hidden="true"><g fill="currentColor"><circle cx="3" cy="8" r="1.2"/><circle cx="8" cy="8" r="1.2"/><circle cx="13" cy="8" r="1.2"/></g></svg></button>
    <div class="menu" id="moreMenu" role="menu" aria-label="%MORE%">
      <button role="menuitem" data-action="import">%IMPORT%</button>
      <button role="menuitem" data-action="export">%EXPORT%</button>
    </div>
  </div>
</div></header>
<main>
  <nav id="places" aria-label="%PAGETITLE%"></nav>
  <section>
    <div class="head" id="head" hidden><span class="name"></span><button class="button quiet" id="folderButton" aria-haspopup="menu" aria-expanded="false"><span class="name"></span></button></div>
    <div id="rows" role="listbox" aria-multiselectable="true"></div>
    <div class="empty" id="empty" hidden>%MARK%<div id="emptyText"></div><button class="button" id="importButton" hidden></button></div>
    <div id="more"></div>
  </section>
</main>
<script nonce="%NONCE%">
const ask = (body) => window.webkit.messageHandlers.%HANDLER%.postMessage(body);
const words = %WORDS%;
const fill = (text, values) => text.replace(/\{(\w+)\}/g, (m, k) => (k in values ? String(values[k]) : m));
const counted = (n) => fill(n === 1 ? words.one : words.many, { n });
const places = document.getElementById('places');
const rowsBox = document.getElementById('rows');
const head = document.getElementById('head');
const empty = document.getElementById('empty');
const query = document.getElementById('query');
const bar = document.getElementById('bar');
const moreButton = document.getElementById('moreButton');
const moreMenu = document.getElementById('moreMenu');
const folderButton = document.getElementById('folderButton');
const importButton = document.getElementById('importButton');
importButton.textContent = words.importButton;
const svg = (path, cls) => { const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'); s.setAttribute('viewBox', '0 0 16 16'); s.setAttribute('class', cls); s.setAttribute('aria-hidden', 'true'); s.innerHTML = path; return s; };
const barPath = '<path d="M2 3.2h12M4.6 7.2h6.8M4.6 10.2h6.8M2.6 5.6v7.2c0 .4.3.6.6.6h9.6c.3 0 .6-.2.6-.6V5.6" fill="none" stroke="currentColor" stroke-width="0.9" stroke-linecap="round" stroke-linejoin="round"/>';
const chevronPath = '<path d="M6 4l4 4-4 4" fill="none" stroke="currentColor" stroke-width="1.1" stroke-linecap="round" stroke-linejoin="round"/>';
const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
const icon = (url) => {
  const img = new Image(); img.alt = ''; img.loading = 'lazy'; img.src = 'zigzag://icon/?u=' + encodeURIComponent(url);
  img.onerror = () => img.replaceWith(el('span', 'dot'));
  return img;
};
const where = (url) => { const short = url.replace(/^https?:\/\/(www\.)?/, '').replace(/\/$/, ''); try { return decodeURI(short); } catch { return short; } };

// Matches are marked as the search finds them: case, accents and full-width letters aside.
const foldChar = (c) => c.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase();
const foldWords = (text) => text.split(/\s+/).map((w) => [...w].map(foldChar).join('')).filter(Boolean);
let marks = [];
function marked(text) {
  const out = document.createDocumentFragment();
  if (!marks.length) { out.append(text); return out; }
  let folded = '', offset = 0;
  const from = [];
  for (const c of text) { const f = foldChar(c); for (let k = 0; k < f.length; k++) from.push(offset); folded += f; offset += c.length; }
  from.push(text.length);
  const hit = new Uint8Array(text.length);
  for (const w of marks) for (let i = folded.indexOf(w); i >= 0; i = folded.indexOf(w, i + w.length)) hit.fill(1, from[i], from[i + w.length] ?? text.length);
  let start = 0;
  for (let i = 1; i <= text.length; i++) {
    if (i < text.length && hit[i] === hit[start]) continue;
    const part = text.slice(start, i);
    out.append(hit[start] ? el('mark', null, part) : part);
    start = i;
  }
  return out;
}

// What's shown: the folder, its rows (or a search's), and the folders in the column.
let state = null, folder = null, searching = '';
const closed = new Set();
const selected = new Set();
let anchor = null, focusing = false;
const batch = 200;
let drawn = 0;

function drawPlaces() {
  places.textContent = '';
  const hidden = new Set();
  for (const f of state.folders) {
    if (hidden.has(f.parent)) { hidden.add(f.id); continue; }
    if (f.depth === 0 && f.id === state.other) places.append(el('div', 'gap'));
    const b = el('button', 'place' + (f.id === state.folder && !searching ? ' chosen' : ''));
    b.style.paddingLeft = `calc(var(--row-inset) + ${f.depth * 14}px)`;
    b.dataset.id = f.id;
    const open = !closed.has(f.id);
    const fold = svg(chevronPath, 'fold' + (f.inner ? (open ? ' open' : '') : ' none'));
    fold.onclick = (e) => { e.stopPropagation(); if (open) closed.add(f.id); else closed.delete(f.id); drawPlaces(); };
    b.append(fold, f.depth === 0 && f.id === state.bar ? svg(barPath, 'glyph') : el('span', 'glyph folder-icon'), el('span', 'name', f.name));
    b.onclick = () => go(f.id);
    if (!open) hidden.add(f.id);
    places.append(b);
  }
}

function row(item) {
  const r = el(item.folder ? 'button' : 'a', 'row');
  r.setAttribute('role', 'option');
  r.dataset.id = item.id;
  r.draggable = true;
  if (item.folder) {
    r.append(el('span', 'glyph folder-icon'), el('span', 'title', item.title), el('span', 'where', counted(item.count)));
    r.onclick = (e) => { if (!e.shiftKey) go(item.id); };
  } else {
    r.href = item.url; r.title = item.url;
    const title = el('span', item.nameless ? 'title nameless' : 'title'); title.append(marked(item.title));
    const address = el('span', 'where'); address.append(marked(where(item.url)));
    r.append(icon(item.url), title, address);
    r.addEventListener('click', (e) => {
      if (e.shiftKey) return;
      e.preventDefault();
      ask({ action: 'open', ids: [item.id], how: e.metaKey ? (e.shiftKey ? 'front' : 'behind') : 'here' });
    });
    r.addEventListener('auxclick', (e) => { if (e.button === 1) { e.preventDefault(); ask({ action: 'open', ids: [item.id], how: 'behind' }); } });
  }
  if (searching) r.append(el('span', 'folder', item.where || ''));
  r.setAttribute('aria-selected', selected.has(item.id));
  if (selected.has(item.id)) r.classList.add('selected');
  return r;
}

const rowsNow = () => [...rowsBox.querySelectorAll('.row')];
// The row that had the keyboard before the list was drawn again: it answers the keys while nothing on the page has focus.
// focus() here would take the keyboard from the page beside this one, or from a panel.
let keyed = null;
// True while the rows chosen are the ones ⌘A chose.
let allChosen = false;
const currentRow = () => (document.activeElement === document.body ? rowsNow().find((x) => x.dataset.id === keyed) : document.activeElement?.closest?.('#rows .row')) || null;
function paint() { keyed = null; allChosen = false; for (const r of rowsNow()) { const on = selected.has(r.dataset.id); r.classList.toggle('selected', on); r.setAttribute('aria-selected', on); } }
function choose(r, extend) {
  if (!r) return;
  const rows = rowsNow(), a = rows.findIndex((x) => x.dataset.id === anchor);
  if (extend && a >= 0) {
    const b = rows.indexOf(r);
    selected.clear();
    for (let i = Math.min(a, b); i <= Math.max(a, b); i++) selected.add(rows[i].dataset.id);
  } else { selected.clear(); selected.add(r.dataset.id); anchor = r.dataset.id; }
  paint();
  focusing = true; r.focus({ preventScroll: true }); focusing = false;
  r.scrollIntoView({ block: 'nearest' });
}
function clearSelection() { selected.clear(); anchor = null; paint(); }
const chosenIDs = () => state ? state.items.filter((i) => selected.has(i.id)).map((i) => i.id) : [];

function draw(count) {
  for (const item of state.items.slice(drawn, drawn + count)) rowsBox.append(row(item));
  drawn = Math.min(state.items.length, drawn + count);
}
// Rows are drawn a screenful ahead at a time, so a folder of thousands never waits on rows far below.
function drawMore() {
  if (!state) return;
  while (drawn < state.items.length && (rowsBox.lastElementChild?.getBoundingClientRect().bottom ?? 0) < innerHeight + 600) draw(batch);
}

// `before`: how many rows to draw before anything is measured, so a list drawn again stays where it was scrolled.
function render(before) {
  document.body.classList.toggle('searching', !!searching);
  for (const name of head.querySelectorAll('.name')) name.textContent = state.name;
  head.hidden = !!searching;
  rowsBox.textContent = '';
  drawn = 0;
  draw(before);
  drawMore();
  const none = !state.items.length;
  empty.hidden = !none;
  empty.classList.toggle('quiet', !!searching || state.any);
  document.getElementById('emptyText').textContent = searching ? fill(words.noMatch, { query: searching }) : state.any ? words.emptyFolder : words.empty;
  importButton.hidden = !!searching || state.any;
  drawPlaces();
}

// `shown` is the search the rows drawn answer: '' in a folder.
let generation = 0, shown = '';
async function load() {
  const mine = ++generation, asked = searching;
  const answer = await ask({ action: 'list', folder, query: asked });
  if (mine !== generation || !answer) return;
  const again = state?.folder === answer.folder && shown === asked;
  state = answer; folder = answer.folder; shown = asked;
  marks = searching ? foldWords(searching) : [];
  const keep = new Set(state.items.map((i) => i.id));
  for (const id of [...selected]) if (!keep.has(id)) selected.delete(id);
  // The folders on the way to the one shown stay open in the column.
  for (const id of state.path) closed.delete(id);
  const had = currentRow()?.dataset.id;
  // With its own row gone, the first one still chosen has the keys.
  keyed = had && (selected.has(had) ? had : chosenIDs()[0]);
  render(again ? drawn : 0);
}
function go(id) { folder = id; searching = ''; query.value = ''; selected.clear(); anchor = null; scrollTo(0, 0); load(); }
// The browser asks after a change anywhere: shown again where it was, the search kept.
window.zigzagRefresh = load;
window.zigzagShowFolder = go;
window.zigzagFocusSearch = () => { query.focus(); query.select(); };
window.zigzagSelectAll = () => {
  if ((document.activeElement === query && query.value) || !rowsBox.querySelector('.row')) return false;
  if (document.activeElement === query) query.blur();
  draw(state.items.length);
  selected.clear(); for (const i of state.items) selected.add(i.id); paint(); allChosen = true;
  return true;
};

let timer;
// Typing waits a moment before the search; Return runs it at once.
const search = () => { clearTimeout(timer); searching = query.value.trim(); selected.clear(); return load(); };
query.addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(search, 120); });
query.addEventListener('keydown', async (e) => {
  if (e.isComposing || e.keyCode === 229) return;
  if (e.key === 'Enter') {
    e.preventDefault();
    // Until the search typed is the one drawn, the first row is another list's.
    if (query.value.trim() !== shown) await search();
    const first = query.value.trim() === shown && rowsBox.querySelector('a.row');
    if (first) ask({ action: 'open', ids: [first.dataset.id], how: e.metaKey ? 'behind' : 'here' });
  }
  if (e.key === 'Escape' && query.value) { query.value = ''; query.dispatchEvent(new Event('input')); e.preventDefault(); }
});

// The keyboard, as in a Mac list: the arrows choose (⇧ adds), Return opens (⌘Return in tabs behind), Delete deletes.
document.addEventListener('keydown', (e) => {
  if (e.isComposing || e.keyCode === 229 || moreMenu.classList.contains('open')) return;
  const inQuery = document.activeElement === query;
  const rows = rowsNow();
  let r = currentRow();
  const modified = e.metaKey || e.ctrlKey || e.altKey;
  if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
    if (modified) return;
    if (inQuery) { if (e.key === 'ArrowDown' && rows.length) { e.preventDefault(); choose(rows[0]); } return; }
    if (!r) { if (rows.length) { e.preventDefault(); choose(rows[0]); } return; }
    e.preventDefault();
    const at = rows.indexOf(r);
    if (e.key === 'ArrowUp' && at === 0 && !e.shiftKey) { clearSelection(); query.focus(); return; }
    if (e.key === 'ArrowDown' && at === rows.length - 1) drawMore();
    const next = rowsNow();
    choose(next[Math.max(0, Math.min(next.length - 1, at + (e.key === 'ArrowDown' ? 1 : -1)))], e.shiftKey);
    return;
  }
  // After ⌘A, Delete and Esc act on every row it chose with no row focused, unless that Esc closed the ⋯ menu.
  if (!r && allChosen && !e.defaultPrevented && ['Backspace', 'Delete', 'Escape'].includes(e.key)) r = rows.find((x) => selected.has(x.dataset.id));
  if (inQuery || !r) return;
  if (e.key === 'Enter') {
    e.preventDefault();
    const ids = chosenIDs().length ? chosenIDs() : [r.dataset.id];
    const item = state.items.find((i) => i.id === r.dataset.id);
    if (e.metaKey) { ask({ action: 'open', ids: ids.filter((id) => !state.items.find((i) => i.id === id)?.folder), how: 'behind' }); return; }
    if (item?.folder) go(item.id); else ask({ action: 'open', ids: [r.dataset.id], how: 'here' });
    return;
  }
  if ((e.key === 'Backspace' || e.key === 'Delete') && !e.ctrlKey && !e.altKey && !e.metaKey) {
    e.preventDefault();
    if (!selected.has(r.dataset.id)) choose(r);
    removeChosen();
    return;
  }
  if (e.key === 'Escape' && selected.size) { e.preventDefault(); clearSelection(); return; }
  if (!modified && e.key.length === 1 && e.key.trim()) { e.preventDefault(); query.focus(); query.value += e.key; query.dispatchEvent(new Event('input')); }
});

// Delete: the chosen go, and the row after them is chosen next, as in Finder.
function removeChosen() {
  const rows = rowsNow(), ids = chosenIDs();
  if (!ids.length) return;
  const gone = new Set(ids);
  const last = rows.map((x) => x.dataset.id).lastIndexOf(ids[ids.length - 1]);
  const next = rows.slice(last + 1).find((x) => !gone.has(x.dataset.id)) || rows.slice(0, last).reverse().find((x) => !gone.has(x.dataset.id));
  ask({ action: 'delete', ids });
  // Gone at once, so the next key acts on the row now chosen.
  for (const x of rows) if (gone.has(x.dataset.id)) x.remove();
  if (next) choose(next); else clearSelection();
}

rowsBox.addEventListener('click', (e) => {
  const r = e.target.closest('.row');
  if (!r || !e.shiftKey) return;
  e.preventDefault(); e.stopPropagation();
  choose(r, true);
}, true);
rowsBox.addEventListener('focusin', (e) => { const r = e.target.closest('.row'); if (r && !focusing && !selected.has(r.dataset.id)) choose(r); });
document.addEventListener('mousedown', (e) => {
  const r = e.target.closest?.('.row');
  // As it takes the focus off a row.
  keyed = null;
  if (r && e.button === 0 && !e.shiftKey && !e.metaKey && !selected.has(r.dataset.id)) { selected.clear(); selected.add(r.dataset.id); anchor = r.dataset.id; paint(); }
  else if (!r && !e.target.closest?.('.menu, .more, .search, .head .button, nav')) clearSelection();
});
// A right-click: the row's menu, for every chosen row if it's one of them.
rowsBox.addEventListener('contextmenu', (e) => {
  const r = e.target.closest('.row');
  if (!r) return;
  e.preventDefault();
  if (!selected.has(r.dataset.id)) choose(r);
  ask({ action: 'menu', ids: chosenIDs(), x: e.clientX, y: e.clientY });
});
places.addEventListener('contextmenu', (e) => {
  const p = e.target.closest('.place');
  if (!p) return;
  e.preventDefault();
  ask({ action: 'menu', ids: [p.dataset.id], x: e.clientX, y: e.clientY });
});

// Carrying rows: they stay faint, a line marks where they land between rows, and a folder's middle takes them in.
let carried = [], line = null;
const showLine = (y) => { if (!line) { line = el('div'); line.id = 'line'; rowsBox.append(line); } line.style.top = (y - 1) + 'px'; };
const hideLine = () => { line?.remove(); line = null; for (const t of document.querySelectorAll('.target')) t.classList.remove('target'); };
rowsBox.addEventListener('dragstart', (e) => {
  const r = e.target.closest('.row');
  if (!r) return;
  if (!selected.has(r.dataset.id)) { selected.clear(); selected.add(r.dataset.id); anchor = r.dataset.id; paint(); }
  carried = chosenIDs();
  e.dataTransfer.setData('application/x-zigzag-bookmarks', JSON.stringify(carried));
  e.dataTransfer.effectAllowed = 'move';
  requestAnimationFrame(() => { for (const x of rowsNow()) if (selected.has(x.dataset.id)) x.classList.add('carried'); });
});
rowsBox.addEventListener('dragend', () => { carried = []; hideLine(); for (const x of rowsNow()) x.classList.remove('carried'); });
// Where a drop at this point lands: into a folder row's middle, or between rows (only in a folder, not a search).
function landing(e) {
  const r = e.target.closest?.('.row');
  if (!r) return searching ? null : { folder: state.folder, index: state.items.length, y: rowsBox.lastElementChild ? rowsBox.lastElementChild.offsetTop + rowsBox.lastElementChild.offsetHeight : 0 };
  const box = r.getBoundingClientRect(), item = state.items.find((i) => i.id === r.dataset.id);
  const part = (e.clientY - box.top) / box.height;
  if (item?.folder && part > 0.25 && part < 0.75 && !carried.includes(item.id)) return { folder: item.id, index: 1e9, into: r };
  if (searching) return null;
  const index = state.items.findIndex((i) => i.id === r.dataset.id) + (part >= 0.5 ? 1 : 0);
  return { folder: state.folder, index, y: r.offsetTop + (part >= 0.5 ? r.offsetHeight : 0) };
}
rowsBox.addEventListener('dragover', (e) => {
  if (!carried.length) return;
  const to = landing(e);
  hideLine();
  if (!to) return;
  e.preventDefault();
  e.dataTransfer.dropEffect = 'move';
  if (to.into) to.into.classList.add('target'); else showLine(to.y);
});
rowsBox.addEventListener('dragleave', (e) => { if (!rowsBox.contains(e.relatedTarget)) hideLine(); });
rowsBox.addEventListener('drop', (e) => {
  const to = carried.length ? landing(e) : null;
  hideLine();
  if (!to) return;
  e.preventDefault();
  ask({ action: 'move', ids: carried, folder: to.folder, index: Math.min(to.index, 1e6) });
});
places.addEventListener('dragover', (e) => {
  const p = e.target.closest('.place');
  hideLine();
  if (!p || !carried.length || carried.includes(p.dataset.id)) return;
  e.preventDefault();
  p.classList.add('target');
});
places.addEventListener('dragleave', (e) => { const p = e.target.closest('.place'); if (p && !p.contains(e.relatedTarget)) p.classList.remove('target'); });
places.addEventListener('drop', (e) => {
  const p = e.target.closest('.place');
  hideLine();
  if (!p || !carried.length) return;
  e.preventDefault();
  ask({ action: 'move', ids: carried, folder: p.dataset.id, index: 1e6 });
});

// The folders' menu is the browser's own, as a row's is: it scrolls however many there are.
folderButton.append(svg(chevronPath, 'chevron'));
folderButton.onclick = () => {
  const box = folderButton.getBoundingClientRect();
  folderButton.setAttribute('aria-expanded', 'true');
  ask({ action: 'folders', folder: state.folder, x: box.left, y: box.bottom }).finally(() => folderButton.setAttribute('aria-expanded', 'false'));
};

document.getElementById('newFolder').onclick = async () => {
  if (searching) { searching = ''; query.value = ''; }
  await ask({ action: 'newFolder', folder: state ? state.folder : folder });
};
importButton.onclick = () => ask({ action: 'import' });
// The ⋯ menu, drawn as Zigzag's menus are.
const closeMenu = () => { moreMenu.classList.remove('open'); moreMenu.classList.add('closing'); moreButton.setAttribute('aria-expanded', 'false'); };
moreButton.onclick = (e) => {
  e.stopPropagation();
  const open = !moreMenu.classList.contains('open');
  if (!open) { closeMenu(); return; }
  moreMenu.classList.remove('closing'); moreMenu.classList.add('open'); moreButton.setAttribute('aria-expanded', 'true');
  moreMenu.querySelector('[role="menuitem"]').focus();
};
moreMenu.addEventListener('click', (e) => { const b = e.target.closest('[data-action]'); if (!b) return; closeMenu(); ask({ action: b.dataset.action }); });
moreMenu.addEventListener('keydown', (e) => {
  const items = [...moreMenu.querySelectorAll('[role="menuitem"]')], at = items.indexOf(document.activeElement);
  if (e.key === 'Escape') { e.preventDefault(); closeMenu(); moreButton.focus(); }
  if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); items[(at + (e.key === 'ArrowDown' ? 1 : items.length - 1)) % items.length].focus(); }
});
document.addEventListener('click', (e) => { if (!e.target.closest('.more') && moreMenu.classList.contains('open')) closeMenu(); });

new ResizeObserver(() => document.documentElement.style.setProperty('--header', bar.offsetHeight + 'px')).observe(bar);
addEventListener('scroll', () => { bar.classList.toggle('scrolled', scrollY > 0); drawMore(); }, { passive: true });
load();
</script>
</body>
</html>
"""#
}
