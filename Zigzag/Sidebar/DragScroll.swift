import AppKit

/// A wheel or trackpad step during a drag: how far the list moves, and where that leaves its clip.
enum DragScroll {
    /// The points a scroll event moves the list. A trackpad's fine scroll comes in pixels; a wheel's line is worth four
    /// points, as it is for the space dots. Sideways movement and no movement are nothing: a horizontal swipe never
    /// scrolls the tree.
    static func step(for event: NSEvent) -> CGFloat {
        let across = abs(event.scrollingDeltaX), down = event.scrollingDeltaY
        guard abs(down) > across, down != 0 else { return 0 }
        return event.hasPreciseScrollingDeltas ? down : down * Tokens.Space.x4
    }

    /// Where the clip's top goes from `current` after `delta`, kept between the top and `limit`.
    nonisolated static func offset(current: CGFloat, delta: CGFloat, limit: CGFloat) -> CGFloat {
        min(max(current - delta, 0), max(0, limit))
    }
}
