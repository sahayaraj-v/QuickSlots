import Testing
@testable import QuickSlots

@Suite("FuzzyMatcher")
struct FuzzyMatcherTests {
    private struct Item {
        let name: String
    }

    @Test("Empty query preserves original order")
    func emptyQueryPreservesOriginalOrder() {
        let items = [Item(name: "Xcode"), Item(name: "Safari"), Item(name: "Notes")]
        let filtered = FuzzyMatcher.filter(items, query: "", keyPath: \.name)
        #expect(filtered.map(\.name) == ["Xcode", "Safari", "Notes"])
    }

    @Test("Subsequence matching is case-insensitive")
    func subsequenceMatchingIsCaseInsensitive() {
        #expect(FuzzyMatcher.score(query: "vsc", candidate: "Visual Studio Code") != nil)
        #expect(FuzzyMatcher.score(query: "SAF", candidate: "Safari") != nil)
        #expect(FuzzyMatcher.score(query: "xyz", candidate: "Safari") == nil)
        #expect(FuzzyMatcher.score(query: "safaris", candidate: "Safari") == nil)
    }

    @Test("Prefix match outranks scattered subsequence")
    func prefixMatchOutranksScatteredSubsequence() {
        let items = [
            Item(name: "System Settings"),
            Item(name: "Safari"),
            Item(name: "Messages"),
        ]
        let filtered = FuzzyMatcher.filter(items, query: "sa", keyPath: \.name)
        #expect(filtered.first?.name == "Safari")
    }

    @Test("Word-boundary acronym matches correctly")
    func wordBoundaryAcronymMatching() {
        let items = [
            Item(name: "Activity Monitor"),
            Item(name: "App Store"),
            Item(name: "Visual Studio Code"),
        ]
        let filtered = FuzzyMatcher.filter(items, query: "vsc", keyPath: \.name)
        #expect(filtered.map(\.name) == ["Visual Studio Code"])
    }
}
