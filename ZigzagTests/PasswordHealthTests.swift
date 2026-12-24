import Foundation
import Testing
@testable import Zigzag

struct PasswordHealthTests {
    @Test func weak() {
        for text in ["123456", "Password1!", "abc", "aaaaaaaaaaaa", "sunshine", "qwerty2024"] {
            #expect(PasswordHealth.isWeak(SecretString(text)), "\(text.count)-character sample should be weak")
        }
    }

    @Test func strong() {
        #expect(!PasswordHealth.isWeak(PasswordGenerator.generate()))
        #expect(!PasswordHealth.isWeak(SecretString("correct-horse-battery-staple")))
    }

    @Test func reusedAcrossSitesOnly() throws {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let github = try #require(Origin(URL(string: "https://github.com")))
        let apple = try #require(Origin(URL(string: "https://apple.com")))
        let groups = PasswordHealth.reused([
            (a, github, SecretString("same-one")), (b, apple, SecretString("same-one")),
            (c, github, SecretString("other")), (d, github, SecretString("other")),
        ])
        #expect(groups.count == 1)
        #expect(Set(groups[0]) == [a, b])
    }

    /// One account saved on several addresses of its site isn't reuse; another site or service with its password is (#1057).
    @Test func oneSitesAddressesArentReuse() throws {
        func reuses(_ addresses: String...) throws -> Bool {
            try !PasswordHealth.reused(addresses.map { (UUID(), try #require(Origin(URL(string: $0))), SecretString("same-one")) }).isEmpty
        }
        #expect(try !reuses("https://www.netflix.com", "https://netflix.com", "http://netflix.com", "https://accounts.netflix.com"))
        #expect(try reuses("https://www.netflix.com", "https://netflix.com", "https://apple.com"))
        #expect(try reuses("https://alice.github.io", "https://bob.github.io"))
        #expect(try reuses("http://192.168.1.2:5000", "http://192.168.1.2"))
    }
}
