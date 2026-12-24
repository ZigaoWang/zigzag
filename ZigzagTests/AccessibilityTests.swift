import AppKit
import Testing
@testable import Zigzag

/// VoiceOver on drawn controls: one named element each, no symbol names, container views skipped.
@MainActor
struct AccessibilityTests {
    /// Every accessibility element under `root`, depth first.
    private func elements(under root: NSView) -> [NSObject] {
        var found: [NSObject] = []
        func walk(_ object: NSObject, depth: Int) {
            guard depth < 60 else { return }
            let children = (object as? NSView)?.accessibilityChildren() ?? (object as? NSAccessibilityElement)?.accessibilityChildren() ?? []
            for case let child as NSObject in children {
                found.append(child)
                walk(child, depth: depth + 1)
            }
        }
        if root.isAccessibilityElement() { found.append(root) }
        walk(root, depth: 0)
        return found
    }

    private func role(_ object: NSObject) -> NSAccessibility.Role? {
        (object as? NSView)?.accessibilityRole() ?? (object as? NSAccessibilityElement)?.accessibilityRole()
    }

    private func name(_ object: NSObject) -> String {
        let view = object as? NSView, element = object as? NSAccessibilityElement
        let label = view?.accessibilityLabel() ?? element?.accessibilityLabel() ?? ""
        let title = view?.accessibilityTitle() ?? element?.accessibilityTitle() ?? ""
        return label.isEmpty ? title : label
    }

    /// VoiceOver problems under `root`: unnamed controls, symbol names, images read separately.
    private func problems(under root: NSView) -> [String] {
        var problems: [String] = []
        let pressable: Set<NSAccessibility.Role> = [.button, .checkBox, .radioButton, .popUpButton, .menuButton, .disclosureTriangle, .row, .cell]
        for object in elements(under: root) {
            // Overlay scrollers show up as accessibility buttons; AppKit names them.
            if String(describing: type(of: object)).contains("ScrollerPart") { continue }
            guard let role = role(object) else { continue }
            let said = name(object)
            if pressable.contains(role), said.isEmpty { problems.append("unnamed \(role.rawValue): \(type(of: object))") }
            if let button = object as? IconButton {
                let symbolName = Tokens.Symbol.image(button.symbol, size: button.symbolSize).accessibilityDescription
                if said == button.symbol || (symbolName != nil && said == symbolName && said != button.toolTip.map(IconButton.withoutShortcut)) {
                    problems.append("symbol name '\(said)' on \(button.symbol)")
                }
            }
            if let view = object as? InteractiveView, view.isAccessibilityControl {
                for child in view.accessibilityChildren() ?? [] where InteractiveView.isDecoration(child) {
                    problems.append("decoration read inside '\(said)': \(type(of: child))")
                }
            }
        }
        return problems
    }

    private func controls(under root: NSView) -> [NSObject] {
        elements(under: root).filter { role($0).map(InteractiveView.controlRoles.contains) ?? false }
    }

    @Test func anIconButtonIsOneNamedButton() {
        let button = IconButton(symbol: "rectangle.split.2x1", toolTip: "Split View (⌃⌘S)")
        #expect(button.isAccessibilityElement())
        #expect(button.accessibilityRole() == .button)
        #expect(button.accessibilityLabel() == "Split View")
        // The symbol isn't a separate element.
        #expect(button.accessibilityChildren()?.isEmpty ?? true)
        // The tooltip names it, without the shortcut.
        button.toolTip = "返回（⌘[）"
        #expect(button.accessibilityLabel() == "返回")
    }

    @Test func aPressReachesTheClick() {
        let button = TextButton(title: "Done")
        var pressed = 0
        button.onClick = { _ in pressed += 1 }
        #expect(button.isAccessibilityElement())
        #expect(button.accessibilityPerformPress())
        #expect(pressed == 1)
        button.isEnabled = false
        #expect(!button.accessibilityPerformPress())
        #expect(pressed == 1)
    }

    @Test func aSwitchSaysItsState() {
        let toggle = Toggle(isOn: true)
        #expect(toggle.isAccessibilityElement())
        #expect(toggle.accessibilityRole() == .checkBox)
        #expect(toggle.accessibilityValue() as? Int == 1)
        toggle.isOn = false
        #expect(toggle.accessibilityValue() as? Int == 0)
    }

    @Test func aClickableViewWithNoRoleIsANamedButton() {
        let view = InteractiveView()
        let label = Label("Open Folder")
        view.addSubview(label)
        #expect(!view.isAccessibilityElement())
        view.onClick = { _ in }
        #expect(view.isAccessibilityElement())
        #expect(view.accessibilityRole() == .button)
        #expect(view.accessibilityLabel() == "Open Folder")
        #expect(view.accessibilityChildren()?.contains { ($0 as? NSView) === label } != true)
    }

    @Test func aPanelOfControlsIsNotOneElement() {
        let panel = InteractiveView()
        panel.setAccessibilityRole(.group)
        let a = IconButton(symbol: "chevron.left", toolTip: "Back"), b = IconButton(symbol: "chevron.right", toolTip: "Forward")
        [a, b].forEach(panel.addSubview)
        #expect(!panel.isAccessibilityElement())
        let reached = controls(under: panel).compactMap { $0 as? IconButton }
        #expect(reached.count == 2)
        // A named group is entered, its controls still separate.
        panel.setAccessibilityLabel("Navigation")
        #expect(panel.isAccessibilityElement())
        #expect(controls(under: panel).count == 2)
        // Unless marked ignored.
        let quiet = InteractiveView()
        quiet.onClick = { _ in }
        quiet.setAccessibilityElement(false)
        #expect(!quiet.isAccessibilityElement())
    }

    @Test func theSidebarsControlsAreNamed() {
        let sidebar = SidebarView()
        sidebar.frame = NSRect(x: 0, y: 0, width: 260, height: 700)
        sidebar.layoutSubtreeIfNeeded()
        #expect(problems(under: sidebar) == [])
        let named = Set(controls(under: sidebar).map(name))
        #expect(named.contains(String(localized: "Downloads", comment: "Tooltip of the sidebar's downloads button.")))
        #expect(named.contains(IconButton.withoutShortcut(SidebarView.addTip)))
        #expect(named.contains(String(localized: "Back", comment: "Tooltip of the sidebar's back button.")))
    }

    @Test func aTabRowIsItsTitleAndSaysWhenItsCurrent() {
        let tab = Tab(url: URL(string: "https://example.com")!, title: "Example Domain", spaceID: UUID())
        let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 220, height: Tokens.Sidebar.rowHeight))
        row.configure(tab: tab)
        row.isSelected = true
        row.isHovered = true
        row.layoutSubtreeIfNeeded()
        #expect(row.isAccessibilityElement())
        #expect(row.accessibilityRole() == .button)
        #expect(row.accessibilityLabel() == "Example Domain")
        #expect(row.isAccessibilitySelected())
        // The title isn't read twice; the close button is separate and named.
        let children = row.accessibilityChildren() ?? []
        #expect(!children.contains { $0 is Label })
        #expect(children.contains { ($0 as? NSView) === row.closeButton })
        #expect(row.closeButton.accessibilityLabel() == String(localized: "Close Tab", comment: "Tooltip of a button on a tab's row in the sidebar."))
        #expect(problems(under: row) == [])
        row.isSelected = false
        #expect(!row.isAccessibilitySelected())
    }

    @Test func theTopBarsControlsAreNamed() {
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.showsTopBar = true
        root.layoutSubtreeIfNeeded()
        #expect(problems(under: root.topBar) == [])
        let tools = DeveloperBarTools()
        tools.frame = NSRect(x: 0, y: 0, width: 900, height: TopBarView.height)
        tools.layoutSubtreeIfNeeded()
        #expect(problems(under: tools) == [])
        #expect(controls(under: tools).count >= DeveloperBarTools.parts.count)
    }

    @Test func thePaneStripsControlsAreNamed() {
        let header = PaneHeaderView(frame: NSRect(x: 0, y: 0, width: 600, height: PaneHeaderView.height))
        header.layoutSubtreeIfNeeded()
        #expect(problems(under: header) == [])
        #expect(controls(under: header).contains { name($0) == String(localized: "Swap Sides", comment: "Tooltip of a button in the strip on top of each page of a split view: swaps the two pages.") })
    }

    @Test func siteControlsAreNamed() throws {
        let tab = Tab(url: URL(string: "https://example.com/page")!, title: "Example", spaceID: UUID())
        let panel = try #require(SitePanel.forTesting(tab: tab))
        panel.frame = NSRect(x: 0, y: 0, width: SitePanel.width, height: 600)
        panel.layoutSubtreeIfNeeded()
        #expect(problems(under: panel) == [])
        #expect(!controls(under: panel).isEmpty)
    }

    @Test func aSettingsPanesControlsAreNamed() {
        for pane in [SettingsPane.general, .appearance, .sidebar, .downloads] {
            let settings = SettingsView(pane: pane)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.layoutSubtreeIfNeeded()
            #expect(problems(under: settings) == [], "\(pane)")
            #expect(controls(under: settings).contains { role($0) == .checkBox || role($0) == .popUpButton }, "\(pane)")
        }
    }

    /// What VoiceOver calls each field, menu and switch in a form, top to bottom, without the words a menu shows.
    private func names(in sheet: FormSheet) -> [String] {
        sheet.selfAndDescendants(of: NSView.self).compactMap { view -> String? in
            if let filled = view as? FilledField { return filled.field.accessibilityLabel() ?? "" }
            guard view is DropdownButton || view is Toggle else { return nil }
            return (view as? InteractiveView)?.givenAccessibilityLabel ?? ""
        }
    }

    @Test func aFormsControlsTakeTheirLabels() {
        let site = FilledField(placeholder: "github.com"), app = FilledField(placeholder: "Choose an app…"), new = FilledField(placeholder: "New Folder")
        let folder = DropdownButton(), match = DropdownButton(), named = Toggle(isOn: false), arguments = MultilineField(text: "")
        for menu in [folder, match] { menu.options = [DropdownButton.Option(title: "First"), DropdownButton.Option(title: "Second")] }
        named.setAccessibilityLabel("Its own")
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 700))
        let sheet = FormSheet.show(in: host, title: "Edit",
                                   rows: [.init(label: "Address", view: site), .init(label: "Folder", view: folder),
                                          .init(label: "App", view: NSStackView(views: [app, PillButton(title: "Choose…")])),
                                          .init(label: "Match", view: NSStackView(views: [match, IconButton(symbol: "info.circle", toolTip: "About")])),
                                          .init(label: "Enabled", view: named), .init(label: "Arguments", view: arguments, height: 96),
                                          .init(label: "", view: new)],
                                   confirmTitle: "Save") { _ in }
        defer { sheet.close() }
        #expect(names(in: sheet) == ["Address", "Folder", "App", "Match", "Its own", "New Folder"])
        #expect(arguments.accessibilityLabel() == "Arguments")
        // A menu still says its choice.
        #expect(folder.accessibilityValue() as? String == "First")
        // The label changes, and the name with it, but never one the caller gave.
        sheet.setLabel("File extensions", forRow: 0)
        sheet.setLabel("On", forRow: 4)
        #expect(names(in: sheet) == ["File extensions", "Folder", "App", "Match", "Its own", "New Folder"])
    }

    @Test func theSheetsFieldsAreNamed() throws {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 900))
        let page = SavePath.Page(url: try #require(URL(string: "https://example.com/")), title: "Example")
        let sheets = [SiteSearchSheet.show(.builtIn(SiteSearch.builtIn[0]), in: host), SavePlaceSheet.show(page: page, spaceID: Library.shared.spaces[0].id, in: host) { _ in },
                      PageSizeSheet.add(in: host), KeptCookiesSheet.add(in: host, profile: Profiles.shared.default.id)]
        defer { sheets.forEach { $0.close() } }
        for sheet in sheets {
            let said = names(in: sheet)
            #expect(!said.isEmpty && !said.contains(""), "\(said)")
            #expect(Set(said).count == said.count, "\(said)")
        }
    }
}
