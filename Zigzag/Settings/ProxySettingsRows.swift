import AppKit

/// Settings › Network's proxy rows for one profile (#996): how pages connect, and the manual server's details.
@MainActor
final class ProxySettingsRows: NSObject {
    let group = FormGroup()
    /// A row came or went, or a line under one changed: the page lays out again.
    var onLayoutChange: (() -> Void)?
    private(set) var profile = Profile.defaultID
    private var token: SignalToken?

    private let mode = SlidingSwitch([.text(String(localized: "System", comment: "A choice for Proxy in Settings › Network: pages use the Mac's own proxy settings.")),
                                      .text(String(localized: "Direct", comment: "A choice for Proxy in Settings › Network: pages connect with no proxy, even when the Mac's settings name one.")),
                                      .text(String(localized: "Manual", comment: "A choice for Proxy in Settings › Network: pages go through a proxy server you enter."))])
    private let kind = SlidingSwitch([.text("HTTP"), .text("HTTPS"), .text("SOCKS5")])
    private let host = ProxySettingsRows.field("proxy.example.com", width: 200)
    private let port = ProxySettingsRows.field(String(localized: "Port", comment: "Placeholder of the proxy server's port number in Settings › Network."), width: 72)
    private let username = ProxySettingsRows.field(String(localized: "Optional", comment: "Placeholder of the proxy's username and password fields in Settings › Network: they can be left empty."), width: 200)
    private let password = ProxySettingsRows.field(String(localized: "Optional", comment: "Placeholder of the proxy's username and password fields in Settings › Network: they can be left empty."), width: 200, secure: true)
    private let bypass = ProxySettingsRows.field("localhost, *.example.com", width: 280)

    private(set) lazy var modeRow = FormRow(title: String(localized: "Proxy", comment: "A setting in Settings › Network: how this profile's pages connect, through the Mac's proxy settings, directly, or through a server you enter."),
                                            control: mode)
    private lazy var kindRow = FormRow(title: String(localized: "Type", comment: "A setting in Settings › Network, with Manual chosen: the kind of proxy server, HTTP, HTTPS or SOCKS5."), control: kind)
    private(set) lazy var serverRow: FormRow = {
        let stack = NSStackView(views: [host, port])
        stack.spacing = Tokens.Space.x2
        return FormRow(title: String(localized: "Server", comment: "A setting in Settings › Network, with Manual chosen: the proxy server's address and port."), control: stack)
    }()
    private lazy var usernameRow = FormRow(title: String(localized: "Username", comment: "Label of the proxy's username field in Settings › Network."),
                                           detail: String(localized: "The username and password are kept in your Keychain on this Mac only.", comment: "Explanation under the proxy's Username in Settings › Network."),
                                           control: username)
    private lazy var passwordRow = FormRow(title: String(localized: "Password", comment: "Label of the proxy's password field in Settings › Network."), control: password)
    private lazy var bypassRow = FormRow(title: String(localized: "Don’t use the proxy for", comment: "A setting in Settings › Network, with Manual chosen: addresses that connect directly instead of through the proxy."),
                                         detail: String(localized: "Separate addresses with commas. *.example.com also covers its subdomains.", comment: "Explanation under “Don’t use the proxy for” in Settings › Network."),
                                         control: bypass)
    private var manualRows: [FormRow] { [kindRow, serverRow, usernameRow, passwordRow, bypassRow] }

    override init() {
        super.init()
        // Rows size a control by its fitting size: the switches fit their longest choice.
        for control in [mode, kind] {
            control.translatesAutoresizingMaskIntoConstraints = false
            control.widthAnchor.constraint(equalToConstant: control.fittingWidth).isActive = true
            control.heightAnchor.constraint(equalToConstant: Tokens.Page.controlHeight).isActive = true
        }
        for row in [modeRow] + manualRows { group.add(row) }
        mode.onChange = { [weak self] index in self?.choseMode(index) }
        kind.onChange = { [weak self] _ in self?.save() }
        for field in [host, port, bypass] { watch(field, action: #selector(serverChanged)) }
        for field in [username, password] { watch(field, action: #selector(signInChanged)) }
        token = ProxySettings.changed.observe { [weak self] id in
            guard let self, id == self.profile else { return }
            self.refreshDetails()
        }
    }

    private static func field(_ placeholder: String, width: CGFloat, secure: Bool = false) -> FilledField {
        let field = FilledField(placeholder: placeholder, secure: secure)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        field.heightAnchor.constraint(equalToConstant: Tokens.Page.controlHeight).isActive = true
        field.field.setAccessibilityLabel(placeholder)
        return field
    }

    private func watch(_ field: FilledField, action: Selector) {
        field.field.target = self
        field.field.action = action
        field.field.cell?.sendsActionOnEndEditing = true
    }

    /// Shows a profile's setting.
    func show(profile id: UUID) {
        profile = id
        let setting = ProxySettings.setting(for: id)
        mode.selectedIndex = ProxySetting.Mode.allCases.firstIndex(of: setting.mode) ?? 0
        kind.selectedIndex = [ProxyServer.Kind.http, .https, .socks5].firstIndex(of: setting.kind) ?? 0
        host.stringValue = setting.host
        port.stringValue = setting.port.map(String.init) ?? ""
        bypass.stringValue = setting.bypass.joined(separator: ", ")
        let signIn = ProxySignIns.signIn(for: id)
        username.stringValue = signIn?.username ?? ""
        password.stringValue = signIn?.password ?? ""
        host.isInvalid = false
        port.isInvalid = false
        refreshDetails()
    }

    private func choseMode(_ index: Int) {
        save()
        // Manual with no server yet: straight into the field to type one.
        if ProxySetting.Mode.allCases[index] == .manual, ProxySettings.setting(for: profile).server == nil {
            DispatchQueue.main.async { [weak self] in self?.host.window?.makeFirstResponder(self?.host.field) }
        }
    }

    @objc private func serverChanged() { save() }

    @objc private func signInChanged() {
        let name = username.stringValue.trimmingCharacters(in: .whitespaces)
        ProxySignIns.set(name.isEmpty ? nil : ProxySignIns.SignIn(username: name, password: password.stringValue), for: profile)
        ProxySettings.signInChanged(for: profile)
    }

    /// What the rows say now, kept. A host or port Zigzag can't use is marked and not kept: the server stays the
    /// last good one.
    private func save() {
        var setting = ProxySettings.setting(for: profile)
        setting.mode = ProxySetting.Mode.allCases[max(0, mode.selectedIndex)]
        setting.kind = [ProxyServer.Kind.http, .https, .socks5][max(0, kind.selectedIndex)]
        setting.bypass = ProxySetting.bypassRules(from: bypass.stringValue)
        let typedHost = host.stringValue.trimmingCharacters(in: .whitespaces)
        let typedPort = port.stringValue.trimmingCharacters(in: .whitespaces)
        let validHost = ProxySetting.validHost(typedHost)
        let validPort = Int(typedPort).flatMap { ProxySetting.isValidPort($0) ? $0 : nil }
        host.isInvalid = !typedHost.isEmpty && validHost == nil
        port.isInvalid = !typedPort.isEmpty && validPort == nil
        if !host.isInvalid, !port.isInvalid {
            setting.host = validHost ?? ""
            setting.port = validPort
        }
        ProxySettings.set(setting, for: profile)
        refreshDetails()
    }

    /// The lines under the rows, and which rows show.
    private func refreshDetails() {
        let setting = ProxySettings.setting(for: profile)
        let manual = setting.mode == .manual
        var changed = false
        for row in manualRows where row.isAvailable != manual {
            row.isAvailable = manual
            changed = true
        }
        let modeDetail: String
        if let name = ProfileProxy.controllingExtension(of: profile) {
            modeDetail = String(localized: "\(name) controls the proxy in this profile now. This setting applies again once it stops.",
                                comment: "Explanation under Proxy in Settings › Network while an extension sets the proxy. The placeholder is the extension's name, like FoxyProxy.")
        } else {
            modeDetail = switch setting.mode {
            case .system: String(localized: "Pages use your Mac’s network settings.", comment: "Explanation under Proxy in Settings › Network with System chosen.")
            case .direct: String(localized: "Pages connect directly, even when your Mac’s settings name a proxy.", comment: "Explanation under Proxy in Settings › Network with Direct chosen.")
            case .manual: String(localized: "Pages go through the server below.", comment: "Explanation under Proxy in Settings › Network with Manual chosen.")
            }
        }
        let serverDetail: String
        if host.isInvalid || port.isInvalid {
            serverDetail = String(localized: "Enter a host name or IP address, and a port from 1 to 65535.", comment: "Under Server in Settings › Network when the proxy's address or port can't be used.")
        } else if manual, setting.server == nil {
            serverDetail = String(localized: "Until a server is entered, pages use your Mac’s network settings.", comment: "Under Server in Settings › Network with Manual chosen and no server entered yet.")
        } else {
            serverDetail = ""
        }
        if modeRow.detailText != modeDetail || serverRow.detailText != serverDetail { changed = true }
        modeRow.detailText = modeDetail
        serverRow.detailText = serverDetail
        if changed { onLayoutChange?() }
    }

    #if DEBUG
    var debugMode: SlidingSwitch { mode }
    var debugKind: SlidingSwitch { kind }
    var debugHost: FilledField { host }
    var debugPort: FilledField { port }
    var debugUsername: FilledField { username }
    var debugPassword: FilledField { password }
    var debugBypass: FilledField { bypass }
    func debugCommitServer() { serverChanged() }
    func debugCommitSignIn() { signInChanged() }
    #endif
}
