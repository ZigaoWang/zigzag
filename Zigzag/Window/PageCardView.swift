import AppKit
import WebKit

/// The web page as a card: rounded, lifted by a hairline and a whisper of shadow, inset from the window or, borderless,
/// meeting its edges.
final class PageCardView: NSView {
    // A departing pane can stay visible during the crossfade, but the next click
    // belongs to the controls that have taken its place.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if (superview as? BrowserRootView)?.isLeaving(self) == true { return nil }
        return super.hitTest(point)
    }

    /// The card's face: its rounded shape, its edge and its ground, the page's own color (`ground`). It follows
    /// the card's frame, gliding with it when that's animated (the sidebar coming or going), while the page on it
    /// takes its new size at once, as a website should be laid out only once. So the card narrows and widens in one
    /// piece: the room the page has yet to reach, or has just given up, is the card's own ground, never a hole onto
    /// the window's frame.
    private let surface = FlippedView()
    /// The page's place on the surface: at its final size from the moment the card starts to move.
    private let clip = NSView()
    /// A strict section crop's clipped box inside `clip`, hidden for a whole-page card.
    private let sectionClip = NSView()
    /// The strict crop of an Open Section Mini, or nil when the whole page fills the card.
    private(set) var sectionCrop: MiniSectionCrop?
    /// The fixed CSS layout box an Open Section Mini's page is laid out at, whatever the card's size. Non-nil while
    /// the card is showing a section (before the first crop has been measured too).
    private(set) var sectionLayoutSize: CGSize?
    /// The render scale the fixed layout box is painted at before the first crop is measured, so the holder already
    /// has its final capped frame size rather than jumping from scale 1 when the crop arrives.
    private(set) var sectionLayoutScale: CGFloat = 1
    /// Whether the card is showing a section rather than the whole page.
    private var isSection: Bool { sectionLayoutSize != nil || sectionCrop != nil }
    private let edge = CALayer()
    private(set) weak var webView: WKWebView?
    /// The shown page's holder (`Tab.pageHolder`), borrowed while the card shows it.
    private weak var holder: PageHolder? { didSet { if holder !== oldValue { oldValue?.coveredTop = 0; holder?.coveredTop = coveredTop } } }
    /// How far down from the page's top the window's chrome covers it, for what sits in its top corner.
    var coveredTop: CGFloat = 0 { didSet { if coveredTop != oldValue { holder?.coveredTop = coveredTop } } }
    /// In split view, the pane you're working in: its toolbar is at full strength, the other's dims. An outline
    /// would run along the window's own edges where a pane meets them.
    var isFocusedPane = false { didSet { refreshColors() } }
    /// In split view, a pane you're not working in.
    var isUnfocusedPane = false { didSet { refreshColors() } }
    /// In split view each pane gets its own small toolbar.
    let header = PaneHeaderView()
    var showsHeader = false { didSet { if !liftsHeader { header.isHidden = !showsHeader }; needsLayout = true } }
    /// Lent to the bar above the page (`BrowserRootView`): the header sits in the bar's row instead, and the page starts
    /// at the card's top. Given back, it's on the card again.
    var liftsHeader = false {
        didSet {
            guard liftsHeader != oldValue else { return }
            if !liftsHeader {
                header.isInBar = false
                header.isOnCard = false
                header.addressCenter = nil
                header.alphaValue = shownStripAlpha
                clip.addSubview(header)
                header.isHidden = !showsHeader
            }
            needsLayout = true
        }
    }
    /// The header's strength: dimmed on the pane you're not in.
    var headerAlpha: CGFloat { isUnfocusedPane ? Tokens.Color.unfocusedPaneAlpha : 1 }
    /// Whether the header takes the top of the card.
    private var headerOnCard: Bool { showsHeader && !liftsHeader }
    /// Settings has the strips away (`PaneStrips.shown` off, #659): the page runs up to the card's top and the strip
    /// comes over it, on a backing of its own, only while the pointer is at that top (or a finger taps there).
    var stripFloats = false {
        didSet {
            guard stripFloats != oldValue else { return }
            stripRevealed = false
            stripHide?.cancel()
            updateTrackingAreas()
            placeStrip()
            // Settings goes under a strip that comes over it, and back.
            if let document, document is SettingsView, let holder { seat(document, over: holder) }
            needsLayout = true
        }
    }
    /// The floating strip is over the page now.
    private(set) var stripRevealed = false
    /// While true the floating strip stays (its address being edited, its Site Controls or a menu from it open).
    var holdsStrip: (() -> Bool)?
    private var stripHide: DispatchWorkItem?
    private var stripZone: NSTrackingArea?
    private let stripBacking = ColorView()
    // WebKit's rubber-band color can differ from the card. Extend only the paint under
    // the moving bar, leaving the web view and its scroll position alone (#1059).
    private let pulledBand = BarGround()
    var bandPull: CGFloat = 0 {
        didSet { if bandPull != oldValue { placePulledBand() } }
    }

    private func placePulledBand() {
        let top = max(0, bounds.height - contentTop)
        let height = band > 0 && pageMeetsBand ? min(top, bandPull) : 0
        pulledBand.isHidden = height <= 0
        guard height > 0 else { return }
        Tokens.Motion.withoutAnimation {
            pulledBand.frame = NSRect(x: 0, y: top - height, width: bounds.width, height: height)
        }
    }

    private var stripTouch: TouchWatch?
    /// Whether the strip floats over the page rather than taking its own room at the card's top.
    private var floatsStrip: Bool { stripFloats && headerOnCard }
    /// How far Autohide has slid this pane's strip up out of its card; the page starts that much higher.
    var headerOffset: CGFloat = 0 { didSet { if headerOffset != oldValue { needsLayout = true } } }
    /// The part of the strip that's still on the card, as it slides out.
    private var shownHeaderOffset: CGFloat { min(max(headerOffset, 0), PaneHeaderView.height) }
    /// The card's top under the bar, in the page's ground, so the bar and page read as one card.
    var band: CGFloat = 0 { didSet { if band != oldValue { needsLayout = true } } }

    /// A regular page slides within its band. A developer viewport sits in the middle of
    /// its room, so use its actual top in the window's flipped layout.
    var pageTopForBar: CGFloat {
        guard pageSize != nil, let holder, holder.superview === clip else { return band }
        return frame.maxY - holder.frame.maxY
    }

    /// Predict the same placement as `place(_:in:)` before WebKit gets the larger viewport.
    func pageRise(forRoomChange change: CGFloat) -> CGFloat {
        guard change != 0, let pageSize, let holder, holder.superview === clip else { return change }
        let content = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - contentTop + change)
        let next = Self.pageRect(content: underFileHeader(content), size: pageSize, docked: holder.dockedRoom, scales: Self.canScale(webView))
        return next.maxY - holder.frame.maxY
    }

    /// The page is already at its final size. Slide only the part of its movement that the scroll didn't absorb.
    func slidePage(fromTop was: CGFloat, with curve: Tokens.Motion.Curve, kept: CGFloat = 0) {
        let top = pageTopForBar
        guard top != was else { return }
        let place = clip.frame
        Tokens.Motion.withoutAnimation { clip.frame.origin.y -= top - was + kept }
        Tokens.Motion.glide(clip, to: place, duration: curve.duration, timing: curve.timing)
    }
    #if DEBUG
    /// The card's own ground layer, for the bar's surface tests.
    var debugSurface: NSView { surface }
    #endif
    /// The page's own color (`Tab.pageColor`), for the card's ground and what lies on it. None for a page at a
    /// size of its own or a section: they stand on plain ground, so their edges show.
    var pageColor: NSColor? { pageSize == nil && !isSection && !showsSurface ? (webView as? BrowserWebView)?.owner?.pageColor : nil }
    /// The page isn't shown yet, or is Zigzag's error page: the card's own ground is in its place (`Tab.showsSpaceSurface`).
    var showsSurface: Bool { isEmptyPane || pageSize == nil && !isSection && (webView as? BrowserWebView)?.owner?.showsSpaceSurface == true }
    /// New Split View's pane with no page yet: the ground a page not shown yet has.
    var isEmptyPane = false { didSet { if isEmptyPane != oldValue { refreshGround() } } }
    /// The page's colour, unless clear: a card cannot be a hole for the page behind it.
    private var solidPageColor: NSColor? {
        guard let pageColor, pageColor.alphaComponent > 0.01 else { return nil }
        return pageColor
    }
    /// The card's ground: a section's neutral card ground (never a page color that could read as bars), the page's
    /// own colour, a PDF's backdrop, or the plain card; the space's while nothing of a page shows, none while it shows
    /// the frame.
    private var ground: NSColor {
        if showsFrame { return .clear }
        if showsSurface { return surfaceGround }
        if isSection { return Tokens.Color.cardBackground }
        return solidPageColor ?? (pageSize != nil ? Tokens.Color.pdfBackdrop : Tokens.Color.cardBackground)
    }
    /// Empty, with no ground of its own (`EmptyPage.showsFrame`): the window's frame shows through it, the same glass or
    /// color as the sidebar, with no edge or shadow, so the two read as one surface.
    var showsFrame = false {
        didSet {
            guard showsFrame != oldValue else { return }
            refreshColors()
            refreshGround()
        }
    }
    /// The card's ground while nothing of a page shows (`showsSurface`), solid whatever the space's frame is: the space's
    /// (`LoadingCardView.ground`), or the plain card's in a window that wears none.
    var surfaceGround = Tokens.Color.cardBackground { didSet { if surfaceGround !== oldValue { refreshGround() } } }
    /// What the card says while its page has nothing to show; made the first time one is waited for.
    private var loadingCard: LoadingCardView?
    /// A hairline around a page at a size of its own, so its edges show on any backdrop, light page or dark.
    private let pageOutline = ColorView(color: Tokens.Color.cardEdge)
    /// The page's part of the card, in the superview's terms: under the band.
    var pageFrame: NSRect { NSRect(x: frame.minX, y: frame.minY + band, width: frame.width, height: max(0, frame.height - band)) }
    /// The page at a size of its own rather than filling the card: in the middle of its room, the card's plain
    /// ground around it. What's docked beside the page (the Web Inspector) is beside it, not in it:
    /// the page keeps its size. What covers the page (a PDF, Settings, Reader) fills the room as ever.
    var pageSize: CGSize? {
        didSet {
            guard pageSize != oldValue else { return }
            needsLayout = true
            refreshGround()
        }
    }

    /// Where the page's holder goes in the page's room. No size: all of it. A size: that, plus the room what's
    /// docked beside the page takes, in the middle of the room both ways. A page larger than its room is shown
    /// smaller, whole (`pageFit`); without the view scale to do that, it's cut to the room.
    static func pageRect(content: NSRect, size: CGSize?, docked: NSSize, scales: Bool = false) -> NSRect {
        pageFit(content: content, size: size, docked: docked, scales: scales).frame
    }

    /// The holder's place for a page of `size` in `content`, and the scale the page is shown at: 1 where it fits.
    /// Larger than the room, it's laid out at its own size and shown smaller to fit, as a responsive view in Chrome
    /// or Polypane does, so a desktop width can be checked in a laptop's window. What's docked beside it (the Web
    /// Inspector) keeps its own size beside the page.
    static func pageFit(content: NSRect, size: CGSize?, docked: NSSize, scales: Bool) -> (frame: NSRect, scale: CGFloat) {
        guard let size, size.width > 0, size.height > 0 else { return (content, 1) }
        let room = NSSize(width: max(0, content.width - docked.width), height: max(0, content.height - docked.height))
        let scale = scales ? max(minimumScale, min(1, room.width / size.width, room.height / size.height)) : 1
        let page = NSSize(width: scale < 1 ? round(size.width * scale) : size.width, height: scale < 1 ? round(size.height * scale) : size.height)
        let width = min(content.width, page.width + docked.width), height = min(content.height, page.height + docked.height)
        let frame = NSRect(x: content.minX + floor((content.width - width) / 2), y: content.minY + floor((content.height - height) / 2), width: width, height: height)
        // The scale the page's whole points come to, a hair under, so it's laid out at exactly its width: WebKit
        // divides in single precision and drops the fraction, and 1040 / (1040 / 1920) came out 1919.
        return (frame, scale < 1 ? page.width / (size.width + 0.25) : 1)
    }

    /// The smallest a page is shown at: a full HD width still reads in a small window.
    static let minimumScale: CGFloat = 0.25

    /// Whether WebKit can show a page larger than its room, fitted by its view scale
    /// (`WebKitPrivateAPI.canScale(_:)`); without it the page is cut to its room.
    static func canScale(_ webView: WKWebView?) -> Bool { WebKitPrivateAPI.canScale(webView) }

    /// The grips beside a page at a size of its own, to drag it to another (`PageSizeHandle`).
    private lazy var sizeHandles: [PageSizeHandle] = PageSizeHandle.Edge.allCases.map { edge in
        let handle = PageSizeHandle(edge: edge)
        handle.isHidden = true
        handle.current = { [weak self] in
            guard let self, let size = self.pageSize else { return nil }
            return (size, self.pageScale)
        }
        handle.onResize = { [weak self] size in self?.onResizePage?(size) }
        return handle
    }
    /// A grip was dragged: the size to give the page (the window's tab's choice, `BrowserWindowController`).
    var onResizePage: ((CGSize) -> Void)?

    /// The grips go beside the page while it has a size of its own and is shown as itself: not under Settings, a
    /// PDF or Reader, and not with the Web Inspector docked beside it, where they'd lie between the two.
    private func placeHandles(in content: NSRect) {
        let shows = pageSize != nil && onResizePage != nil && document == nil && overlay == nil
        guard shows, let holder, holder.superview === clip, holder.dockedRoom == .zero else {
            for handle in sizeHandles where !handle.isHidden { handle.isHidden = true }
            return
        }
        let frames = PageSizeHandle.frames(page: holder.frame, room: content, flipped: clip.isFlipped)
        for handle in sizeHandles {
            if handle.superview !== clip { clip.addSubview(handle, positioned: .above, relativeTo: holder) }
            if let frame = frames[handle.edge] {
                handle.frame = frame
                handle.isHidden = false
            } else {
                handle.isHidden = true
            }
        }
    }

    /// The scale the shown page is drawn at (`pageFit`), 1 at its own size.
    private(set) var pageScale: CGFloat = 1 { didSet { if pageScale != oldValue { onPageArea?(pageArea) } } }

    /// Gives a page the view scale, or takes it back to 1, only when it changes.
    private static func apply(scale: CGFloat, to webView: WKWebView?) {
        guard let webView else { return }
        WebKitPrivateAPI.setViewScale(scale, of: webView)
    }

    /// Places the shown page's holder for its size, the view scale with it, and says the page's area.
    private func place(_ holder: PageHolder, in content: NSRect) {
        // A page with a size of its own keeps it as the card changes; any other fills the card with it.
        holder.autoresizingMask = pageSize == nil ? [.width, .height] : []
        let fit = Self.pageFit(content: content, size: pageSize, docked: holder.dockedRoom, scales: Self.canScale(webView))
        holder.frame = fit.frame
        Self.apply(scale: fit.scale, to: webView)
        pageScale = fit.scale
        // The page's own area, as its styles see it: its size when shown smaller, else what the holder leaves it.
        let shown = NSSize(width: holder.frame.width - holder.dockedRoom.width, height: holder.frame.height - holder.dockedRoom.height)
        pageArea = fit.scale < 1 ? (pageSize ?? shown) : shown
    }

    /// The clip and the page holder's place inside it for a section crop: the clip fills the room exactly, and the
    /// holder is the capped web view frame for the layout's render scale, offset so the measured element's box fills
    /// the clip from its top left at the presentation scale. `pageZoom` × magnification equals the presentation scale,
    /// keeping the CSS layout viewport fixed while the frame never grows to the whole layout times the zoom.
    /// `crop` nil places the fixed layout box from the room's top-left at `renderScale` before the first measurement.
    /// Y is measured from the bottom in the holder's unflipped AppKit coordinates.
    static func sectionCropLayout(crop: MiniSectionCrop?, layoutSize: CGSize, renderScale: CGFloat = 1,
                                  in content: NSRect) -> (frame: NSRect, holder: NSRect) {
        let layout = CGSize(width: max(layoutSize.width, 1), height: max(layoutSize.height, 1))
        let render = max(crop?.renderScale ?? renderScale, 0.0001)
        let scale = max(crop?.scale ?? 1, 0.0001)
        let element = crop?.element ?? CGRect(origin: .zero, size: .zero)
        let size = MiniSection.renderedFrameSize(layout: layout, renderScale: render)
        let holder = NSRect(x: -element.minX * scale,
                            y: content.height - size.height + element.minY * scale,
                            width: size.width, height: size.height)
        return (content, holder)
    }

    /// Sets the fixed CSS layout box for a section and the render scale used before the first crop is measured, or
    /// nil when the whole page fills the card again. A non-nil size puts the holder in the section clip at once,
    /// before the first crop is measured, so the page is laid out only at the captured size.
    func setSectionLayout(_ size: CGSize?, renderScale: CGFloat = 1) {
        let layoutScale = size == nil ? 1 : max(renderScale, 0.0001)
        guard size != sectionLayoutSize || abs(layoutScale - sectionLayoutScale) > 0.0001 else { return }
        let wasSection = isSection
        sectionLayoutSize = size
        sectionLayoutScale = layoutScale
        if size == nil && sectionCrop == nil && wasSection {
            sectionClip.isHidden = true
            if let holder, holder.superview === sectionClip {
                holder.removeFromSuperview()
                holder.page?.autoresizingMask = [.width, .height]
                clip.addSubview(holder, positioned: .below, relativeTo: placeholder)
                holder.onDockedRoomChange = { [weak self] in self?.needsLayout = true }
            }
        } else if size != nil {
            sectionClip.isHidden = false
            if let holder, holder.superview === clip {
                holder.removeFromSuperview()
                sectionClip.addSubview(holder)
                holder.onDockedRoomChange = nil
            }
        }
        refreshGround()
        needsLayout = true
    }

    /// Shows only the picked element's box, or nil for the whole page. `layout()` places the clip and holder; the
    /// controller sets the fixed layout box and capped render scale (`pageZoom` × magnification = presentation scale)
    /// and measures the element before applying the crop.
    func setSectionCrop(_ crop: MiniSectionCrop?) {
        guard crop != sectionCrop else { return }
        sectionCrop = crop
        if crop == nil {
            if sectionLayoutSize == nil {
                sectionClip.isHidden = true
                if let holder, holder.superview === sectionClip {
                    holder.removeFromSuperview()
                    holder.page?.autoresizingMask = [.width, .height]
                    clip.addSubview(holder, positioned: .below, relativeTo: placeholder)
                    // As `show` sets it: a docked Web Inspector makes room for itself again.
                    holder.onDockedRoomChange = { [weak self] in self?.needsLayout = true }
                }
            } else {
                sectionClip.isHidden = false
            }
        } else {
            sectionClip.isHidden = false
            if let holder, holder.superview === clip {
                holder.removeFromSuperview()
                sectionClip.addSubview(holder)
            }
        }
        needsLayout = true
    }

    /// A section's page is unseen until its part is in place, so nothing else of the page, or the part elsewhere, shows.
    var sectionIsPlaced = true { didSet { sectionClip.alphaValue = sectionIsPlaced ? 1 : 0 } }

    /// The section as it was drawn, enlarged by this while its window is dragged: the page draws again once it ends.
    var sectionStretch: CGFloat = 1 { didSet { if sectionStretch != oldValue { stretchSection() } } }

    /// Enlarges from the clip's top left corner, where the section starts.
    private func stretchSection() {
        guard let layer = sectionClip.layer else { return }
        let k = sectionStretch, size = sectionClip.bounds.size, anchor = layer.anchorPoint
        Tokens.Motion.withoutAnimation {
            layer.sublayerTransform = k == 1 ? CATransform3DIdentity
                : CATransform3DTranslate(CATransform3DMakeScale(k, k, 1), (1 - k) / k * -anchor.x * size.width,
                                         (1 - k) / k * (1 - anchor.y) * size.height, 0)
        }
    }

    /// Places the page holder in the section clip: the clip fills the room, and the holder keeps the capped web view
    /// frame for the layout's render scale, offset inside it so the measured element box fills the clip exactly.
    private func placeSection(_ holder: PageHolder, layoutSize: CGSize, crop: MiniSectionCrop?, in content: NSRect) {
        if sectionClip.superview !== clip {
            clip.addSubview(sectionClip, positioned: .below, relativeTo: placeholder)
        }
        if holder.superview !== sectionClip {
            holder.removeFromSuperview()
            sectionClip.addSubview(holder)
        }
        sectionClip.isHidden = false
        holder.onDockedRoomChange = nil
        holder.autoresizingMask = []
        // The fixed-layout holder's page is sized explicitly by the section scale, never by AppKit's autoresizing
        // when the holder jumps from one zoom to another (which would leave conflicting trailing insets).
        holder.page?.autoresizingMask = []
        let layout = Self.sectionCropLayout(crop: crop, layoutSize: layoutSize,
                                            renderScale: sectionLayoutScale, in: content)
        sectionClip.frame = layout.frame
        holder.frame = layout.holder
        if sectionStretch != 1 { stretchSection() }
        if let page = holder.page, page.superview === holder, page.frame != holder.bounds {
            page.frame = holder.bounds
        }
        pageScale = 1
        pageArea = content.size
    }

    /// The hairline goes round the page's holder while the page has a size of its own, under it, and is hidden
    /// otherwise.
    private func placeOutline() {
        guard pageSize != nil, let holder, holder.superview === clip else {
            if !pageOutline.isHidden { pageOutline.isHidden = true }
            return
        }
        let line = Tokens.Metric.hairline
        if pageOutline.superview !== clip || clip.subviews.firstIndex(of: pageOutline).map({ $0 + 1 }) != clip.subviews.firstIndex(of: holder) {
            clip.addSubview(pageOutline, positioned: .below, relativeTo: holder)
        }
        pageOutline.frame = holder.frame.insetBy(dx: -line, dy: -line)
        pageOutline.isHidden = false
    }

    /// How far down the card the page starts: under the bar's band, a split pane's header and an AI app's strip.
    private var contentTop: CGFloat { Self.pageTop(band: band, strip: strip) + aiStripRoom }
    /// How far down a card its page starts, under its band and its strip.
    static func pageTop(band: CGFloat, strip: Strip?) -> CGFloat { band + stripRoom(strip) }
    /// What the split pane's header takes of the card's top.
    private var headerRoom: CGFloat { Self.stripRoom(strip) }
    /// A strip on its card: how far Autohide has slid it out, or away until the pointer brings it (`stripFloats`).
    struct Strip: Equatable {
        var offset: CGFloat = 0
        var floats = false
        var revealed = false
    }
    /// The card's strip as it is now; none for one page or a strip up in the bar.
    var strip: Strip? { headerOnCard ? Strip(offset: headerOffset, floats: stripFloats, revealed: stripRevealed) : nil }
    /// The room a strip takes of its card's top: none for one that floats over the page.
    static func stripRoom(_ strip: Strip?) -> CGFloat {
        guard let strip, !strip.floats else { return 0 }
        return PaneHeaderView.height - min(max(strip.offset, 0), PaneHeaderView.height)
    }
    /// How far a strip is slid up from under the band: by Autohide, or all the way while a floating one is away.
    static func stripAway(_ strip: Strip) -> CGFloat {
        strip.floats ? (strip.revealed ? 0 : PaneHeaderView.height) : min(max(strip.offset, 0), PaneHeaderView.height)
    }
    /// A strip's strength on a pane in focus or not: nothing while a floating one is away.
    static func stripAlpha(_ strip: Strip, focused: Bool) -> CGFloat {
        strip.floats && !strip.revealed ? 0 : focused ? 1 : Tokens.Color.unfocusedPaneAlpha
    }
    /// How far down the card the page starts, for what lays out against it.
    var pageTop: CGFloat { contentTop }
    /// The page starts right under the band, with nothing of ours between it and the bar.
    var pageMeetsBand: Bool { aiStripRoom == 0 && fileHeader == nil && !headerOnCard }
    /// The page's own area as the card last laid it out, without what's docked beside it; whoever says the page's
    /// size hears when it changes.
    private(set) var pageArea = NSSize.zero { didSet { if pageArea != oldValue { onPageArea?(pageArea) } } }
    var onPageArea: ((NSSize) -> Void)?
    /// Reader, over the page, which stays loaded underneath.
    private(set) var overlay: NSView?
    /// What covers the shown tab's page: its PDF viewer, over WebKit's own, or Settings.
    private weak var document: NSView?
    private var documentToken: SignalToken?
    /// The bar over a file's page (`Tab.fileHeader`): the page takes the room under it.
    private weak var fileHeader: FileHeaderView?
    /// A page that left the card while its video was in full screen: WebKit puts it back here when that ends.
    private var fullScreenWatch: NSKeyValueObservation?

    /// No corners, edge or shadow: the page fills the window.
    var isEdgeToEdge: Bool {
        get { edgeToEdge }
        set { setEdgeToEdge(newValue, duration: 0) }
    }
    private var edgeToEdge = false

    /// The right corners that are the window's own corners, which the window rounds itself: square here.
    var squaresRightCorners = (top: false, bottom: false) { didSet { if squaresRightCorners != oldValue { needsLayout = true } } }
    /// The same on the left: Zigzag Mini's borderless page meets both of the window's bottom corners.
    var squaresLeftCorners = (top: false, bottom: false) { didSet { if squaresLeftCorners != oldValue { needsLayout = true } } }
    /// Meeting the window's edges beside the sidebar (or under Zigzag Mini's strip): its corners curve like the window's, so a split's two panes
    /// match across the gap and the corner by the sidebar matches the window's.
    var isAttached = false { didSet { if isAttached != oldValue { needsLayout = true; refreshColors() } } }

    /// No corners edge to edge, the window's radius when attached, a card radius when floating.
    private var cornerRadius: CGFloat { edgeToEdge ? 0 : isAttached ? Self.attachedRadius(in: window) : Tokens.Radius.card }
    /// The radius its corners have now (square ones aside).
    var currentCornerRadius: CGFloat { cornerRadius }
    #if DEBUG
    /// Debug: override the attached radius (`pagecorner <points>`, `pagecorner window` for the window's).
    static var attachedRadiusOverride: CGFloat?
    #endif

    /// Attached to the window edges, the page uses the window's corner radius so no frame shows at the corners (larger
    /// on newer macOS), and none in full screen, where a rounded corner left a wedge of frame (#283).
    static func attachedRadius(in window: NSWindow?) -> CGFloat {
        #if DEBUG
        if let attachedRadiusOverride { return attachedRadiusOverride }
        #endif
        guard let window else { return Tokens.Radius.attached }
        if window.styleMask.contains(.fullScreen) { return 0 }
        return systemCornerRadius(of: window) ?? Tokens.Radius.attached
    }

    /// Private AppKit selector for the window's corner radius; nil when unavailable.
    private static let windowCornerRadius = NSSelectorFromString("_cornerRadius")
    static func systemCornerRadius(of window: NSWindow) -> CGFloat? {
        guard window.responds(to: windowCornerRadius),
              let radius = (window.value(forKey: "_cornerRadius") as? NSNumber).map({ CGFloat($0.doubleValue) }),
              radius.isFinite, radius >= 0, radius <= 64 else { return nil }
        return radius
    }

    /// Beside the sidebar the page rests on the frame as a sheet: a soft shadow falls onto the sidebar along its edge
    /// (the window's own edges hide it everywhere else); floating, the card keeps its whisper of shadow.
    private var castsShadow: Bool {
        #if DEBUG
        if GlassVariant.now.dropsCardShadow { return false }
        #endif
        return !edgeToEdge && !showsFrame
    }

    #if DEBUG
    /// `GlassVariant.opaqueUnderPage`: opaque layers under the card, inside its rounded corners.
    private let opaqueBacking = [CALayer(), CALayer()]

    /// Picks up a new `GlassVariant`.
    func debugRefreshVariant() {
        refreshColors()
        needsLayout = true
    }

    private func placeOpaqueBacking() {
        let on = GlassVariant.now.backsPageOpaque && !isHidden
        let r = cornerRadius
        for (i, backing) in opaqueBacking.enumerated() {
            if backing.superlayer == nil { backing.zPosition = -2; layer?.addSublayer(backing) }
            backing.isOpaque = true
            backing.backgroundColor = cgColor(ground).copy(alpha: 1)
            backing.isHidden = !on
            backing.frame = i == 0 ? bounds.insetBy(dx: r, dy: 0) : bounds.insetBy(dx: 0, dy: r)
        }
    }
    #endif

    /// Squares the corners off (or rounds them back) over `duration`, in step with the sidebar sliding away or back.
    func setEdgeToEdge(_ on: Bool, duration: TimeInterval) {
        guard on != edgeToEdge else { return }
        edgeToEdge = on
        let radius = cornerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(duration == 0)
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(Tokens.Motion.easeOut)
        surface.layer?.cornerRadius = radius
        edge.cornerRadius = radius
        edge.opacity = on ? 0 : 1
        layer?.shadowOpacity = castsShadow ? 1 : 0
        ambient.shadowOpacity = castsShadow && isAttached ? 1 : 0
        CATransaction.commit()
        needsLayout = true
    }

    /// How the card is dressed: its corners, edge and shadows, for a picture of a page to wear (`SwipePageView`).
    struct Look: Equatable {
        var radius: CGFloat = 0
        var corners: CACornerMask = .all
        var edgeColor: CGColor?
        var edgeWidth: CGFloat = 0
        var edgeOpacity: Float = 0
        var shadowColor: CGColor?
        var shadowOpacity: Float = 0
        var shadowRadius: CGFloat = 0
        var shadowOffset: CGSize = .zero
        var ambientColor: CGColor?
        var ambientOpacity: Float = 0
        var ambientRadius: CGFloat = 0
    }

    var look: Look {
        Look(radius: surface.layer?.cornerRadius ?? cornerRadius, corners: surface.layer?.maskedCorners ?? .all, edgeColor: edge.borderColor, edgeWidth: edge.borderWidth, edgeOpacity: edge.opacity,
             shadowColor: layer?.shadowColor, shadowOpacity: layer?.shadowOpacity ?? 0, shadowRadius: layer?.shadowRadius ?? 0,
             shadowOffset: layer?.shadowOffset ?? .zero, ambientColor: ambient.shadowColor, ambientOpacity: ambient.shadowOpacity,
             ambientRadius: ambient.shadowRadius)
    }

    /// Page loading, in the space's accent: a thin line along the card's top edge that grows with the load and fades
    /// when done. It only moves when the page does: a stalled load holds it still, so a dead site and a slow one
    /// don't look alike (#548). Held still for a while, it breathes, so a wait reads as a wait.
    private let progressLine = CALayer()
    private var progress: CGFloat = 0
    private var isShowingProgress = false
    /// Where the line last visibly grew, and the wait that starts it breathing when it doesn't grow again.
    private var lastStep: CGFloat = 0
    private var stillness: DispatchWorkItem?
    private var isWaiting = false
    private var occlusionToken: NSObjectProtocol?
    /// A lower value than the line shows, waiting to see if it holds.
    private var pendingDrop: CGFloat?
    private var drop: DispatchWorkItem?

    #if DEBUG
    /// Tests show the line a load's state and read where it is, without a WebKit page to follow.
    func debugShowLoading(_ loading: Bool, progress value: Double) { setLoading(loading, progress: value) }
    var debugProgress: CGFloat { progress }
    var debugIsWaiting: Bool { isWaiting }
    var debugBreathes: Bool { progressLine.animation(forKey: "waiting") != nil }
    var debugLineColor: CGColor? { progressLine.backgroundColor }
    /// Tests say whether the card's window can be seen; nil asks the window.
    var debugCanBeSeen: Bool? { didSet { breathe() } }
    #endif

    /// The page whose load the line shows: the one in this card, whichever tab is selected. In split view each card
    /// follows its own pane's page.
    private weak var loadingTab: Tab?
    private var loadingToken: SignalToken?

    func showLoading(of tab: Tab?) {
        guard tab !== loadingTab || loadingToken == nil else { return }
        loadingTab = tab
        loadingToken = tab?.changed.observe { [weak self, weak tab] change in
            guard let self, let tab, tab === self.loadingTab else { return }
            if change == .progress || change == .loading || change == .url || change == .navigation {
                self.setLoading(tab.isLoading, progress: tab.progress)
            }
        }
        // A different page: no line carried over from the last one, and nothing of it sweeping across this one.
        resetLoading()
        if let tab, tab.isLoading { setLoading(true, progress: tab.progress) }
    }

    /// The line gone at once, wherever it was.
    private func resetLoading() {
        stopWaiting()
        cancelDrop()
        progressLine.removeAllAnimations()
        isShowingProgress = false
        progress = 0
        Tokens.Motion.withoutAnimation {
            progressLine.opacity = 0
            if progressLine.superlayer != nil { Tokens.Motion.withoutAnimation { layoutProgress() } }
        }
    }

    private func setLoading(_ loading: Bool, progress value: Double) {
        if progressLine.superlayer == nil {
            progressLine.opacity = 0
            // The surface is flipped: y counts from the top, so the line hangs from its top-left corner.
            progressLine.anchorPoint = CGPoint(x: 0, y: 0)
            // Above the page's own layer.
            progressLine.zPosition = 100
            surface.layer?.addSublayer(progressLine)
        }
        paintProgress()
        let target = loading ? max(0.08, CGFloat(value)) : 1
        guard loading || isShowingProgress else { return }
        if loading && !isShowingProgress {
            // A fresh load starts from the left edge.
            isShowingProgress = true
            progress = 0
            lastStep = 0
            Tokens.Motion.withoutAnimation { progressLine.opacity = 1; layoutProgress() }
        }
        // A lower value mid-load is a new request starting over, or WebKit's 0.1 for one it hands back to the load
        // already going a few milliseconds later: the line goes back only once the lower value holds.
        if loading, target < progress {
            pendingDrop = target
            if drop == nil {
                let item = DispatchWorkItem { [weak self] in
                    guard let self, let value = self.pendingDrop, self.isShowingProgress else { return }
                    self.drop = nil
                    self.pendingDrop = nil
                    self.move(to: value, loading: true)
                }
                drop = item
                DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.progressDrop, execute: item)
            }
            return
        }
        cancelDrop()
        if loading, target == progress { return }
        move(to: target, loading: loading)
    }

    private func cancelDrop() {
        drop?.cancel()
        drop = nil
        pendingDrop = nil
    }

    private func move(to target: CGFloat, loading: Bool) {
        let back = target < progress
        progress = target
        CATransaction.begin()
        CATransaction.setAnimationDuration(loading ? Tokens.Motion.large : Tokens.Motion.standard)
        CATransaction.setAnimationTimingFunction(Tokens.Motion.easeOut)
        layoutProgress()
        CATransaction.commit()
        // Only a visible step counts as moving: bytes too few to show leave the line still, and waiting.
        if !loading || back || progress - lastStep >= 0.01 {
            lastStep = progress
            stopWaiting()
            if loading { waitForStillness() }
        }
        guard !loading else { return }
        isShowingProgress = false
        CATransaction.begin()
        CATransaction.setAnimationDuration(Tokens.Motion.large)
        CATransaction.setAnimationTimingFunction(Tokens.Motion.easeOut)
        progressLine.opacity = 0
        CATransaction.commit()
    }

    /// Nothing visible from the page for `progressWait`: the line breathes until it moves again.
    private func waitForStillness() {
        stillness?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.startWaiting() }
        stillness = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.progressWait, execute: item)
    }

    /// The line's opacity rising and falling in place, claiming no progress. With Reduce Motion it only dims.
    private func startWaiting() {
        guard isShowingProgress, !isWaiting else { return }
        isWaiting = true
        if Tokens.Motion.reduceMotion {
            CATransaction.begin()
            CATransaction.setAnimationDuration(Tokens.Motion.crossfade)
            progressLine.opacity = 0.5
            CATransaction.commit()
            return
        }
        watchWindow()
        breathe()
    }

    private var canBeSeen: Bool {
        #if DEBUG
        if let debugCanBeSeen { return debugCanBeSeen }
        #endif
        return window?.occlusionState.contains(.visible) ?? false
    }

    /// The breath runs only where it can be seen: in a covered or minimized window it would still cost a frame every
    /// refresh, for as long as the page never answers.
    private func breathe() {
        guard isWaiting, !Tokens.Motion.reduceMotion else { return }
        guard canBeSeen else { progressLine.removeAnimation(forKey: "waiting"); return }
        guard progressLine.animation(forKey: "waiting") == nil else { return }
        let breath = CABasicAnimation(keyPath: "opacity")
        breath.fromValue = 1
        breath.toValue = 0.35
        breath.duration = Tokens.Motion.progressBreath
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        progressLine.add(breath, forKey: "waiting")
    }

    /// Only a line that waits listens for its window being covered, minimized or shown again.
    private func watchWindow() {
        if let occlusionToken { NotificationCenter.default.removeObserver(occlusionToken) }
        occlusionToken = nil
        guard isWaiting, let window else { return }
        occlusionToken = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.breathe() }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watchWindow()
        breathe()
    }

    isolated deinit {
        if let occlusionToken { NotificationCenter.default.removeObserver(occlusionToken) }
    }

    private func stopWaiting() {
        stillness?.cancel()
        stillness = nil
        guard isWaiting else { return }
        isWaiting = false
        watchWindow()
        // Back to full from wherever the breath was, not in a jump.
        let current = progressLine.presentation()?.opacity ?? progressLine.opacity
        progressLine.removeAnimation(forKey: "waiting")
        guard isShowingProgress else { return }
        Tokens.Motion.withoutAnimation { progressLine.opacity = 1 }
        let back = CABasicAnimation(keyPath: "opacity")
        back.fromValue = current
        back.toValue = 1
        back.duration = Tokens.Motion.state
        back.timingFunction = Tokens.Motion.easeOut
        progressLine.add(back, forKey: "waited")
    }

    private func layoutProgress() {
        let top = contentTop
        // On the surface, over the card's edge, along the top of the page (under the band or header, if any). The
        // surface is flipped, so y counts down from its top.
        progressLine.bounds = CGRect(x: 0, y: 0, width: clip.frame.width * progress, height: 2)
        progressLine.position = CGPoint(x: clip.frame.minX, y: clip.frame.minY + top)
    }

    private func paintProgress() {
        Tokens.Motion.withoutAnimation { progressLine.backgroundColor = cgColor(Brand.Theme.for(self).accent) }
    }

    func setOverlay(_ view: NSView?) {
        overlay?.removeFromSuperview()
        overlay = view
        if let view {
            // Placed at once and kept in step with the card, so nothing of the page shows around it.
            let top = headerOnCard ? PaneHeaderView.height : 0
            view.frame = NSRect(x: 0, y: 0, width: clip.bounds.width, height: clip.bounds.height - top)
            view.autoresizingMask = [.width, .height]
            // Under the header and what's behind it while it's on the card; lent to the bar, the header isn't here.
            if header.superview === clip { clip.addSubview(view, positioned: .below, relativeTo: stripHolder) } else { clip.addSubview(view) }
        }
        tellBarsRoom()
    }

    /// Out of sight under something opaque (the tab overview): the page is hidden, not just see-through, so WebKit
    /// knows it isn't shown and throttles it.
    var isCoveredOver = false { didSet { surface.isHidden = isCoveredOver } }

    /// Shown while a suspended tab wakes up so the card never flashes blank.
    private let placeholder = NSImageView()
    /// Beside the sidebar, the page's second shadow: wide and faint, spreading onto the sidebar under the tight one
    /// the card itself casts at its edge, the way a sheet of paper lies on a table.
    private let ambient = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        ambient.zPosition = -1
        ambient.backgroundColor = .clear
        layer?.addSublayer(ambient)
        layer?.shadowOpacity = 1
        layer?.shadowRadius = Tokens.Shadow.cardRadius
        layer?.shadowOffset = Tokens.Shadow.cardOffset

        surface.wantsLayer = true
        surface.layer?.cornerRadius = Tokens.Radius.card
        surface.layer?.cornerCurve = .continuous
        surface.layer?.masksToBounds = true
        // Resized with the card as its frame is set, inside the animation when there is one, so it glides too.
        surface.autoresizingMask = [.width, .height]
        // Its edges are drawn where they are, between two pixels too, as what it shows is. Cut to whole pixels, an
        // edge stays put for a few frames and then jumps one, while the page glides on: at the end of a move, where
        // a frame covers less than a pixel, the page seemed to catch up with its card.
        surface.layer?.allowsEdgeAntialiasing = true
        surface.layer?.edgeAntialiasingMask = [.layerLeftEdge, .layerRightEdge, .layerBottomEdge, .layerTopEdge]
        turning.wantsLayer = true
        turning.layer?.cornerCurve = .continuous
        turning.layer?.masksToBounds = true
        turning.layer?.maskedCorners = []
        turning.autoresizingMask = [.width, .height]
        addSubview(turning)
        turning.addSubview(surface)
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        surface.addSubview(clip)
        sectionClip.wantsLayer = true
        sectionClip.layer?.masksToBounds = true
        sectionClip.isHidden = true
        clip.addSubview(sectionClip)

        placeholder.imageScaling = .scaleProportionallyUpOrDown
        placeholder.imageAlignment = .alignTop
        placeholder.isHidden = true
        clip.addSubview(placeholder)
        stripHolder.wantsLayer = true
        stripHolder.layer?.masksToBounds = true
        clip.addSubview(stripHolder)

        edge.cornerRadius = Tokens.Radius.card
        edge.cornerCurve = .continuous
        edge.borderWidth = Tokens.Metric.hairline
        edge.zPosition = 10
        edge.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        surface.layer?.addSublayer(edge)
        header.isHidden = true
        stripBacking.isHidden = true
        pulledBand.isHidden = true
        clip.addSubview(pulledBand)
        clip.addSubview(stripBacking)
        clip.addSubview(header)
        refreshColors()
    }

    // MARK: Strips away (#659)

    /// Where the strip is: on the card's top under the band, slid up out of the card while a floating one is away.
    private var stripFrame: NSRect {
        let away = strip.map(Self.stripAway) ?? shownHeaderOffset
        return NSRect(x: 0, y: bounds.height - band - PaneHeaderView.height + away, width: bounds.width, height: PaneHeaderView.height)
    }

    /// The strip's strength: dimmed on the pane you're not in, nothing while a floating one is away.
    private var shownStripAlpha: CGFloat { strip.map { Self.stripAlpha($0, focused: !isUnfocusedPane) } ?? headerAlpha }

    /// The top of the page where the pointer brings a floating strip: the strip's own height under the band.
    private var stripZoneRect: NSRect {
        NSRect(x: 0, y: bounds.height - band - PaneHeaderView.height, width: bounds.width, height: PaneHeaderView.height)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let stripZone { removeTrackingArea(stripZone); self.stripZone = nil }
        guard stripFloats else { return }
        let zone = NSTrackingArea(rect: stripZoneRect, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self, userInfo: nil)
        addTrackingArea(zone)
        stripZone = zone
        if TouchGestures.isAvailable, stripTouch == nil {
            let watch = TouchWatch()
            watch.onDown = { [weak self] point in self?.fingerLanded(at: point) }
            addGestureRecognizer(watch)
            stripTouch = watch
        }
    }

    override func mouseEntered(with event: NSEvent) {
        guard event.trackingArea === stripZone else { super.mouseEntered(with: event); return }
        revealStrip(true)
    }

    override func mouseExited(with event: NSEvent) {
        guard event.trackingArea === stripZone else { super.mouseExited(with: event); return }
        hideStripSoon()
    }

    /// A finger at the top of the page shows the strip, as the pointer does; it goes again a moment later.
    private func fingerLanded(at windowPoint: NSPoint) {
        guard floatsStrip, stripZoneRect.contains(convert(windowPoint, from: nil)) else { return }
        revealStrip(true)
        hideStripSoon(after: PaneStrips.touchLinger)
    }

    /// Brought by ⌘L (#733): it goes again once its address is no longer edited and the pointer isn't there.
    func revealStripFromKey() {
        revealStrip(true, animated: false)
        hideStripSoon()
    }

    /// Away a moment after the pointer leaves: never while it's back over the top, or the strip is in use.
    private func hideStripSoon(after delay: TimeInterval = PaneStrips.linger) {
        stripHide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.floatsStrip, self.stripRevealed else { return }
            if !self.hideStripIfIdle(animated: true) { self.hideStripSoon() }
        }
        stripHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Puts a floating strip away unless the pointer is at the page's top or the strip is in use; true when it went.
    @discardableResult
    private func hideStripIfIdle(animated: Bool) -> Bool {
        // A menu open from it (its ⋯, Back's history) is the strip in use too.
        let menuOpen = MenuPanel.current != nil || RunLoop.current.currentMode == .eventTracking
        if pointerAtStrip || menuOpen || holdsStrip?() == true { return false }
        revealStrip(false, animated: animated)
        return true
    }

    private var pointerAtStrip: Bool {
        guard let window else { return false }
        return stripZoneRect.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    /// Slides a floating strip down over the page, or back up out of the card.
    func revealStrip(_ shown: Bool, animated: Bool = true) {
        guard floatsStrip else { return }
        if shown { stripHide?.cancel() }
        guard shown != stripRevealed else { return }
        stripRevealed = shown
        stripBacking.isHidden = false
        let frame = stripFrame, alpha = shownStripAlpha
        guard animated, window?.isVisible == true else { placeStrip(); return }
        Tokens.Motion.animate(shown ? Tokens.Motion.entering : Tokens.Motion.leaving, moves: true, {
            self.header.animator().frame = frame
            self.stripBacking.animator().frame = frame
            self.header.animator().alphaValue = alpha
            self.stripBacking.animator().alphaValue = shown ? 1 : 0
        }, completion: { [weak self] in
            guard let self, !self.stripRevealed else { return }
            self.stripBacking.isHidden = !self.floatsStrip || !self.stripRevealed
        })
    }

    /// The strip and its backing where and as strong as they are now, at once.
    private func placeStrip() {
        Tokens.Motion.withoutAnimation {
            header.frame = stripFrame
            stripBacking.frame = stripFrame
            header.alphaValue = shownStripAlpha
            stripBacking.alphaValue = floatsStrip && stripRevealed ? 1 : 0
            stripBacking.isHidden = !(floatsStrip && stripRevealed)
            stripBacking.color = header.ground ?? Tokens.Color.cardBackground
        }
    }

    #if DEBUG
    var debugStripRevealed: Bool { stripRevealed }
    var debugStripFrame: NSRect { header.frame }
    var debugStripAlpha: CGFloat { header.alphaValue }
    var debugStripBacking: NSView { stripBacking }
    var debugPulledBand: ColorView { pulledBand }
    /// The pointer left the page's top just now and the wait is over.
    func debugHideStripIfIdle() -> Bool { hideStripIfIdle(animated: false) }
    #endif

    required init?(coder: NSCoder) { fatalError() }

    /// Empty page background (`EmptyPageBackdrop`), placed on the surface under the page so it shares the card's shape
    /// and moves with it.
    func setBackdrop(_ backdrop: NSView) {
        backdrop.frame = surface.bounds
        backdrop.autoresizingMask = [.width, .height]
        surface.addSubview(backdrop, positioned: .below, relativeTo: clip)
    }

    /// The empty card's served page (`BlankPageView`): on the surface, over the backdrop and under the clip, so the
    /// card's own shape and shadow keep it and a pane's band or header still covers it as it covers a page.
    func setBlankPage(_ page: NSView) {
        page.frame = surface.bounds
        page.autoresizingMask = [.width, .height]
        surface.addSubview(page, positioned: .below, relativeTo: clip)
    }

    nonisolated override var isFlipped: Bool { true }

    /// Around the surface, for the length of a move: the corners turning square or round again (`turnCorners`).
    private let turning = FlippedView()
    /// The corners that are round, as the last layout left them, and when the corners now turning will have turned.
    private var roundCorners: CACornerMask = .all
    private var turnsUntil: CFTimeInterval = 0

    /// The animation a layout is part of (Borderless page switched): how long it is and how it eases.
    private typealias Move = (duration: TimeInterval, timing: CAMediaTimingFunction?)
    private var move: Move? {
        let context = NSAnimationContext.current
        return context.allowsImplicitAnimation && context.duration > 0 ? (context.duration, context.timingFunction) : nil
    }

    /// Whether what covers the page moves with the card. A website is laid out only once, so its page takes its new
    /// size at once and the card's ground fills the rest. Settings is laid out by AppKit for any size and has a
    /// tinted column the ground can't stand in for: it glides with the card.
    ///
    /// It sits on the surface for that, not on the clip. The surface counts from its top, so Settings hangs from the
    /// card's top edge whatever the card's height is doing. On the clip, which counts from its bottom, its top would
    /// be the clip's height less its own: two heights changing in two animations, which on screen don't keep step,
    /// so Settings would run ahead of its card or behind it by a pixel or two.
    ///
    /// Not with the strips away: the strip that comes over the page is in the clip, and Settings goes under it there.
    private func glides(_ document: NSView?) -> Bool { document is SettingsView && !stripFloats }

    override func layout() {
        super.layout()
        // Everything is placed from the card's own bounds, not read back from the clip: inside an animation a view
        // still answers with the frame it had.
        let content = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - contentTop)
        // On the surface, under the band and the header; inside an animation it goes there with the card.
        if glides(document) { document?.frame = content.offsetBy(dx: 0, dy: contentTop) }
        // What it says glides to the middle of the card's new size with it.
        loadingCard?.place(bounds, page: content)
        let move = move
        Tokens.Motion.withoutAnimation {
            turning.frame = bounds
            surface.frame = bounds
            clip.frame = bounds
            placePulledBand()
            // The clip isn't flipped: the band and then the header are at its top edge, the page fills the rest below.
            if !liftsHeader {
                header.frame = stripFrame
                stripBacking.frame = stripFrame
                stripBacking.isHidden = !(floatsStrip && stripRevealed)
                if floatsStrip { header.alphaValue = shownStripAlpha }
            }
            // The holder is sized, not the page (it fills the holder beside a docked Web Inspector, and in full screen
            // WebKit sizes it), and only while it's in this card: the mini player or another window may have borrowed it.
            if let holder, holder.superview === clip || holder.superview === sectionClip {
                if let layoutSize = sectionLayoutSize {
                    placeSection(holder, layoutSize: layoutSize, crop: sectionCrop, in: underFileHeader(content))
                } else {
                    // A page with a size of its own keeps it as the card changes; any other fills the card with it.
                    place(holder, in: underFileHeader(content))
                }
            }
            fileHeader?.frame = fileHeaderFrame(in: content)
            let stripHeight = aiStrip == nil ? 0 : AIUseStripView.height
            stripHolder.frame = NSRect(x: 0, y: bounds.height - band - headerRoom - stripHeight, width: bounds.width, height: stripHeight)
            aiStrip?.frame = stripHolder.bounds
            placeOutline()
            placeHandles(in: content)
            if !glides(document) { document?.frame = content }
            placeholder.frame = content
            elsewhere?.frame = content
            overlay?.frame = content
            edge.frame = surface.bounds
            if progressLine.superlayer != nil { layoutProgress() }
            // Inside an animation the corners and the shadows follow the card as it moves, not at once.
            let radius = cornerRadius
            for layer in [surface.layer, edge].compactMap({ $0 }) where layer.cornerRadius != radius {
                follow(move, layer, "cornerRadius", from: (layer.presentation() ?? layer).cornerRadius)
                layer.cornerRadius = radius
            }
            // A layer's own corners count from the bottom, whichever way up its view is: the top ones are at max Y.
            var corners = CACornerMask.all
            if squaresRightCorners.top { corners.remove(.layerMaxXMaxYCorner) }
            if squaresRightCorners.bottom { corners.remove(.layerMaxXMinYCorner) }
            if squaresLeftCorners.top { corners.remove(.layerMinXMaxYCorner) }
            if squaresLeftCorners.bottom { corners.remove(.layerMinXMinYCorner) }
            corners = turnCorners(to: corners, radius: radius, over: move)
            surface.layer?.maskedCorners = corners
            edge.maskedCorners = corners
            // At their final outline at once, the shadows showed past the card as a band along the edges it had yet
            // to reach.
            let outline = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
            ambient.frame = bounds
            #if DEBUG
            placeOpaqueBacking()
            #endif
            for shadow in [layer, ambient].compactMap({ $0 }) {
                follow(move, shadow, "shadowPath", from: (shadow.presentation() ?? shadow).shadowPath)
                shadow.shadowPath = outline
            }
        }
    }

    /// Has a layer's property go from `from` to what it is set to next over `move`, when there is one.
    private func follow(_ move: Move?, _ layer: CALayer, _ keyPath: String, from: Any?) {
        guard let move, let from else { return }
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.duration = move.duration
        animation.timingFunction = move.timing
        // Until it starts, a frame later than the card's own move can, the layer shows where it comes from.
        animation.fillMode = .backwards
        layer.add(animation, forKey: keyPath)
    }

    /// Takes the round corners to `corners` and returns the ones the surface rounds itself. A corner going square, or
    /// round again, inside an animation turns over its length. A layer has one radius for all its corners, and the
    /// others are turning to another one meanwhile, so those corners are handed to `turning` for the move: it takes
    /// them from the radius they had to the one they are going to.
    private func turnCorners(to corners: CACornerMask, radius: CGFloat, over move: Move?) -> CACornerMask {
        let now = CACurrentMediaTime()
        guard let move, corners != roundCorners, let turner = turning.layer else {
            // A layout in the middle of a move leaves the corners to it.
            guard now >= turnsUntil else { return surface.layer?.maskedCorners ?? corners }
            // At rest the surface rounds every round corner itself.
            turning.layer?.maskedCorners = []
            turning.layer?.cornerRadius = 0
            roundCorners = corners
            return corners
        }
        let squaring = roundCorners.subtracting(corners), rounding = corners.subtracting(roundCorners)
        // One way at a time: with corners going both ways at once, the ones rounding just appear.
        let turned = squaring.isEmpty ? rounding : squaring
        turner.maskedCorners = turned
        follow(move, turner, "cornerRadius", from: squaring.isEmpty ? 0 : (surface.layer?.presentation() ?? surface.layer)?.cornerRadius ?? 0)
        turner.cornerRadius = squaring.isEmpty ? radius : 0
        roundCorners = corners
        // Once they have turned, a layout hands them back to the surface.
        turnsUntil = now + move.duration
        DispatchQueue.main.asyncAfter(deadline: .now() + move.duration) { [weak self] in self?.needsLayout = true }
        return corners.subtracting(turned)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        paintProgress()
        header.look = effectiveAppearance
        Tokens.Motion.withoutAnimation {
            surface.layer?.backgroundColor = cgColor(ground)
            // An AI app at work in the page tints the edge in the space's accent (#631).
            edge.borderColor = cgColor(isUsedByApp ? Brand.Theme.for(self).accent : Tokens.Color.cardEdge)
            // Meeting the window's edges, the page's own edge is its outline: a drawn one runs along the window's edge
            // and round the corners as an extra line.
            // Showing the frame, it has no edge of its own: the window reads as one surface (#649).
            edge.borderWidth = (isAttached || showsFrame) && !isUsedByApp ? 0 : Tokens.Metric.hairline
            header.alphaValue = shownStripAlpha
            layer?.shadowColor = cgColor(isAttached ? Tokens.Color.sheetContact : Tokens.Color.cardShadow)
            layer?.shadowOpacity = castsShadow ? 1 : 0
            layer?.shadowRadius = isAttached ? Tokens.Shadow.sheetContact : Tokens.Shadow.cardRadius
            layer?.shadowOffset = isAttached ? .zero : Tokens.Shadow.cardOffset
            ambient.shadowColor = cgColor(Tokens.Color.sheetShadow)
            ambient.shadowRadius = Tokens.Shadow.sheetRadius
            ambient.shadowOffset = .zero
            ambient.shadowOpacity = castsShadow && isAttached ? 1 : 0
        }
    }

    /// The page's color changed, or the page did: the card's ground follows, and so does the web view's own.
    private func refreshGround() {
        refreshLoadingCard()
        Tokens.Motion.withoutAnimation { surface.layer?.backgroundColor = cgColor(ground) }
        pulledBand.color = ground
        let groundColor: NSColor? = isSection ? Tokens.Color.cardBackground : pageColor
        Self.paintGround(of: webView, groundColor)
        // The pane's strip lies on the card's ground: its ink follows that, not a clear color the card can't wear.
        header.ground = showsFrame ? Tokens.Color.cardBackground : ground
        stripBacking.color = header.ground ?? Tokens.Color.cardBackground
    }

    /// Over the page's place while it has nothing to show; the page that comes cross-fades from it.
    private func refreshLoadingCard() {
        let owner = (webView as? BrowserWebView)?.owner
        guard showsSurface, let owner, owner.isAwaited, let holder, holder.superview === clip else {
            loadingCard?.leave(fading: owner != nil && owner === loadingCard?.tab && owner?.pageShows == true)
            return
        }
        let card = loadingCard ?? LoadingCardView()
        loadingCard = card
        // Right over the page, under a file's bar, the strips and what else lies over it.
        if card.superview !== clip || clip.subviews.firstIndex(of: holder).map({ $0 + 1 }) != clip.subviews.firstIndex(of: card) {
            clip.addSubview(card, positioned: .above, relativeTo: holder)
        }
        card.place(clip.bounds, page: NSRect(x: 0, y: 0, width: clip.bounds.width, height: max(0, clip.bounds.height - contentTop)))
        card.show(owner, on: surfaceGround)
    }

    private static let setGround = NSSelectorFromString("_setBackgroundColor:")

    /// What WebKit shows where a page hasn't drawn yet is a plain ground of its own, light or dark with the window:
    /// a white strip down a dark site (or a dark one down a light site) for the few frames after the page is given
    /// more room, as when the sidebar goes. In the page's own color it reads as more of the page; nil gives the web
    /// view its own back, as it leaves the card. Not public API, so only where WebKit has it; without it, that
    /// strip is as it was.
    private static func paintGround(of webView: WKWebView?, _ color: NSColor?) {
        guard let webView, webView.responds(to: setGround) else { return }
        webView.perform(setGround, with: color)
    }

    // MARK: Swiping back and forward

    /// During a swipe (`SwipeNavigator`), the page it goes to with the dim and the moving edge's shadow: under the page
    /// going back, over it going forward, clipped to the card (and pane in a split).
    private let swipeStage = SwipeStageView()
    /// Counts the swipe's moves, so a spring finishing after a new one began leaves it alone.
    private var swipeSettles = 0
    private var swipeDirection = 0
    /// Where everything is now, at the end of any spring under way.
    private var swipeLayout = SwipeSlide.Layout()
    /// Gone back or forward and snapping the rest of the way: the page that arrives meanwhile takes over once it's done.
    private var swipeSnapping = false
    private var swipeArrivedWhileSnapping = false

    /// Layers moved by the swipe: the page and anything covering it (PDF, Reader).
    private var swipeMoving: [CALayer] {
        [holder, loadingCard, document, fileHeader, overlay, placeholder].compactMap { $0?.layer }
    }
    /// `swipeMoving` as the swipe started, so its steps make no list of their own.
    private var swipeStepLayers: [CALayer] = []

    /// A swipe going `direction` (-1 back, 1 forward) starts, uncovering `target`; `point`: the moving edge's offset
    /// at the go-back point.
    func beginSwipe(direction: Int, target: SwipeTarget, point: CGFloat = 0) {
        dropSwipe()
        swipeSettles += 1
        swipeDirection = direction
        holder?.wantsLayer = true
        // The whole of the card under the bar, whatever the page's own frame: the page gone to covers all of it, so
        // nothing of the page that leaves shows past its edge.
        let page = NSRect(x: 0, y: 0, width: clip.bounds.width, height: clip.bounds.height - contentTop)
        Tokens.Motion.withoutAnimation {
            swipeStage.frame = page
            // Back it lies under the page; forward, or fading in for Reduce Motion, over it.
            if direction > 0 || Tokens.Motion.reduceMotion {
                clip.addSubview(swipeStage, positioned: .above, relativeTo: nil)
            } else {
                clip.addSubview(swipeStage, positioned: .below, relativeTo: clip.subviews.first { $0 !== swipeStage })
            }
            swipeStage.prepare(direction: direction, target: target, point: point)
            // Clip to the page: WebKit can draw past it (a header color extended sideways) into the gap.
            holder?.layer?.masksToBounds = true
            swipeStepLayers = swipeMoving
        }
        setSwipeOffset(0, progress: 0)
    }

    /// The moving edge `offset` points along (positive to the right), the fingers `progress` of the way to going.
    func setSwipeOffset(_ offset: CGFloat, progress: CGFloat = 0) {
        guard swipeStage.superview === clip else { return }
        swipeSettles += 1
        if Tokens.Motion.reduceMotion { swipeStage.fadeIn(progress); return }
        place(SwipeSlide.layout(offset: offset, width: swipeStage.bounds.width, direction: swipeDirection))
    }

    /// Everything at `layout` at once; each step only moves layers, so nothing is drawn again.
    private func place(_ layout: SwipeSlide.Layout) {
        if swipeStepLayers.isEmpty { swipeStepLayers = swipeMoving }
        Tokens.Motion.withoutAnimation {
            for layer in swipeStepLayers {
                layer.removeAnimation(forKey: "swipe.settle")
                layer.setAffineTransform(CGAffineTransform(translationX: layout.page, y: 0))
            }
        }
        swipeStage.apply(layout)
        swipeLayout = layout
    }

    /// Springs everything to `layout`, the moving edge starting at `velocity` points a second, then runs `done`
    /// unless another swipe has begun.
    private func spring(to layout: SwipeSlide.Layout, velocity: CGFloat, done: @escaping @MainActor () -> Void) {
        swipeSettles += 1
        let settle = swipeSettles
        let speed = SwipeSlide.velocity(speed: velocity, from: SwipeSlide.edge(swipeLayout, direction: swipeDirection),
                                        to: SwipeSlide.edge(layout, direction: swipeDirection))
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.swipeSettles == settle else { return }
                done()
            }
        }
        for layer in swipeMoving { SwipeSlide.move(layer, to: layout.page, velocity: speed) }
        swipeStage.animate(to: layout, velocity: speed)
        swipeLayout = layout
        CATransaction.commit()
    }

    /// The fingers crossed the point where letting go goes, or came back under it: the cue shows it (`SwipeStageView`).
    func setSwipeArmed(_ armed: Bool) {
        guard swipeStage.superview === clip else { return }
        swipeStage.setArmed(armed)
    }

    /// Let go too soon: everything springs back from `velocity` points a second (positive to the right), and the
    /// page gone to goes.
    func settleSwipe(velocity: CGFloat = 0) {
        guard swipeStage.superview === clip else { return }
        swipeStage.setArmed(false)
        if Tokens.Motion.reduceMotion {
            swipeSettles += 1
            let settle = swipeSettles
            swipeStage.fade(to: 0) { [weak self] in if self?.swipeSettles == settle { self?.dropSwipe() } }
            return
        }
        spring(to: SwipeSlide.layout(offset: 0, width: swipeStage.bounds.width, direction: swipeDirection),
               velocity: velocity) { [weak self] in self?.dropSwipe() }
    }

    /// Gone back or forward: the slide snaps the rest of the way from `velocity` points a second, and the page gone to
    /// shows until the page itself arrives (`endSwipe`).
    func completeSwipe(velocity: CGFloat? = nil) {
        guard swipeStage.superview === clip else { return }
        swipeArrivedWhileSnapping = false
        if Tokens.Motion.reduceMotion {
            swipeSettles += 1
            swipeStage.endCue()
            swipeStage.revealName()
            swipeStage.fade(to: 1)
            // Over the page already: it takes the pointer until the page itself arrives, as after a slide.
            swipeStage.holdsPointer = true
            return
        }
        let width = swipeStage.bounds.width
        let layout = SwipeSlide.layout(offset: swipeDirection < 0 ? width : -width, width: width, direction: swipeDirection)
        swipeSnapping = true
        swipeSettles += 1
        let settle = swipeSettles
        // Exactly `SwipeSlide.finish` long, starting at the fingers' speed: never a page left half across while the
        // next one loads.
        let timing = SwipeExit.carryTiming(distance: SwipeSlide.edge(layout, direction: swipeDirection) - SwipeSlide.edge(swipeLayout, direction: swipeDirection),
                                           velocity: velocity)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.swipeSettles == settle else { return }
                self.swipeSnapping = false
                #if DEBUG
                self.debugSnappedAt = ProcessInfo.processInfo.systemUptime
                #endif
                // The page gone to fills the card and takes the pointer until the page itself arrives, so a click
                // never lands on the page that left, and nothing of that page shows beside it.
                Tokens.Motion.withoutAnimation {
                    if self.clip.subviews.last !== self.swipeStage { self.clip.addSubview(self.swipeStage, positioned: .above, relativeTo: nil) }
                    for layer in self.swipeMoving { layer.opacity = 0 }
                }
                self.swipeStage.holdsPointer = true
                if self.swipeArrivedWhileSnapping { self.endSwipe() }
            }
        }
        for layer in swipeMoving { SwipeSlide.ease(layer, to: layout.page, timing: timing) }
        swipeStage.endCue()
        swipeStage.ease(to: layout, timing: timing)
        swipeLayout = layout
        CATransaction.commit()
    }

    /// The page gone to committed: the page that left stays out of sight, the picture over it, until the new one has
    /// drawn (`endSwipe`).
    func hideLeavingPage() {
        guard swipeStage.superview === clip else { return }
        Tokens.Motion.withoutAnimation {
            if clip.subviews.last !== swipeStage { clip.addSubview(swipeStage, positioned: .above, relativeTo: nil) }
            for layer in swipeMoving { layer.opacity = 0 }
        }
    }

    /// The page gone to has arrived: it takes over from its picture, which fades (`fades`) or goes at once.
    func endSwipe(fades: Bool = true) {
        guard swipeStage.superview === clip else { return }
        // Still snapping: the page takes over once the slide is done.
        if fades, swipeSnapping { swipeArrivedWhileSnapping = true; return }
        guard fades else { dropSwipe(); return }
        swipeSettles += 1
        let settle = swipeSettles
        Tokens.Motion.withoutAnimation {
            for layer in swipeMoving { SwipeExit.rest(layer) }
            holder?.layer?.masksToBounds = false
            // Over the page, so the page shows through as the picture fades.
            if clip.subviews.last !== swipeStage { clip.addSubview(swipeStage, positioned: .above, relativeTo: nil) }
            swipeStage.showTargetAlone()
        }
        swipeStepLayers = []
        swipeStage.fade(to: 0, delay: SwipeSlide.handover) { [weak self] in if self?.swipeSettles == settle { self?.dropSwipe() } }
    }

    /// Cancels any swipe immediately: everything back, nothing left over.
    private func dropSwipe() {
        swipeSnapping = false
        swipeArrivedWhileSnapping = false
        guard swipeStage.superview != nil else { return }
        swipeSettles += 1
        swipeStepLayers = []
        swipeLayout = SwipeSlide.Layout()
        Tokens.Motion.withoutAnimation {
            for layer in swipeMoving { SwipeExit.rest(layer) }
            holder?.layer?.masksToBounds = false
            swipeStage.layer?.removeAllAnimations()
            swipeStage.holdsPointer = false
            swipeStage.removeFromSuperview()
        }
    }

    #if DEBUG
    /// When the last swipe that went had finished sliding.
    private(set) var debugSnappedAt: TimeInterval?
    /// The crop's clipped box in the card, whether it is showing and clips, and where the holder sits inside it.
    var debugSectionCropFrame: NSRect { sectionClip.frame }
    var debugSectionClipHidden: Bool { sectionClip.isHidden }
    var debugSectionClipMasks: Bool { sectionClip.layer?.masksToBounds == true }
    var debugSectionHolderFrame: NSRect { holder?.frame ?? .zero }
    var debugSectionHolderInClip: Bool { holder?.superview === sectionClip }
    var debugSectionLayoutSize: CGSize { sectionLayoutSize ?? .zero }
    var debugGroundColor: NSColor { ground }
    var debugLoadingCard: LoadingCardView? { loadingCard }
    /// The swipe's stage while one shows.
    var debugSwipeStage: SwipeStageView? { swipeStage.superview === clip ? swipeStage : nil }
    /// The page's own layer offset, as the swipe moved it.
    var debugSwipePageX: CGFloat { holder?.layer?.affineTransform().tx ?? 0 }
    /// Whether the page that leaves still shows: any of its layers visible.
    var debugSwipeLeavingPageShows: Bool { swipeMoving.contains { $0.opacity > 0 && !$0.isHidden } }
    /// The stage's frame in the card's clip, and the clip's bounds.
    var debugSwipeStageFrame: (stage: NSRect, clip: NSRect) { (swipeStage.frame, clip.bounds) }
    /// Whether the stage lies under the page's holder.
    var debugSwipeStageUnderPage: Bool {
        guard let holder, let stage = clip.subviews.firstIndex(of: swipeStage), let page = clip.subviews.firstIndex(of: holder) else { return false }
        return stage < page
    }
    #endif

    /// Puts a web view in the card, in its holder. The new one goes in before the old one leaves, so nothing flickers.
    func show(_ newWebView: WKWebView?, placeholderImage: NSImage? = nil) {
        // A page again: remove the shown-elsewhere placeholder.
        if newWebView != nil, elsewhere != nil { showElsewhere(nil) }
        guard newWebView !== webView else { return }
        // End any swipe on the outgoing page so its holder is reset.
        dropSwipe()
        let old = webView, oldHolder = holder
        let owner = (newWebView as? BrowserWebView)?.owner
        // A tab's page comes in the tab's own holder, with whatever is docked beside it.
        let newHolder = owner?.pageHolder
        if let newHolder {
            // A page the edge preview has borrowed stays in the preview, at its size, until it is given back.
            let lent = (newHolder.window?.windowController as? MiniWindowController)?.isBorrowingPage == true
            if sectionLayoutSize != nil || sectionCrop != nil {
                // A section puts its fixed-layout holder inside the strict clipped box; `layout()` places it.
                if newHolder.superview !== sectionClip {
                    newHolder.removeFromSuperview()
                    sectionClip.addSubview(newHolder)
                }
                newHolder.onDockedRoomChange = nil
                sectionClip.isHidden = false
                needsLayout = true
            } else if !lent {
                let top = contentTop
                let content = underFileHeader(NSRect(x: 0, y: 0, width: clip.bounds.width, height: clip.bounds.height - top))
                let fit = Self.pageFit(content: content, size: pageSize, docked: newHolder.dockedRoom, scales: Self.canScale(newWebView))
                newHolder.frame = fit.frame
                Self.apply(scale: fit.scale, to: newWebView)
                newHolder.autoresizingMask = pageSize == nil ? [.width, .height] : []
                // The Web Inspector docking beside a page with a size of its own makes room for itself.
                newHolder.onDockedRoomChange = { [weak self] in self?.needsLayout = true }
            }
            if sectionLayoutSize == nil, sectionCrop == nil, newHolder.superview !== clip, !lent {
                // Its last picture, else its color, stands in until WebKit has drawn it, so the switch doesn't wait on the page.
                let covered = newHolder.cover(for: owner, in: window) != nil
                clip.addSubview(newHolder, positioned: .below, relativeTo: placeholder)
                if covered { newHolder.uncoverWhenDrawn() }
            }
        }
        webView = newWebView
        holder = newHolder
        // The old page's holder goes, unless it's this one again (its tab has a new page) or another card has it by now.
        // One whose video is in full screen stays until that ends: WebKit puts the page back in it then, and taken
        // out now, the full screen would be left without it.
        // The page that left is whoever shows it next's to size, filling its place as ever.
        if let oldHolder, oldHolder !== newHolder {
            oldHolder.onDockedRoomChange = nil
            oldHolder.autoresizingMask = [.width, .height]
            // At its own scale again wherever it's shown next (the mini player, another window).
            if old !== newWebView { Self.apply(scale: 1, to: old) }
        }
        if let oldHolder, oldHolder !== newHolder, oldHolder.superview === clip || oldHolder.superview === sectionClip {
            if let old, old.fullscreenState != .notInFullscreen {
                fullScreenWatch = old.observe(\.fullscreenState) { [weak self] page, _ in
                    // WebKit puts the page back as its full screen finishes: looked at once it has.
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.pageLeftFullScreen(page) } }
                }
            } else {
                oldHolder.removeFromSuperview()
            }
        }
        documentToken = owner?.changed.observe { [weak self] change in
            switch change {
            case .pdf, .settings:
                self?.refreshDocument()
                self?.refreshGround()
            case .themeColor, .darkPage: self?.refreshGround()
            default: break
            }
        }
        refreshDocument()
        placeholder.image = placeholderImage
        placeholder.isHidden = placeholderImage == nil
        // The page that left has its own ground back, whoever shows it next; the one that came has this card's.
        Self.paintGround(of: old, nil)
        refreshGround()
    }

    // MARK: An AI app's strip (#631)

    /// The strip of an AI app using the shown page, at the card's top under the band and the header.
    private(set) var aiStrip: AIUseStripView?
    /// Holds the strip, cut to its room, so it slides in from under the card's top edge.
    private let stripHolder = NSView()
    /// The room the strip takes: the page starts under it.
    private(set) var aiStripRoom: CGFloat = 0 {
        didSet { if aiStripRoom != oldValue { onTopRoom?(stripSlide, Tokens.Motion.Role.drawer.timing) } }
    }
    /// The room a file's bar takes at the page's top, a split pane's strip over it counted in; 0 with no such bar, and
    /// under Reader, which covers it.
    var fileBarRoom: CGFloat {
        guard overlay == nil, let bar = (webView as? BrowserWebView)?.owner?.fileBarHeight, bar > 0 else { return 0 }
        return (headerOnCard ? PaneHeaderView.height : 0) + bar
    }
    /// The room taken at the page's top by its split strip, a file's bar and an AI app's strip: what floats over the page
    /// starts under it.
    var topRoom: CGFloat { aiStripRoom + barsRoom }
    private var barsRoom: CGFloat { max(headerOnCard ? PaneHeaderView.height : 0, fileBarRoom) }
    private var toldBarsRoom: CGFloat = 0
    /// Told when the strip's or a file bar's room changes, with the slide it changes over (nil: at once), for what
    /// sits under them.
    var onTopRoom: ((TimeInterval?, CAMediaTimingFunction) -> Void)?
    private var stripSlide: TimeInterval?
    /// An AI app is at work in the shown page.
    var isUsedByApp = false { didSet { if isUsedByApp != oldValue { refreshColors() } } }

    /// Puts the strip at the card's top, or takes it away; the page slides down or up with it.
    /// `tab`: whose strip it is; another tab's comes and goes at once, with its page.
    func showAIUse(_ state: AIUseStripView.State?, for tab: UUID? = nil, stop: (() -> Void)? = nil, takeBack: (() -> Void)? = nil) {
        let samePage = tab == stripTab
        stripTab = tab
        guard let state else { hideAIStrip(animated: samePage); return }
        let strip: AIUseStripView
        var arriving = false
        if let current = aiStrip {
            strip = current
            if current.isLeaving {
                current.isLeaving = false
                current.layer?.removeAllAnimations()
                current.alphaValue = 1
                arriving = aiStripRoom == 0
            }
        } else {
            strip = AIUseStripView()
            aiStrip = strip
            stripHolder.addSubview(strip)
            arriving = true
        }
        strip.stopButton.onClick = { _ in stop?() }
        strip.takeBackButton.onClick = { _ in takeBack?() }
        let announces = arriving || strip.state?.spoken != state.spoken
        strip.show(state)
        if announces {
            Announcement.post(state.spoken, priority: .medium)
            #if DEBUG
            Self.debugAnnouncements.append(state.spoken)
            #endif
        }
        if arriving { moveStrip(in: true, animated: samePage) }
    }

    private func hideAIStrip(animated: Bool) {
        guard let strip = aiStrip, !strip.isLeaving else { return }
        strip.isLeaving = true
        moveStrip(in: false, animated: animated)
    }
    private var stripTab: UUID?
    #if DEBUG
    static var debugAnnouncements: [String] = []
    #endif

    /// The page's own views in the clip, which move with the strip.
    private var pageViews: [NSView] {
        [holder, loadingCard, placeholder, elsewhere, overlay, fileHeader].compactMap { $0 }.filter { $0.superview === clip }
    }

    /// Slides the strip and the page together on the drawer's curve; with Reduce Motion the strip fades and the page
    /// takes its place at once.
    private func moveStrip(in arriving: Bool, animated: Bool) {
        guard let strip = aiStrip else { return }
        let room = AIUseStripView.height
        let role = Tokens.Motion.Role.drawer
        let duration = role.duration(entering: arriving)
        let gone: @MainActor () -> Void = { [weak self, weak strip] in
            guard let self, let strip, strip.isLeaving, strip === self.aiStrip else { return }
            strip.removeFromSuperview()
            self.aiStrip = nil
            self.aiStripRoom = 0
            self.needsLayout = true
        }
        let finish: (@MainActor () -> Void)? = arriving ? nil : gone
        guard animated, window != nil, duration > 0 else {
            // With its page at once: a slide still under way stops where it ends.
            (pageViews + [strip]).forEach { $0.layer?.removeAnimation(forKey: "aiStrip") }
            aiStripRoom = arriving ? room : 0
            if !arriving { gone() }
            needsLayout = true
            return
        }
        if Tokens.Motion.reduceMotion {
            if arriving {
                aiStripRoom = room
                needsLayout = true
                layoutSubtreeIfNeeded()
                strip.alphaValue = 0
            }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = duration
                context.timingFunction = Tokens.Motion.easeOut
                strip.animator().alphaValue = arriving ? 1 : 0
            }, completionHandler: Tokens.Motion.completion(finish))
            return
        }
        stripSlide = duration
        aiStripRoom = arriving ? room : 0
        stripSlide = nil
        needsLayout = true
        layoutSubtreeIfNeeded()
        // The clip counts up from its bottom: up is +y. The page starts where it was and glides to its new place.
        CATransaction.begin()
        CATransaction.setCompletionBlock(Tokens.Motion.completion(finish))
        for view in pageViews {
            let animation = CABasicAnimation(keyPath: "transform.translation.y")
            animation.fromValue = arriving ? room : -room
            animation.toValue = 0
            animation.duration = duration
            animation.timingFunction = role.timing
            view.layer?.add(animation, forKey: "aiStrip")
        }
        let slide = CABasicAnimation(keyPath: "transform.translation.y")
        slide.fromValue = arriving ? room : 0
        slide.toValue = arriving ? 0 : room
        slide.duration = duration
        slide.timingFunction = role.timing
        slide.fillMode = .forwards
        slide.isRemovedOnCompletion = arriving
        strip.layer?.add(slide, forKey: "aiStrip")
        CATransaction.commit()
    }

    /// A page's full screen ended: WebKit put it back in its holder. Left here behind the page now shown, that holder
    /// goes, rather than staying under it with its page still on screen to itself.
    func pageLeftFullScreen(_ page: WKWebView) {
        guard page.fullscreenState == .notInFullscreen else { return }
        fullScreenWatch = nil
        if let left = page.superview, left !== holder, left.superview === clip || left.superview === sectionClip { left.removeFromSuperview() }
        needsLayout = true
    }

    /// The room a page has under a file's bar, when it has one. The clip counts from its bottom.
    private func underFileHeader(_ content: NSRect) -> NSRect {
        guard fileHeader != nil else { return content }
        return NSRect(x: content.minX, y: content.minY, width: content.width, height: max(0, content.height - FileHeaderView.height))
    }

    private func fileHeaderFrame(in content: NSRect) -> NSRect {
        NSRect(x: content.minX, y: content.maxY - FileHeaderView.height, width: content.width, height: FileHeaderView.height)
    }

    /// Puts the shown tab's file bar over its page, or takes it away; the page is laid out again under it.
    private func refreshFileHeader() {
        let bar = (webView as? BrowserWebView)?.owner?.fileHeader
        guard bar !== fileHeader else { return }
        if let fileHeader, fileHeader.superview === clip { fileHeader.removeFromSuperview() }
        fileHeader = bar
        if let bar {
            bar.autoresizingMask = [.width, .minYMargin]
            bar.frame = fileHeaderFrame(in: NSRect(x: 0, y: 0, width: clip.bounds.width, height: max(0, clip.bounds.height - contentTop)))
            if let holder, holder.superview === clip { clip.addSubview(bar, positioned: .above, relativeTo: holder) } else { clip.addSubview(bar, positioned: .below, relativeTo: placeholder) }
        }
        needsLayout = true
    }

    private func tellBarsRoom() {
        let room = barsRoom
        guard room != toldBarsRoom else { return }
        toldBarsRoom = room
        onTopRoom?(nil, Tokens.Motion.Role.drawer.timing)
    }

    /// Puts the shown tab's PDF viewer (or Settings) over its page, or takes it away. Typing goes to it, as it did to
    /// the page.
    private func refreshDocument() {
        refreshFileHeader()
        tellBarsRoom()
        let owner = (webView as? BrowserWebView)?.owner
        let viewer: NSView? = owner?.pdfViewer ?? owner?.quickLookViewer ?? owner?.settingsView
        guard viewer !== document else { return }
        if let document, document.superview === clip || document.superview === surface {
            // Typing was in the viewer going away: it goes back to the page rather than nowhere.
            if let window, let responder = window.firstResponder as? NSView, responder.isDescendant(of: document) {
                window.makeFirstResponder(webView)
            }
            document.removeFromSuperview()
        }
        document = viewer
        guard let viewer, let webView, let holder else { return }
        seat(viewer, over: holder)
        if let window, window.firstResponder === webView { window.makeFirstResponder((viewer as? PDFViewerView)?.pdfView ?? viewer) }
    }

    /// Puts a document where it's drawn over the page. Typing in it goes on when it's only changing places.
    private func seat(_ viewer: NSView, over holder: NSView) {
        let responder = window?.firstResponder as? NSView
        let typing = responder.flatMap { responder in responder.isDescendant(of: viewer) ? responder : nil }
        // The page's whole room, whatever the page's own size is: a page at a size of its own has a holder
        // smaller than that. Laid out again with the card.
        let room = NSRect(x: 0, y: 0, width: clip.bounds.width, height: max(0, clip.bounds.height - contentTop))
        needsLayout = true
        viewer.autoresizingMask = [.width, .height]
        if glides(viewer) {
            viewer.frame = room.offsetBy(dx: 0, dy: contentTop)
            surface.addSubview(viewer, positioned: .above, relativeTo: clip)
        } else {
            viewer.frame = room
            clip.addSubview(viewer, positioned: .above, relativeTo: holder)
        }
        if let typing, window?.firstResponder !== typing { window?.makeFirstResponder(typing) }
    }

    func hidePlaceholder() {
        guard !placeholder.isHidden else { return }
        placeholder.isHidden = true
        placeholder.image = nil
    }

    /// Placeholder for a page shown in another sharing window (#162), with a Show Here button.
    private var elsewhere: ShownElsewhereView?
    /// The tab whose page is in another window, while the placeholder shows.
    private(set) weak var shownElsewhere: Tab?

    /// Shows that this tab's page is in another window (nil: show pages again). `showHere` moves it here.
    func showElsewhere(_ tab: Tab?, showHere: (() -> Void)? = nil) {
        shownElsewhere = tab
        guard tab != nil else {
            elsewhere?.removeFromSuperview()
            elsewhere = nil
            return
        }
        if let holder, holder.superview !== clip, holder.superview !== sectionClip {
            // Already in the other window's card: just release it; its size and background are the other card's now.
            webView = nil
            self.holder = nil
            documentToken = nil
            refreshDocument()
            refreshGround()
        } else {
            show(nil)
        }
        let view = elsewhere ?? ShownElsewhereView()
        if elsewhere == nil {
            view.frame = NSRect(x: 0, y: 0, width: clip.bounds.width, height: max(0, clip.bounds.height - contentTop))
            view.autoresizingMask = [.width, .height]
            if header.superview === clip { clip.addSubview(view, positioned: .below, relativeTo: stripHolder) } else { clip.addSubview(view) }
            elsewhere = view
        }
        view.showHere.onClick = { _ in showHere?() }
    }
}

/// Placeholder for a page shown in another window (#162): the card background, "Shown in another window" and Show Here.
/// No page snapshot: its content would clash with the text.
final class ShownElsewhereView: NSView {
    private let ground = ColorView(color: Tokens.Color.cardBackground)
    private let message = Label(String(localized: "Shown in another window", comment: "Over a tab's picture, in place of its page, when another window has that page on screen."),
                                font: Tokens.Font.title(), color: Tokens.Color.textPrimary)
    let showHere = PillButton(title: String(localized: "Show Here", comment: "Button over a tab's picture that brings its page from the other window it's shown in to this one."),
                              style: .prominent)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        message.alignment = .center
        [ground, message, showHere].forEach { addSubview($0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(message.stringValue)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        ground.frame = bounds
        let height = message.lineHeight
        let button = NSSize(width: showHere.fittingWidth, height: Tokens.Page.controlHeight)
        let total = height + Tokens.Space.x4 + button.height
        let top = ((bounds.height + total) / 2).rounded()
        message.frame = NSRect(x: Tokens.Space.x4, y: top - height, width: max(0, bounds.width - Tokens.Space.x8), height: height)
        showHere.frame = NSRect(x: ((bounds.width - button.width) / 2).rounded(), y: top - total, width: button.width, height: button.height)
    }
}

private extension CACornerMask {
    static let all: CACornerMask = [.layerMinXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMinYCorner, .layerMaxXMaxYCorner]
}
