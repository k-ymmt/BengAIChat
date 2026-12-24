import BengAIChatCore
import SwiftUI
import Testing
@testable import BengAIChat

@Suite("Which candidate is marked, and what a key does to it")
@MainActor
struct SlashMarkTests {
    private struct Choice: SlashChoice {
        var name: String
        var exact = false
    }

    private let choices = [Choice(name: "table"), Choice(name: "code"), Choice(name: "long")]

    /// A mark kept outside a view, as a `@State` keeps it.
    private final class Kept {
        var mark = SlashMark()
        var binding: Binding<SlashMark> { Binding(get: { self.mark }, set: { self.mark = $0 }) }
    }

    @Test("the first is marked until one is set, and again once the candidates are others")
    func first() {
        var mark = SlashMark()
        #expect(mark.index(in: choices) == 0)
        mark.set(2, in: choices)
        #expect(mark.index(in: choices) == 2)
        #expect(mark.index(in: Array(choices.dropLast())) == 0)
        #expect(mark.index(in: [Choice]()) == 0)
    }

    @Test("the mark is always one of the candidates, whatever it was set to")
    func within() {
        var mark = SlashMark()
        mark.set(-1, in: choices)
        #expect(mark.index(in: choices) == 0)
        mark.set(7, in: choices)
        #expect(mark.index(in: choices) == 2)
    }

    @Test("candidates whose names are spelled otherwise are others")
    func spelled() {
        // One code point, and a base with a combining mark: equal as Strings, two names.
        let composed = [Choice(name: "caf\u{E9}"), Choice(name: "code")]
        let combining = [Choice(name: "cafe\u{301}"), Choice(name: "code")]
        var mark = SlashMark()
        mark.set(1, in: composed)
        #expect(mark.index(in: composed) == 1)
        #expect(mark.index(in: combining) == 0)
    }

    @Test("Down and Up go round, Tab takes the marked one, Return leaves one already typed to the field, Escape closes")
    func keys() {
        let kept = Kept()
        var taken: [String] = []
        var closed = 0
        func press(_ key: SlashKey, _ candidates: [Choice]?) -> Bool {
            key.act(on: candidates, mark: kept.binding, take: { taken.append($0) }, close: { closed += 1 })
        }
        // Nothing shown: every key is the field's.
        #expect(!press(.down, nil))
        #expect(press(.up, choices))
        #expect(kept.mark.index(in: choices) == 2)
        #expect(press(.down, choices))
        #expect(kept.mark.index(in: choices) == 0)
        #expect(press(.down, choices))
        #expect(press(.tab, choices))
        #expect(press(.enter, choices))
        #expect(taken == ["code", "code"])
        // What was typed is the marked one's name already: Return is the field's.
        let exact = [Choice(name: "code", exact: true)]
        #expect(!press(.enter, exact))
        #expect(press(.tab, exact))
        #expect(press(.escape, choices))
        #expect(closed == 1)
        // A mark set outside the candidates takes one of them all the same.
        kept.mark.set(-3, in: choices)
        #expect(press(.tab, choices))
        #expect(taken.last == "table")
    }
}
