import AppKit

/// The compact panel that says a debug recording is running. It floats over every app, Space and full-screen window,
/// never becomes key or main, and doesn't hide when Zigzag loses focus. Its countdown is on the main thread and reads
/// the recorder's monotonic deadline; it isn't a trace event, so drawing the HUD never touches the capture path.
@MainActor
final class DebugRecordingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect = .zero) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // ⌘H hides Zigzag's windows, not the way to stop a recording that is still running.
        canHide = false
        isExcludedFromWindowsMenu = true
        worksWhenModal = true
        setSeeThrough(shadow: false)
    }
}

/// The recording and its privacy reminder share a column. Stop stays beside both lines.
@MainActor
final class DebugRecordingHUDView: FloatingPanelView {
    let iconView = NSImageView()
    let titleLabel: Label
    let countdownLabel: Label
    let privacyLabel: Label
    let stopButton: PillButton
    var onStop: (() -> Void)?

    static let horizontalPadding = Tokens.Space.x4
    static let verticalPadding = Tokens.Space.x3
    static let iconSide = Tokens.Space.x3
    static let itemGap = Tokens.Space.x2
    static let rowGap = Tokens.Space.x1
    private static let buttonGap = Tokens.Space.x4
    static let minimumWidth: CGFloat = 280

    override init(frame: NSRect) {
        titleLabel = Label(String(localized: "Recording Zigzag diagnostics",
                                  comment: "HUD title while a 10-second debug recording runs."),
                           font: Tokens.Font.body(.semibold), color: Tokens.Color.textPrimary)
        countdownLabel = Label(Self.countdownText(for: DebugRecording.defaultDuration),
                               font: Tokens.Font.code(Tokens.TypeSize.label, weight: .medium), color: Tokens.Color.textSecondary)
        privacyLabel = Label(String(localized: "Don't enter passwords or sensitive data.",
                                    comment: "HUD privacy warning while a debug recording runs."),
                             font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
        stopButton = PillButton(title: String(localized: "Stop", comment: "HUD button that stops a debug recording early."),
                                style: .plain)
        super.init(frame: frame)
        showsDesktop = true
        iconView.image = Tokens.Symbol.image("circle.fill", size: Tokens.TypeSize.small)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.setAccessibilityElement(false)
        iconView.contentTintColor = Tokens.Color.destructive
        countdownLabel.alignment = .right
        countdownLabel.setAccessibilityLabel(String(localized: "Time remaining", comment: "VoiceOver label of the debug recording countdown."))
        stopButton.onClick = { [weak self] _ in self?.onStop?() }
        [iconView, titleLabel, countdownLabel, privacyLabel, stopButton].forEach(addSubview)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Debug recording", comment: "VoiceOver name of the debug recording HUD."))
        onLayout = { [weak self] in self?.layoutContent() }
        updateCountdown(remaining: DebugRecording.defaultDuration)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The countdown formatter, kept stable across locales and with digits that don't jitter while counting down:
    /// a ceiling clock so the HUD starts at 0:10 and only shows 0:00 when the deadline has arrived.
    nonisolated static func countdownText(for remaining: TimeInterval) -> String {
        let totalSeconds = Int(ceil(max(0, remaining)))
        return String(format: "%d:%02d", locale: Locale(identifier: "en_US_POSIX"),
                      totalSeconds / 60, totalSeconds % 60)
    }

    func updateCountdown(remaining: TimeInterval) {
        let text = Self.countdownText(for: remaining)
        if countdownLabel.stringValue != text {
            countdownLabel.stringValue = text
            countdownLabel.setAccessibilityValue(text)
            needsLayout = true
        }
    }

    var rowHeight: CGFloat { max(Self.iconSide, titleLabel.lineHeight, countdownLabel.lineHeight) }

    var naturalWidth: CGFloat {
        let heading = Self.iconSide + Self.itemGap + titleLabel.inkWidth + Self.itemGap + countdownLabel.inkWidth
        let text = max(heading, privacyLabel.inkWidth)
        return ceil(Self.horizontalPadding * 2 + text + Self.buttonGap + stopButton.fittingWidth)
    }

    /// Fits inside `maxWidth`. The top row never loses Stop or the countdown; the title and privacy line truncate when
    /// a long localization needs more room than the display offers.
    func fittingSize(maxWidth: CGFloat) -> NSSize {
        let width = min(max(naturalWidth, Self.minimumWidth), max(1, maxWidth))
        let height = Self.verticalPadding * 2 + rowHeight + Self.rowGap + privacyLabel.lineHeight
        return NSSize(width: ceil(width), height: ceil(height))
    }

    private func layoutContent() {
        let inset = Self.horizontalPadding
        let top = Self.verticalPadding
        let row = rowHeight
        let stopWidth = min(stopButton.fittingWidth, max(0, bounds.width - inset * 2))
        let stopX = max(inset, bounds.width - inset - stopWidth)
        stopButton.frame = NSRect(x: stopX, y: round(bounds.midY - Tokens.Page.controlHeight / 2),
                                  width: stopWidth, height: Tokens.Page.controlHeight)

        let textEnd = stopX - Self.buttonGap
        let countdownX = textEnd - countdownLabel.inkWidth
        let titleX = inset + Self.iconSide + Self.itemGap
        iconView.frame = NSRect(x: inset, y: round(top + (row - Self.iconSide) / 2),
                                width: Self.iconSide, height: Self.iconSide)
        titleLabel.frame = NSRect(x: titleX - Label.inset, y: top + titleLabel.centeredY(in: row),
                                  width: max(0, countdownX - Self.itemGap - titleX + Label.inset * 2), height: titleLabel.lineHeight)
        countdownLabel.frame = NSRect(x: countdownX - Label.inset, y: top + countdownLabel.centeredY(in: row),
                                      width: countdownLabel.inkWidth + Label.inset * 2, height: countdownLabel.lineHeight)
        privacyLabel.frame = NSRect(x: inset - Label.inset, y: top + row + Self.rowGap,
                                    width: max(0, textEnd - inset + Label.inset * 2), height: privacyLabel.lineHeight)
    }
}

/// Owns one HUD panel per display while a recording runs. Rebuilds/refreshes the set when displays, Spaces or
/// full-screen windows change, so the HUD stays visible everywhere without ever taking focus.
@MainActor
final class DebugRecordingHUD {
    /// One display to cover: its identity for keeping a panel per screen and the frame the HUD may sit in. Split out
    /// from `NSScreen` so tests can drive multiple displays deterministically.
    struct Display: Equatable {
        let id: UInt32
        let visibleFrame: NSRect
    }

    static let shared = DebugRecordingHUD()
    nonisolated static let margin: CGFloat = 12

    /// Panels by screen number, exposed to tests and diagnostics; empty when no recording is running.
    private(set) var panels: [UInt32: DebugRecordingHUDPanel] = [:]
    private let recording: DebugRecording
    private let timerInterval: TimeInterval
    private var timer: Timer?
    private var isPresented = false
    private var screenObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    init(recording: DebugRecording = .shared, timerInterval: TimeInterval = 0.1) {
        self.recording = recording
        self.timerInterval = timerInterval
    }

    var isShown: Bool { isPresented }

    func show() {
        guard !isPresented else {
            refresh()
            return
        }
        isPresented = true
        installObservers()
        startTimer()
        sync(displays: Self.displays(from: NSScreen.screens))
        updateCountdown()
        Announcement.post(String(localized: "Debug recording started. \(Int(DebugRecording.defaultDuration)) seconds.",
                                comment: "VoiceOver announcement when a debug recording starts."), priority: .high)
    }

    /// The next recording may have started while the previous file was saving.
    func recordingFinished() {
        if !recording.isRecording { hide() }
    }

    func hide() {
        guard isPresented || timer != nil || !panels.isEmpty else { return }
        isPresented = false
        stopTimer()
        removeObservers()
        for panel in panels.values {
            panel.orderOut(nil)
            panel.close()
        }
        panels.removeAll()
    }

    var countdownText: String? {
        panels.values.first?.contentView.flatMap { ($0 as? DebugRecordingHUDView)?.countdownLabel.stringValue }
    }

    func updateCountdown() {
        guard isPresented else { return }
        // The write can outlast capture. Stop is no longer actionable during that interval.
        guard recording.isRecording else { hide(); return }
        let remaining = recording.remaining()
        for panel in panels.values {
            (panel.contentView as? DebugRecordingHUDView)?.updateCountdown(remaining: remaining)
        }
    }

    /// Keeps one panel for every display and removes panels for displays that went away. Calls `orderFrontRegardless`
    /// rather than making a window key or activating Zigzag.
    func sync(displays: [Display]) {
        guard isPresented else { return }
        var live = Set<UInt32>()
        for display in displays {
            live.insert(display.id)
            let panel = panels[display.id] ?? makePanel()
            panels[display.id] = panel
            let view = panel.contentView as? DebugRecordingHUDView
            let maxWidth = max(1, display.visibleFrame.width - Self.margin * 2)
            let size = view?.fittingSize(maxWidth: maxWidth) ?? NSSize(width: DebugRecordingHUDView.minimumWidth, height: 76)
            panel.setFrame(Self.panelFrame(in: display.visibleFrame, size: size), display: true)
            view?.updateCountdown(remaining: recording.remaining())
            panel.orderFrontRegardless()
        }
        for (id, panel) in panels where !live.contains(id) {
            panel.orderOut(nil)
            panel.close()
            panels.removeValue(forKey: id)
        }
    }

    private func makePanel() -> DebugRecordingHUDPanel {
        let panel = DebugRecordingHUDPanel()
        let view = DebugRecordingHUDView()
        view.onStop = { [weak self] in self?.recording.stop() }
        panel.contentView = view
        panel.setAccessibilityTitle(String(localized: "Debug recording", comment: "VoiceOver name of the debug recording HUD."))
        return panel
    }

    private func refresh() {
        guard isPresented else { return }
        sync(displays: Self.displays(from: NSScreen.screens))
        updateCountdown()
    }

    private func startTimer() {
        let timer = Timer(timeInterval: max(0.02, timerInterval), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateCountdown() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func installObservers() {
        let center = NotificationCenter.default
        screenObservers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                   object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            screenObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                         object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
    }

    private func removeObservers() {
        screenObservers.forEach(NotificationCenter.default.removeObserver)
        screenObservers.removeAll()
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers.removeAll()
    }

    /// Maps real screens to the panel addresses, falling back to their index only if AppKit doesn't report a number.
    nonisolated static func displays(from screens: [NSScreen]) -> [Display] {
        screens.enumerated().map { index, screen in
            let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            return Display(id: number ?? UInt32(index), visibleFrame: screen.visibleFrame)
        }
    }

    /// Top center of a display's usable area, kept wholly inside it even if the HUD is wider or taller than expected.
    nonisolated static func panelFrame(in visibleFrame: NSRect, size: NSSize, margin: CGFloat = margin) -> NSRect {
        let width = min(size.width, max(0, visibleFrame.width))
        let height = min(size.height, max(0, visibleFrame.height))
        let x = min(max(visibleFrame.midX - width / 2, visibleFrame.minX),
                    max(visibleFrame.minX, visibleFrame.maxX - width))
        let y = min(max(visibleFrame.maxY - margin - height, visibleFrame.minY),
                    max(visibleFrame.minY, visibleFrame.maxY - height))
        return NSRect(x: round(x), y: round(y), width: width, height: height)
    }
}
