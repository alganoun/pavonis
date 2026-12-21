import HerdrCore
import Testing

@testable import Pavonis

@Suite struct LastShownTests {
    /// A check with a home folder or a core of its own must not change what the user finds again.
    @Test func eachHomeAndEachCoreHasItsFile() {
        func path(_ home: String, _ session: String) -> String {
            LastShown.file(for: .named(session), ["HOME": home]).path
        }
        #expect(
            path("/tmp/one", "pavonis") == "/tmp/one/Library/Application Support/Pavonis/Last shown/pavonis.json")
        #expect(path("/tmp/one", "pavonis") != path("/tmp/two", "pavonis"))
        #expect(path("/tmp/one", "pavonis") != path("/tmp/one", "other"))
    }
}
