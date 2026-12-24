import Testing
import UniformTypeIdentifiers
@testable import Zigzag

/// The files a page's upload field lets you choose, from its accept list.
@MainActor struct FilePickerTypesTests {
    private func takes(_ name: String, _ types: [UTType]?) -> Bool {
        guard let types else { return true }
        guard let type = UTType(filenameExtension: (name as NSString).pathExtension) else { return false }
        return types.contains { type.conforms(to: $0) }
    }

    @Test func aGroupOfTypesTakesEachOfThem() {
        let text = PageDialogs.acceptedTypes(mimeTypes: ["text/*"], extensions: [".pdf"])
        for name in ["a.txt", "a.csv", "a.html", "a.pdf"] { #expect(takes(name, text), "\(name)") }
        #expect(!takes("a.png", text))
        let pictures = PageDialogs.acceptedTypes(mimeTypes: ["image/*"], extensions: [])
        #expect(takes("a.png", pictures) && !takes("a.pdf", pictures))
    }

    @Test func aTypeMacOSDoesNotKnowLetsAnyFileBeChosen() {
        #expect(PageDialogs.acceptedTypes(mimeTypes: ["image/*", "application/*"], extensions: []) == nil)
        #expect(PageDialogs.acceptedTypes(mimeTypes: ["video/mov"], extensions: []) == nil)
        #expect(PageDialogs.acceptedTypes(mimeTypes: ["*/*"], extensions: [".png"]) == nil)
        #expect(PageDialogs.acceptedTypes(mimeTypes: [], extensions: []) == nil)
    }

    @Test func aListOfKnownTypesStillNarrows() {
        let types = PageDialogs.acceptedTypes(mimeTypes: ["application/pdf"], extensions: [".csv", "zzunknown"])
        #expect(takes("a.pdf", types) && takes("a.csv", types) && takes("a.zzunknown", types))
        #expect(!takes("a.png", types))
    }
}
