import Foundation
import Testing
@testable import BengAIChatCore

/// What a field offers while the user types a slash: the name being typed, what is offered
/// for it, the caret, closing the candidates and taking one.
@Suite("What a field offers for a name typed after a slash")
struct SlashCompletionTests {
    private struct Command: SlashCandidate, Equatable {
        var name: String
        var aliases: [String] = []
    }

    private let offered = [
        Command(name: "code-review", aliases: ["review"]), Command(name: "simplify"), Command(name: "clear", aliases: ["reset", "new"]),
        Command(name: "compact"), Command(name: "context"), Command(name: "security-review"),
    ]

    private func typed(_ text: String, _ caret: Int) -> [String]? {
        SlashCompletion.typed(text, caret: caret).map { ["\($0.at)", $0.query] }
    }

    /// The names offered for the name being typed in `text`, nil while none is typed or its candidates are closed.
    private func names(_ text: String, _ completion: SlashCompletion? = nil) -> [String]? {
        (completion ?? SlashCompletion(text: text)).typing(text: text).map { SlashCompletion.matches(offered, for: $0).map(\.candidate.name) }
    }

    @Test("the name being typed is the word the caret stands in, when it begins with a slash at the head or after a space or a line break")
    func name() {
        #expect(typed("/", 1) == ["0", ""])
        #expect(typed("/cle", 4) == ["0", "cle"])
        #expect(typed("please /sim", 11) == ["7", "sim"])
        #expect(typed("first\n/co", 9) == ["6", "co"])
        #expect(typed("和文　/co", 6) == ["3", "co"])
        // Up to the caret: what stands behind it is not part of what was typed.
        #expect(typed("/clear now", 3) == ["0", "cl"])
        // Counted in UTF-16 code units: a letter outside the first plane is two.
        #expect(typed("😀 /co", 6) == ["3", "co"])
    }

    @Test("there is none before the slash, after the word, inside another word, or in a path")
    func noName() {
        #expect(typed("/clear", 0) == nil)
        #expect(typed("/clear ", 7) == nil)
        #expect(typed("a/b", 3) == nil)
        #expect(typed("https://example.com", 19) == nil)
        #expect(typed("/usr/bin", 8) == nil)
        #expect(typed("", 0) == nil)
        #expect(typed("/x", 9) == nil)
    }

    @Test("the ones named so come first, then names and other names that begin with it, then names that have it inside, each in the order given")
    func order() {
        #expect(names("/") == offered.map(\.name))
        #expect(names("/c") == ["code-review", "clear", "compact", "context", "security-review"])
        #expect(names("/re") == ["code-review", "clear", "security-review"])
        #expect(names("/review") == ["code-review", "security-review"])
        #expect(names("/COM") == ["compact"])
        #expect(names("/zzz") == [])
        #expect(names("run /simp") == ["simplify"])
        #expect(SlashCompletion.matches(offered, for: SlashName(at: 0, query: "review")).map(\.exact) == [true, false])
        // Only a name written letter for letter is exact.
        let capital = SlashCompletion.matches(offered, for: SlashName(at: 0, query: "Clear"))
        #expect(capital.map(\.candidate.name) == ["clear"])
        #expect(capital.map(\.exact) == [false])
    }

    @Test("a name is exact only when the word ends at the caret: while more of the word stands after it, there is something to take")
    func exactness() throws {
        /// The names offered with the caret at `caret` in `text`, and whether each is exact.
        func offeredAt(_ text: String, _ caret: Int) throws -> [String: Bool] {
            let name = try #require(SlashCompletion.typed(text, caret: caret))
            return Dictionary(uniqueKeysWithValues: SlashCompletion.matches(offered, for: name).map { ($0.candidate.name, $0.exact) })
        }
        // The whole word is the name: at its end, before a space, before a line break.
        #expect(try offeredAt("/clear", 6) == ["clear": true])
        #expect(try offeredAt("/clear now", 6) == ["clear": true])
        #expect(try offeredAt("/clear\nnow", 6) == ["clear": true])
        #expect(try offeredAt("/clear　now", 6) == ["clear": true])
        // The word goes on after the caret: what was typed is the name, the word is not.
        #expect(try offeredAt("/clearXX", 6) == ["clear": false])
        #expect(try offeredAt("/clear/x", 6) == ["clear": false])
        // By another name too.
        #expect(try offeredAt("/reset", 6) == ["clear": true])
        #expect(try offeredAt("/resetXX", 6) == ["clear": false])
        #expect(SlashCompletion.typed("/clearXX", caret: 6) == SlashName(at: 0, query: "clear", continues: true))
        #expect(SlashCompletion.typed("run /clear now", caret: 10) == SlashName(at: 4, query: "clear", continues: false))
        // Two spellings of one letter are two names, to what is offered and to the name itself.
        let composed = try #require(SlashCompletion.typed("/caf\u{E9}", caret: 5))
        let decomposed = try #require(SlashCompletion.typed("/cafe\u{301}", caret: 6))
        #expect(composed != decomposed)
        #expect(composed == SlashName(at: 0, query: "caf\u{E9}"))
        // Taking it puts the name in the place of the whole word.
        var completion = SlashCompletion()
        completion.moved(text: "/clearXX now", caret: 6)
        #expect(completion.take("clear", text: "/clearXX now") == "/clear now")
        #expect(completion.caret == 7)
    }

    @Test("the caret is where the field says, or where what changed ends when it does not")
    func caret() {
        #expect(SlashCompletion(text: "run /simp").caret == 9)
        var completion = SlashCompletion()
        completion.edited(before: "", after: "/c", caret: nil)
        #expect(completion.caret == 2)
        completion.edited(before: "/c", after: "/co", caret: 3)
        #expect(completion.caret == 3)
        // Typed and deleted in the middle, with no word from the field.
        completion.moved(text: "/co now", caret: 3)
        func after(_ from: SlashCompletion, _ before: String, _ after: String) -> Int {
            var next = from
            next.edited(before: before, after: after, caret: nil)
            return next.caret
        }
        #expect(after(completion, "/co now", "/com now") == 4)
        #expect(after(completion, "/co now", "/c now") == 2)
        // Deleted forward: the caret stays.
        var forward = completion
        forward.moved(text: "abc", caret: 1)
        #expect(after(forward, "abc", "ac") == 1)
        // The whole text replaced.
        #expect(after(completion, "/co now", "") == 0)
        // Never outside the text.
        var outside = completion
        outside.moved(text: "/co", caret: 99)
        #expect(outside.caret == 3)
        outside.moved(text: "/co", caret: -1)
        #expect(outside.caret == 0)
    }

    @Test("no name is being typed once the caret leaves it")
    func leaves() {
        func at(_ caret: Int) -> [String]? {
            var completion = SlashCompletion(text: "/co now")
            completion.moved(text: "/co now", caret: caret)
            return names("/co now", completion)
        }
        #expect(at(3) == ["code-review", "compact", "context"])
        #expect(at(5) == nil)
        #expect(at(0) == nil)
    }

    @Test("closed candidates stay closed while the caret stands in the same name")
    func closed() {
        var completion = SlashCompletion(text: "/c")
        completion.close(text: "/c")
        #expect(names("/c", completion) == nil)
        completion.edited(before: "/c", after: "/co", caret: 3)
        #expect(names("/co", completion) == nil)
        completion.edited(before: "/co", after: "/c", caret: 2)
        #expect(names("/c", completion) == nil)
    }

    @Test("they open again once the slash is gone, or for another name")
    func opened() {
        var completion = SlashCompletion(text: "/c")
        completion.close(text: "/c")
        completion.edited(before: "/c", after: "", caret: 0)
        completion.edited(before: "", after: "/", caret: 1)
        #expect(names("/", completion)?.count == offered.count)

        completion = SlashCompletion(text: "/c")
        completion.close(text: "/c")
        completion.edited(before: "/c", after: "/c /", caret: 4)
        #expect(names("/c /", completion)?.count == offered.count)
        // Back in the first name: it was left, so it is offered again.
        completion.moved(text: "/c /", caret: 2)
        #expect(names("/c /", completion)?.count == 5)
    }

    @Test("closing does nothing while no name is being typed")
    func closesNothing() {
        var completion = SlashCompletion(text: "hello")
        completion.close(text: "hello")
        #expect(completion == SlashCompletion(text: "hello"))
    }

    @Test("a name taken stands in the place of the name being typed with one space after it, and the caret after the space")
    func taken() {
        var completion = SlashCompletion(text: "/co")
        let text = completion.take("compact", text: "/co")
        #expect(text == "/compact ")
        #expect(completion.caret == 9)
        #expect(completion.typing(text: "/compact ") == nil)
    }

    @Test("it replaces the whole word the caret stands in, and keeps what stands around it")
    func replaces() {
        var middle = SlashCompletion(text: "run /simXX now")
        middle.moved(text: "run /simXX now", caret: 8)
        let inMiddle = middle.take("simplify", text: "run /simXX now")
        #expect(inMiddle == "run /simplify now")
        #expect(middle.caret == 14)
        var line = SlashCompletion(text: "/sim\nnext")
        line.moved(text: "/sim\nnext", caret: 4)
        let inLine = line.take("simplify", text: "/sim\nnext")
        #expect(inLine == "/simplify \nnext")
        #expect(line.caret == 10)
        // Counted in UTF-16 code units, whatever stands before the name.
        var wide = SlashCompletion(text: "😀 /co")
        let afterWide = wide.take("compact", text: "😀 /co")
        #expect(afterWide == "😀 /compact ")
        #expect(wide.caret == 12)
    }

    @Test("nothing is taken, and nothing changes, while no name is being typed")
    func takesNothing() {
        var completion = SlashCompletion(text: "hello")
        let taken = completion.take("clear", text: "hello")
        #expect(taken == nil)
        #expect(completion == SlashCompletion(text: "hello"))
    }

    @Test("taking opens what was closed for the next name")
    func opensNext() {
        let text = "/c /s"
        var completion = SlashCompletion(text: text)
        completion.moved(text: text, caret: 2)
        completion.close(text: text)
        #expect(completion.closedAt == 0)
        completion.moved(text: text, caret: 5)
        let taken = completion.take("simplify", text: text)
        #expect(taken == "/c /simplify ")
        #expect(completion.closedAt == nil)
    }
}
