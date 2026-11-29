import Foundation
import Testing
@testable import Zigzag

/// The browser a package was built for, as its record keeps it: every record written before Safari extensions
/// existed is Chrome's, and a Safari one keeps its kind when it's read again.
struct ExtensionKindTests {
    /// A record from before `kind` existed reads as Chrome's, not as no kind at all.
    @Test func aRecordWrittenBeforeKindsExistedIsChrome() throws {
        let written = Data(#"{"version":"1.2","unpackedPath":"/Applications/StopTheMadness Pro.app/Contents/MacOS/StopTheMadness Chrome.app/Contents/Resources/chromium"}"#.utf8)
        let package = try JSONDecoder().decode(ExtensionStore.Package.self, from: written)
        #expect(package.kind == "chromium")
        #expect(ExtensionKind(rawValue: package.kind) == .chromium)
    }

    /// A Safari extension's record stores and reads back "safari".
    @Test func safariRoundTrips() throws {
        let written = Data(#"{"version":"1.0","unpackedPath":"/Applications/StopTheMadness Pro.app/Contents/PlugIns/StopTheMadness Pro for Web Apps.appex","kind":"safari"}"#.utf8)
        let package = try JSONDecoder().decode(ExtensionStore.Package.self, from: written)
        #expect(package.kind == "safari")
        #expect(ExtensionKind(rawValue: package.kind) == .safari)

        let again = try JSONDecoder().decode(ExtensionStore.Package.self, from: try JSONEncoder().encode(package))
        #expect(again.kind == "safari")
        let fields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(package)) as? [String: Any])
        #expect(fields["kind"] as? String == "safari")
    }
}
