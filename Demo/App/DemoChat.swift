// The conversation the demo makes up: messages that were there, older ones read page by page
// as the beginning comes near, an answer written piece by piece to whatever is sent, and a few
// names to take after a slash. It talks to nothing.
import BengAIChatCore
import Foundation
import Observation

/// A name that can be taken after a slash, and what the demo answers when it is sent.
struct DemoCommand: SlashCandidate, Equatable, Sendable {
    let name: String
    var aliases: [String] = []
    let summary: String
}

struct DemoMessage: Equatable, Identifiable, Sendable {
    enum Author: Sendable { case user, agent }
    let id: Int
    let author: Author
    var text: String
}

@MainActor
@Observable
final class DemoChat {
    private(set) var messages: [DemoMessage] = []
    /// The answer being written, nil while none is.
    private(set) var writing: String?
    /// How many pages of older messages are left to read.
    private(set) var olderPages = 3
    private(set) var readingOlder = false
    /// Counts the messages sent from here.
    private(set) var sends = 0
    private(set) var draft = ""
    private(set) var completion = SlashCompletion()
    private var nextId = 1000
    private var firstId = 1000

    let commands = [
        DemoCommand(name: "table", summary: "A table wider than the message"),
        DemoCommand(name: "code", aliases: ["swift"], summary: "A long code block"),
        DemoCommand(name: "long", summary: "A long answer, written slowly"),
        DemoCommand(name: "list", summary: "Lists, tasks and a quote"),
    ]

    init() {
        messages = [
            message(.user, "What can these parts draw?"),
            message(.agent, Self.overview),
            message(.user, "/table"),
            message(.agent, Self.table),
            message(.user, "/code"),
            message(.agent, Self.code),
        ]
    }

    private func message(_ author: DemoMessage.Author, _ text: String) -> DemoMessage {
        nextId += 1
        return DemoMessage(id: nextId, author: author, text: text)
    }

    // MARK: The field

    /// The candidates for the name being typed, nil while none is typed or they were closed.
    var candidates: [SlashMatch<DemoCommand>]? {
        completion.typing(text: draft).map { SlashCompletion.matches(commands, query: $0.query) }
    }

    func edit(_ text: String, caret: Int) {
        completion.edited(before: draft, after: text, caret: caret)
        draft = text
    }

    func move(caret: Int) {
        completion.moved(text: draft, caret: caret)
    }

    func take(_ name: String) {
        guard candidates?.contains(where: { $0.name == name }) == true, let text = completion.take(name, text: draft) else { return }
        draft = text
    }

    func closeCandidates() {
        completion.close(text: draft)
    }

    var canSend: Bool {
        writing == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Sending and reading

    func send() {
        guard canSend else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        messages.append(message(.user, text))
        draft = ""
        completion = SlashCompletion()
        sends += 1
        let answer = Self.answer(to: text)
        writing = ""
        Task {
            // A few characters at a time, as an answer arrives from a model.
            var written = ""
            var rest = Substring(answer)
            while !rest.isEmpty {
                let piece = rest.prefix(6)
                rest = rest.dropFirst(piece.count)
                written += piece
                writing = written
                try? await Task.sleep(for: .milliseconds(30))
            }
            writing = nil
            messages.append(message(.agent, answer))
        }
    }

    /// Reads a page of older messages, a moment later.
    func readOlder() {
        guard olderPages > 0, !readingOlder else { return }
        readingOlder = true
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            var page: [DemoMessage] = []
            for number in 0..<10 {
                firstId -= 2
                page.insert(DemoMessage(id: firstId + 1, author: .agent, text: "An older answer, number \(olderPages)-\(10 - number). " + String(repeating: "It goes on for a while. ", count: 1 + (number * 7) % 9)), at: 0)
                page.insert(DemoMessage(id: firstId, author: .user, text: "An older question, number \(olderPages)-\(10 - number)?"), at: 0)
            }
            messages.insert(contentsOf: page, at: 0)
            olderPages -= 1
            readingOlder = false
        }
    }

    // MARK: What the demo says

    private static func answer(to text: String) -> String {
        switch text.split(separator: " ").first {
        case "/table": table
        case "/code", "/swift": code
        case "/list": list
        case "/long": (1...12).map { "## Part \($0)\n\n" + String(repeating: "A long answer goes on, sentence after sentence. ", count: 6) }.joined(separator: "\n\n")
        default: "You wrote:\n\n> \(text.replacingOccurrences(of: "\n", with: "\n> "))\n\nType `/` for what else there is to see."
        }
    }

    private static let overview = """
    # Markdown, as an agent writes it

    Paragraphs with **strong**, *emphasised* and `inline code`, and [links](https://www.swift.org).

    - Lists, and lists in lists
      - like this one
    - [x] Tasks that are done
    - [ ] and tasks that are not

    > A quote stands back.

    Type `/` in the field for more.
    """

    private static let list = """
    1. First
    2. Second
       - with a list inside
       - of two items
    3. Third

    - [x] Read the message
    - [ ] Answer it

    > A quote,
    > over two lines.

    ---

    And a rule above this line.
    """

    private static let table = """
    A table scrolls sideways where it is wider than the message, and a scroll up or down over it moves the conversation:

    | Name | Value | What it is | More | And more | And still more |
    |---|---:|---|---|---|---|
    | alpha | 1 | The first of them | A cell with a longer text that wraps at the limit of a cell's width | more | still more |
    | beta | 22 | The second | **strong** and `code` | more | still more |
    | gamma | 333 | The third | — | more | still more |
    """

    private static let code = """
    A code block scrolls sideways, and up and down past its limit:

    ```swift
    \((1...40).map { "let value\($0) = compute(first: \($0), second: \($0 * 2), third: \"a long argument that makes this line wider than the message\")" }.joined(separator: "\n"))
    ```
    """
}
