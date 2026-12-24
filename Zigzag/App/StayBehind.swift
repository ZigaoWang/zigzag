#if DEBUG
import AppKit

/// Debug builds that stay behind (`ZigzagApplication.staysBehind`): while Zigzag isn't the app in front, no window of
/// it comes over the app you're in, and the test host's windows are never seen at all.
@MainActor
enum StayBehind {
    static func start() {
        guard ZigzagApplication.staysBehind else { return }
        if AppDelegate.isHostingTests {
            keepWindowsClear()
            keepPictureInPictureOff()
        }
        orderFrontUnderTheFrontApp()
    }

    /// Times the test host asked the system for Picture in Picture, which it never shows (`keepPictureInPictureOff`).
    private(set) static var pictureInPictureAsked = 0

    /// The system's Picture in Picture window is drawn by another process, out of reach of `keepWindowsClear`: the
    /// test host never asks for it, whatever a page or test does.
    private static func keepPictureInPictureOff() {
        _ = Bundle(path: "/System/Library/PrivateFrameworks/PIP.framework")?.load()
        guard let controller = NSClassFromString("PIPViewController") else { return }
        let plain: @convention(block) (AnyObject, AnyObject?) -> Void = { _, _ in
            MainActor.assumeIsolated { pictureInPictureAsked += 1 }
        }
        let withHandler: @convention(block) (AnyObject, AnyObject?, AnyObject?) -> Void = { _, _, _ in
            MainActor.assumeIsolated { pictureInPictureAsked += 1 }
        }
        for (name, block) in [("presentViewControllerAsPictureInPicture:", plain as Any),
                              ("presentViewControllerAsPictureInPicture:completionHandler:", withHandler as Any)] {
            guard let method = class_getInstanceMethod(controller, NSSelectorFromString(name)) else { continue }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
    }

    /// Orders a window in, clear (`keepWindowsClear`).
    private static var orderingIn: ((NSWindow, () -> Void) -> Void)?

    /// The windows being ordered in. A deferred window (`defer: true`) gets its window on the window server as it's
    /// first ordered in, at the strength `alphaValue` answers: for these, clear.
    nonisolated(unsafe) private static var ordering: [ObjectIdentifier: Int] = [:]

    /// The window the test host last made key, which it can't be while it stays behind; nil once that window goes.
    private(set) static weak var madeKey: NSWindow?

    private typealias Plain = @convention(c) (NSWindow, Selector) -> Void
    private typealias Order = @convention(c) (NSWindow, Selector, NSWindow.OrderingMode, Int) -> Void
    private typealias AddChild = @convention(c) (NSWindow, Selector, NSWindow, NSWindow.OrderingMode) -> Void
    private typealias SetAlpha = @convention(c) (NSWindow, Selector, CGFloat) -> Void
    private typealias Sender = @convention(c) (NSWindow, Selector, Any?) -> Void
    private typealias SetBehavior = @convention(c) (NSWindow, Selector, NSWindow.AnimationBehavior) -> Void

    private static func replace(_ selector: Selector, with block: Any) -> IMP? {
        guard let method = class_getInstanceMethod(NSWindow.self, selector) else { return nil }
        let original = method_getImplementation(method)
        method_setImplementation(method, imp_implementationWithBlock(block))
        return original
    }

    /// Hears each window asked over the app in front (`orderFrontRegardless`), where it never goes while Zigzag stays
    /// behind; tests set it.
    static var onOrderFrontRegardless: ((NSWindow) -> Void)?

    /// `orderFrontRegardless` puts a window over another app's: while Zigzag isn't in front, it's `orderFront`, which
    /// keeps it under that app's front window.
    private static func orderFrontUnderTheFrontApp() {
        let selector = #selector(NSWindow.orderFrontRegardless)
        nonisolated(unsafe) var original: Plain?
        let block: @convention(block) (NSWindow) -> Void = { window in
            MainActor.assumeIsolated {
                onOrderFrontRegardless?(window)
                guard let orderingIn else {
                    if NSApp.isActive { original?(window, selector) } else { window.orderFront(nil) }
                    return
                }
                orderingIn(window) {
                    if NSApp.isActive { original?(window, selector) } else { window.orderFront(nil) }
                }
            }
        }
        original = replace(selector, with: block).map { unsafeBitCast($0, to: Plain.self) }
    }

    nonisolated(unsafe) private static var alphaKey: UInt8 = 0

    /// Test windows may show on screen only when asked for (`ZZ_SHOW_TEST_WINDOWS=1`): otherwise `reveal` does nothing.
    nonisolated static let showsWindows = ProcessInfo.processInfo.environment["ZZ_SHOW_TEST_WINDOWS"] == "1"

    /// Shows a test host's window on screen for real, at its own strength, until it's next ordered in: for a test that
    /// has to see what the window server composites (glass), with only its own windows (`SpaceSwipeShots`). Only with
    /// `showsWindows`.
    private(set) static var reveal: (NSWindow) -> Void = { _ in }

    /// The test host's windows are wholly clear on screen, wherever a test puts them, so the window server still counts
    /// them as seen (WebKit, occlusion) while no one can. `alphaValue` keeps answering what the app set.
    private static func keepWindowsClear() {
        let setter = #selector(setter: NSWindow.alphaValue), getter = #selector(getter: NSWindow.alphaValue)
        let order = #selector(NSWindow.order(_:relativeTo:)), addChild = #selector(NSWindow.addChildWindow(_:ordered:))
        let makeKey = #selector(NSWindow.makeKey)
        nonisolated(unsafe) var realSet: SetAlpha?, realOrder: Order?, realAddChild: AddChild?, realMakeKey: Plain?
        func clear(_ window: NSWindow) {
            window.animationBehavior = .none
            realSet?(window, setter, 0)
        }
        func orderIn(_ window: NSWindow, _ body: () -> Void) {
            let id = ObjectIdentifier(window)
            clear(window)
            ordering[id, default: 0] += 1
            body()
            ordering[id] = ordering[id].flatMap { $0 > 1 ? $0 - 1 : nil }
            clear(window)
        }
        let setBlock: @convention(block) (NSWindow, CGFloat) -> Void = { window, alpha in
            objc_setAssociatedObject(window, &alphaKey, NSNumber(value: Double(alpha)), .OBJC_ASSOCIATION_RETAIN)
            realSet?(window, setter, 0)
        }
        let getBlock: @convention(block) (NSWindow) -> CGFloat = { window in
            if ordering[ObjectIdentifier(window)] != nil { return 0 }
            return (objc_getAssociatedObject(window, &alphaKey) as? NSNumber).map { CGFloat($0.doubleValue) } ?? 1
        }
        let orderBlock: @convention(block) (NSWindow, NSWindow.OrderingMode, Int) -> Void = { window, place, other in
            MainActor.assumeIsolated {
                if place == .out {
                    if madeKey === window { madeKey = nil }
                    realOrder?(window, order, place, other)
                } else {
                    orderIn(window) { realOrder?(window, order, place, other) }
                }
            }
        }
        let addChildBlock: @convention(block) (NSWindow, NSWindow, NSWindow.OrderingMode) -> Void = { window, child, place in
            MainActor.assumeIsolated { orderIn(child) { realAddChild?(window, addChild, child, place) } }
        }
        let makeKeyBlock: @convention(block) (NSWindow) -> Void = { window in
            MainActor.assumeIsolated { madeKey = window }
            realMakeKey?(window, makeKey)
        }
        orderingIn = orderIn
        if showsWindows { reveal = { window in realSet?(window, setter, window.alphaValue) } }
        realSet = replace(setter, with: setBlock).map { unsafeBitCast($0, to: SetAlpha.self) }
        _ = replace(getter, with: getBlock)
        realOrder = replace(order, with: orderBlock).map { unsafeBitCast($0, to: Order.self) }
        realAddChild = replace(addChild, with: addChildBlock).map { unsafeBitCast($0, to: AddChild.self) }
        realMakeKey = replace(makeKey, with: makeKeyBlock).map { unsafeBitCast($0, to: Plain.self) }
        // AppKit orders some windows in without `order(_:relativeTo:)`.
        for selector in [#selector(NSWindow.orderFront(_:)), #selector(NSWindow.orderBack(_:)), #selector(NSWindow.makeKeyAndOrderFront(_:))] {
            nonisolated(unsafe) var original: Sender?
            let block: @convention(block) (NSWindow, Any?) -> Void = { window, sender in
                MainActor.assumeIsolated { orderIn(window) { original?(window, selector, sender) } }
            }
            original = replace(selector, with: block).map { unsafeBitCast($0, to: Sender.self) }
        }
        // A window's open and close animations show it at full strength on the window server: never animated.
        let animation = #selector(setter: NSWindow.animationBehavior)
        nonisolated(unsafe) var realAnimation: SetBehavior?
        let animationBlock: @convention(block) (NSWindow, NSWindow.AnimationBehavior) -> Void = { window, _ in
            realAnimation?(window, animation, .none)
        }
        realAnimation = replace(animation, with: animationBlock).map { unsafeBitCast($0, to: SetBehavior.self) }
        // Cleared as soon as it has content, and before closing: AppKit can show a window it never ordered in on close.
        for selector in [#selector(setter: NSWindow.contentView), #selector(NSWindow.close)] {
            let takesValue = selector != #selector(NSWindow.close)
            nonisolated(unsafe) var original: IMP?
            if takesValue {
                let block: @convention(block) (NSWindow, Any?) -> Void = { window, value in
                    MainActor.assumeIsolated { realSet?(window, setter, 0) }
                    original.map { unsafeBitCast($0, to: Sender.self) }?(window, selector, value)
                }
                original = replace(selector, with: block)
            } else {
                let block: @convention(block) (NSWindow) -> Void = { window in
                    MainActor.assumeIsolated { realSet?(window, setter, 0) }
                    original.map { unsafeBitCast($0, to: Plain.self) }?(window, selector)
                }
                original = replace(selector, with: block)
            }
        }
    }
}
#endif
