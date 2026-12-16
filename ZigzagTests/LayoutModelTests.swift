import Foundation
import Testing
@testable import Zigzag

/// The shared layout model (#707): each choice defaults to the browser's usual value, round-trips through a suite
/// of its own, and reads the legacy keys existing settings already wrote.
struct LayoutModelTests {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "LayoutModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test func barPlacementDefaultsToTopAndRoundTrips() {
        withDefaults { defaults in
            #expect(BarPlacement.allCases == [.top, .bottom])
            #expect(BarPlacement.stored(in: defaults) == .top)
            BarPlacement.bottom.store(in: defaults)
            #expect(BarPlacement.stored(in: defaults) == .bottom)
            BarPlacement.top.store(in: defaults)
            #expect(BarPlacement.stored(in: defaults) == .top)
            defaults.set("sideways", forKey: BarPlacement.defaultsKey)
            #expect(BarPlacement.stored(in: defaults) == .top)
        }
    }

    @Test func sidebarEdgeDefaultsLeadingAndRoundTripsThroughItsLegacyKey() {
        withDefaults { defaults in
            #expect(SidebarEdge.allCases == [.leading, .trailing])
            #expect(SidebarEdge.stored(in: defaults) == .leading)
            #expect(SidebarEdge.leading.opposite == .trailing)
            #expect(SidebarEdge.trailing.opposite == .leading)
            #expect(!SidebarEdge.leading.isTrailing && SidebarEdge.trailing.isTrailing)
            // Existing settings stored the right-hand edge as the bool under this key.
            defaults.set(true, forKey: "sidebarOnRight")
            #expect(SidebarEdge.stored(in: defaults) == .trailing)
            SidebarEdge.leading.store(in: defaults)
            #expect(!defaults.bool(forKey: "sidebarOnRight"))
            #expect(SidebarEdge.stored(in: defaults) == .leading)
            SidebarEdge.trailing.store(in: defaults)
            #expect(defaults.bool(forKey: "sidebarOnRight"))
            #expect(SidebarEdge.stored(in: defaults) == .trailing)
        }
    }

    @Test func sidebarOrderDefaultsTopDownAndRoundTrips() {
        withDefaults { defaults in
            #expect(SidebarOrder.allCases == [.topDown, .bottomUp])
            #expect(SidebarOrder.stored(in: defaults) == .topDown)
            SidebarOrder.bottomUp.store(in: defaults)
            #expect(SidebarOrder.stored(in: defaults) == .bottomUp)
            SidebarOrder.topDown.store(in: defaults)
            #expect(SidebarOrder.stored(in: defaults) == .topDown)
            defaults.set("sideways", forKey: SidebarOrder.defaultsKey)
            #expect(SidebarOrder.stored(in: defaults) == .topDown)
        }
    }

    /// Compact is the folded column, and hidden is not a style at all.
    @Test func sidebarStyleDefaultsFullAndRoundTripsThroughItsLegacyKey() {
        withDefaults { defaults in
            #expect(SidebarStyle.allCases == [.full, .compact])
            #expect(SidebarStyle.stored(in: defaults) == .full)
            defaults.set(true, forKey: "SidebarFolded")
            #expect(SidebarStyle.stored(in: defaults) == .compact)
            SidebarStyle.full.store(in: defaults)
            #expect(!defaults.bool(forKey: "SidebarFolded"))
            #expect(SidebarStyle.stored(in: defaults) == .full)
            SidebarStyle.compact.store(in: defaults)
            #expect(defaults.bool(forKey: "SidebarFolded"))
            #expect(SidebarStyle.stored(in: defaults) == .compact)
        }
    }
}
