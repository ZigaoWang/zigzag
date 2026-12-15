import Foundation
import Testing
@testable import Zigzag

/// The command bar search index, query memo and host index keep the same rows and completion as the library scan.
@MainActor
struct CommandBarSearchIndexTests {
    @Test func commitBumpsGenerationAndRemoteApplySyncedReachesCommit() {
        let library = Library.shared
        let before = library.snapshot
        defer { library.restore(before) }

        let start = library.changeGeneration
        _ = library.addBookmark(url: URL(string: "https://generation.example/one")!, title: "Generation one",
                                to: library.spaces[0].id)
        let afterLocal = library.changeGeneration
        #expect(afterLocal > start)

        var remote = library.contents
        remote.spaces[0].name += " synced"
        library.applySynced(remote)
        #expect(library.changeGeneration > afterLocal)

        let afterSynced = library.changeGeneration
        library.applySynced(remote)
        #expect(library.changeGeneration == afterSynced)
    }
}
