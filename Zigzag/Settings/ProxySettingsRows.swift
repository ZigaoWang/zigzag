import AppKit

/// Settings › Network's rows for one profile (#996): how pages connect, the manual server's details, and Secure DNS.
@MainActor
final class ProxySettingsRows: NSObject {
    let group = FormGroup()
    /// A row came or went, or a line under one changed: the page lays out again.
    var onLayoutChange: (() -> Void)?
    private(set) var profile = Profile.defaultID
    private var token: SignalToken?

    /// What's kept for a profile.
    private struct Kept: Equatable {
        var proxy = ProxySetting()
        var signIn: ProxySignIns.SignIn?
        var dns = SecureDNSSetting()
        /// What each of `fields` says, in their order.
        var texts: [String] {
            [proxy.host, proxy.port.map(String.init) ?? "", proxy.bypass.joined(separator: ", "), signIn?.username ?? "", signIn?.password ?? "", dns.custom]
        }

        static func of(_ profile: UUID) -> Kept {
            Kept(proxy: ProxySettings.setting(for: profile), signIn: ProxySignIns.signIn(for: profile), dns: ProxySettings.secureDNS(for: profile))
        }
    }

    /// The profile's, as the rows last showed or saved it.
    private var shown = Kept()

    private let mode = SlidingSwitch([.text(String(localized: "System", comment: "A choice for Proxy in Settings › Network: pages use the Mac's own proxy settings.")),
                                      .text(String(localized: "Direct", comment: "A choice for Proxy in Settings › Network: pages connect with no proxy, even when the Mac's settings name one.")),
                                      .text(String(localized: "Manual", comment: "A choice for Proxy in Settings › Network: pages go through a proxy server you enter."))])
    private let kind = SlidingSwitch([.text("HTTP"), .text("HTTPS"), .text("SOCKS5")])
    private let host = ProxySettingsRows.field("proxy.example.com", width: 200)
    private let port = ProxySettingsRows.field(String(localized: "Port", comment: "Placeholder of the proxy server's port number in Settings › Network."), width: 72)
    private let username = ProxySettingsRows.field(String(localized: "Optional", comment: "Placeholder of the proxy's username and password fields in Settings › Network: they can be left empty."), width: 200)
    private let password = ProxySettingsRows.field(String(localized: "Optional", comment: "Placeholder of the proxy's username and password fields in Settings › Network: they can be left empty."), width: 200, secure: true)
    private let bypass = ProxySettingsRows.field("localhost, *.example.com", width: 280)
    private var fields: [FilledField] { [host, port, bypass, username, password, dnsAddress] }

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
    private(set) lazy var bypassRow = FormRow(title: String(localized: "Don’t use the proxy for", comment: "A setting in Settings › Network, with Manual chosen: addresses that connect directly instead of through the proxy."),
                                         detail: Self.bypassDetail, control: bypass)
    private static var bypassDetail: String {
        String(localized: "Separate addresses with commas. *.example.com also covers its subdomains.", comment: "Explanation under “Don’t use the proxy for” in Settings › Network.")
    }
    private var manualRows: [FormRow] { [kindRow, serverRow, usernameRow, passwordRow, bypassRow] }

    private let dns = DropdownButton()
    private let dnsAddress = ProxySettingsRows.field("https://dns.example/dns-query", width: 280)
    private(set) lazy var dnsRow = FormRow(title: String(localized: "Secure DNS", comment: "A setting in Settings › Network: which encrypted DNS server looks up the addresses of this profile's pages, or Off."),
                                           control: dns)
    private(set) lazy var dnsAddressRow = FormRow(title: String(localized: "DNS server", comment: "A setting in Settings › Network, with Secure DNS set to Custom: the https address of the DNS server."),
                                                  control: dnsAddress)

    override init() {
        super.init()
        // Rows size a control by its fitting size: the switches fit their longest choice.
        for control in [mode, kind] {
            control.translatesAutoresizingMaskIntoConstraints = false
            control.widthAnchor.constraint(equalToConstant: control.fittingWidth).isActive = true
            control.heightAnchor.constraint(equalToConstant: Tokens.Page.controlHeight).isActive = true
        }
        for row in [modeRow] + manualRows + [dnsRow, dnsAddressRow] { group.add(row) }
        dns.options = SecureDNSSetting.Mode.allCases.map { DropdownButton.Option(title: Self.title(of: $0)) }
        dns.onSelect = { [weak self] index in self?.choseDNS(index) }
        dnsRow.keywords = String(localized: "dns doh resolver encrypted privacy cloudflare google quad9",
                                 comment: "Words that find the Secure DNS setting with Find a setting in Settings. Add your language's words for them. Not shown.")
        watch(dnsAddress, action: #selector(dnsAddressChanged))
        mode.onChange = { [weak self] index in self?.choseMode(index) }
        kind.onChange = { [weak self] _ in self?.save() }
        for field in [host, port, bypass] { watch(field, action: #selector(serverChanged)) }
        for field in [username, password] { watch(field, action: #selector(signInChanged)) }
        // Two placeholders say the same; VoiceOver says which field it is.
        for (row, field) in [(serverRow, host), (usernameRow, username), (passwordRow, password), (bypassRow, bypass), (dnsAddressRow, dnsAddress)] {
            field.field.setAccessibilityLabel(row.titleText)
        }
        token = ProxySettings.changed.observe { [weak self] id in
            guard let self, id == self.profile else { return }
            self.follow()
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

    /// Shows a profile's setting. What's being typed is kept for the one it was typed for.
    func show(profile id: UUID) {
        if id != profile, fields.contains(where: { $0.field.currentEditor() != nil }) { group.window?.makeFirstResponder(nil) }
        profile = id
        shown = Kept.of(id)
        showChoices()
        for (field, text) in zip(fields, shown.texts) {
            field.stringValue = text
            field.isInvalid = false
        }
        refreshDetails()
    }

    private func showChoices() {
        mode.selectedIndex = ProxySetting.Mode.allCases.firstIndex(of: shown.proxy.mode) ?? 0
        kind.selectedIndex = [ProxyServer.Kind.http, .https, .socks5].firstIndex(of: shown.proxy.kind) ?? 0
        dns.selectedIndex = SecureDNSSetting.Mode.allCases.firstIndex(of: shown.dns.mode) ?? 0
    }

    /// The setting changed, maybe in another window's Settings: what's new shows here, except over what's being typed.
    private func follow() {
        let before = shown
        shown = Kept.of(profile)
        guard shown != before else { return refreshDetails() }
        showChoices()
        for (field, (text, old)) in zip(fields, zip(shown.texts, before.texts)) where text != old {
            if let editor = field.field.currentEditor() {
                if editor.string == old { editor.string = text }
            } else {
                field.stringValue = text
                field.isInvalid = false
            }
        }
        refreshDetails()
    }

    /// A Secure DNS choice as the menu names it; the services by their own names.
    static func title(of mode: SecureDNSSetting.Mode) -> String {
        switch mode {
        case .off: String(localized: "Off", comment: "A choice for Secure DNS in Settings › Network: addresses are looked up by the Mac's DNS settings.")
        case .cloudflare: "Cloudflare"
        case .google: "Google"
        case .quad9: "Quad9"
        case .custom: String(localized: "Custom", comment: "A choice for Secure DNS in Settings › Network: a DNS server whose https address you enter.")
        }
    }

    private func choseDNS(_ index: Int) {
        var setting = ProxySettings.secureDNS(for: profile)
        setting.mode = SecureDNSSetting.Mode.allCases[max(0, index)]
        keep(setting)
        refreshDetails()
        // Custom with no address yet: straight into the field to type one.
        if setting.mode == .custom, setting.resolver == nil {
            DispatchQueue.main.async { [weak self] in self?.dnsAddress.window?.makeFirstResponder(self?.dnsAddress.field) }
        }
    }

    /// An address Zigzag can't use is marked and not kept: Custom stays on the last good one.
    @objc private func dnsAddressChanged() {
        let typed = dnsAddress.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let valid = SecureDNSSetting.validURL(typed)
        dnsAddress.isInvalid = !typed.isEmpty && valid == nil
        if !dnsAddress.isInvalid {
            var setting = ProxySettings.secureDNS(for: profile)
            setting.custom = valid?.absoluteString ?? ""
            keep(setting)
        }
        refreshDetails()
    }

    private func keep(_ setting: SecureDNSSetting) {
        shown.dns = setting
        ProxySettings.setSecureDNS(setting, for: profile)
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
        shown.signIn = ProxySignIns.signIn(for: profile)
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
        shown.proxy = setting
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
        let unusable = ProxyRules.unusable(setting.bypass)
        bypass.isInvalid = !unusable.isEmpty
        let bypassDetail = unusable.isEmpty ? Self.bypassDetail
            : String(localized: "Not used: \(ListFormatter.localizedString(byJoining: unusable)). Only single addresses and names work here, like 192.168.1.1 or *.example.com.",
                     comment: "Under “Don’t use the proxy for” in Settings › Network when some of what was entered can't be used. The placeholder is those entries, like 192.168.0.0/16 and 10.*.")
        let custom = ProxySettings.secureDNS(for: profile).mode == .custom
        if dnsAddressRow.isAvailable != custom {
            dnsAddressRow.isAvailable = custom
            changed = true
        }
        let dnsDetail = secureDNSDetail()
        let dnsAddressDetail = dnsAddress.isInvalid
            ? String(localized: "Enter an https address, like https://dns.example/dns-query.", comment: "Under DNS server in Settings › Network when the address can't be used.")
            : ""
        if modeRow.detailText != modeDetail || serverRow.detailText != serverDetail || bypassRow.detailText != bypassDetail || dnsRow.detailText != dnsDetail
            || dnsAddressRow.detailText != dnsAddressDetail { changed = true }
        modeRow.detailText = modeDetail
        serverRow.detailText = serverDetail
        bypassRow.detailText = bypassDetail
        dnsRow.detailText = dnsDetail
        dnsAddressRow.detailText = dnsAddressDetail
        if changed { onLayoutChange?() }
    }

    /// The line under Secure DNS: what looks addresses up, and why when it isn't the server chosen.
    private func secureDNSDetail() -> String {
        let setting = ProxySettings.secureDNS(for: profile)
        switch ProfileProxy.secureDNSState(of: profile) {
        case .off:
            return String(localized: "Pages look up addresses with your Mac’s DNS settings.", comment: "Explanation under Secure DNS in Settings › Network with Off chosen.")
        case .noAddress:
            return String(localized: "Until an address is entered, Secure DNS is off.", comment: "Under Secure DNS in Settings › Network with Custom chosen and no address entered yet.")
        case .inUse:
            let name = setting.mode == .custom ? (setting.resolver?.url.host() ?? "") : Self.title(of: setting.mode)
            return String(localized: "Pages and Zigzag’s own requests look up addresses with \(name), encrypted. If it can’t be reached, pages don’t load.",
                          comment: "Explanation under Secure DNS in Settings › Network while it's in use. The placeholder is the DNS service, like Cloudflare, or a server's name.")
        case .macProxy:
            return String(localized: "Your Mac’s proxy looks up addresses, so Secure DNS doesn’t apply. Choose Direct to use it.",
                          comment: "Under Secure DNS in Settings › Network when Proxy is System and the Mac's settings name a proxy.")
        case .manualProxy:
            return String(localized: "The proxy server looks up addresses, so Secure DNS doesn’t apply.", comment: "Under Secure DNS in Settings › Network when Proxy is Manual.")
        case .extensionProxy(let name):
            return String(localized: "\(name)’s proxy looks up addresses, so Secure DNS doesn’t apply.",
                          comment: "Under Secure DNS in Settings › Network while an extension sets the proxy. The placeholder is the extension's name, like FoxyProxy.")
        }
    }

    #if DEBUG
    var debugMode: SlidingSwitch { mode }
    var debugDNS: DropdownButton { dns }
    var debugDNSAddress: FilledField { dnsAddress }
    func debugChooseDNS(_ mode: SecureDNSSetting.Mode) { choseDNS(SecureDNSSetting.Mode.allCases.firstIndex(of: mode) ?? 0) }
    func debugCommitDNSAddress() { dnsAddressChanged() }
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
