import Testing
@testable import Cicada

@Suite struct TranscriptPartialTests {
    @Test func hidesWhenNotLiveOrEmpty() {
        #expect(!TranscriptPartial.shows("hello", live: false, after: nil))
        #expect(!TranscriptPartial.shows("   ", live: true, after: nil))
        #expect(!TranscriptPartial.shows("…", live: true, after: nil))
    }

    @Test func showsFreshDraft() {
        #expect(TranscriptPartial.shows("hello there", live: true, after: nil))
        #expect(TranscriptPartial.shows("hello there", live: true, after: "previous sentence"))
    }

    @Test func hidesDraftThatDuplicatesTheLastLine() {
        let last = "Revenue grew by twelve percent."
        #expect(!TranscriptPartial.shows(last, live: true, after: last))
        #expect(!TranscriptPartial.shows("Revenue grew", live: true, after: last))
        #expect(!TranscriptPartial.shows(
            "Revenue grew by twelve percent. And next",
            live: true,
            after: last
        ))
    }

    @Test func draftOnlySourceDoesNotIncludeThePreviousFinal() {
        let last = "Revenue grew by twelve percent."
        let draft = "We will expand next quarter"
        let joined = [last, draft].joined(separator: " ")
        #expect(!TranscriptPartial.shows(joined, live: true, after: last))
        #expect(TranscriptPartial.shows(draft, live: true, after: last))
    }
}
