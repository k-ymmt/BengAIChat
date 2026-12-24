import Testing
@testable import BengAIChatCore

@Suite("A text as a key")
struct SpelledTests {
    /// One letter spelled two ways: one code point, and a base with a combining mark.
    private let composed = "caf\u{00E9}"
    private let combining = "cafe\u{0301}"

    @Test("keeps what belongs to a text under that text as it is spelled, not under another spelling of its letters")
    func spelled() {
        // A `String` as a key takes the two for one text.
        #expect([composed: 1][combining] == 1)
        var kept = [Spelled(composed): "composed"]
        #expect(kept[Spelled(combining)] == nil)
        kept[Spelled(combining)] = "combining"
        #expect(kept.count == 2)
        #expect(kept[Spelled(composed)] == "composed")
        #expect(kept[Spelled(String(composed))] == "composed")
    }
}
