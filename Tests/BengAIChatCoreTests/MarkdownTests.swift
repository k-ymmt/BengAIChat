import Foundation
import Testing
@testable import BengAIChatCore

@Suite("An agent's message read as Markdown blocks")
struct MarkdownTests {
    /// The words of a paragraph, a heading or a cell, without their inline Markdown.
    private func words(_ text: AttributedString) -> String { String(text.characters) }

    /// A block's kind and words, nested blocks indented, for comparing a whole message at once.
    private func outline(_ blocks: [Markdown.Block], indent: String = "") -> [String] {
        blocks.flatMap { block -> [String] in
            switch block {
            case .paragraph(let text): ["\(indent)p \(words(text))"]
            case .heading(let level, let text): ["\(indent)h\(level) \(words(text))"]
            case .code(let language, let text): ["\(indent)code \(language ?? "-") \(text)"]
            case .rule: ["\(indent)rule"]
            case .quote(let blocks): ["\(indent)quote"] + outline(blocks, indent: indent + "  ")
            case .table(let table): ["\(indent)table \(table.header.map(words)) \(table.rows.map { $0.map(words) })"]
            case .list(let list):
                list.items.flatMap { item -> [String] in
                    let box = item.checked.map { $0 ? "[x] " : "[ ] " } ?? ""
                    return ["\(indent)\(list.ordered ? "\(item.number)." : "-") \(box)"] + outline(item.blocks, indent: indent + "  ")
                }
            }
        }
    }

    @Test("read headings, paragraphs, quotes, rules and code as blocks")
    func blocks() {
        let text = """
        # 見出し
        本文の一行目
        二行目

        ## 小見出し
        > 引用
        > 続き

        ---

        ```swift
        let x = 1

        let y = 2
        ```
        """
        #expect(outline(Markdown.blocks(text)) == [
            "h1 見出し",
            "p 本文の一行目\n二行目",
            "h2 小見出し",
            "quote",
            "  p 引用\n続き",
            "rule",
            "code swift let x = 1\n\nlet y = 2",
        ])
    }

    @Test("read lists with their numbers, nesting and task boxes")
    func lists() {
        let text = """
        3. 三
        4. 四
           - 入れ子
        - [ ] まだ
        - [x] 済み
        - 普通
        """
        #expect(outline(Markdown.blocks(text)) == [
            "3. ",
            "  p 三",
            "4. ",
            "  p 四",
            "  - ",
            "    p 入れ子",
            "- [ ] ",
            "  p まだ",
            "- [x] ",
            "  p 済み",
            "- ",
            "  p 普通",
        ])
    }

    @Test("take a box for a task's only when it is written as one: not inside code, and before a tab too")
    func boxes() {
        let text = "- `[x]` means done\n- [x]\ttabbed\n- [ ]\topen\n- [x]nothing after\n- [y] no box"
        #expect(outline(Markdown.blocks(text)) == [
            "- ", "  p [x] means done",
            "- [x] ", "  p tabbed",
            "- [ ] ", "  p open",
            "- ", "  p [x]nothing after",
            "- ", "  p [y] no box",
        ])
    }

    @Test("take no box where its letters were written to be shown: after a backslash, as an entity, in strong words, in a link")
    func shownBoxes() {
        let text = """
        - \\[x\\] escaped
        - \\[ ] half escaped
        - [x\\] escaped at its end
        - &#91;x] an entity
        - **[x]** strong
        - [[x] a link](https://example.com)
        - [x] a task
        1. [ ] a numbered task
        > - [X] 引用の中の task
        """
        #expect(outline(Markdown.blocks(text)) == [
            "- ", "  p [x] escaped",
            "- ", "  p [ ] half escaped",
            "- ", "  p [x] escaped at its end",
            "- ", "  p [x] an entity",
            "- ", "  p [x] strong",
            "- ", "  p [x] a link",
            "- [x] ", "  p a task",
            "1. [ ] ", "  p a numbered task",
            "quote", "  - [x] ", "    p 引用の中の task",
        ])
    }

    @Test("hand on a task's words as they are read without a box: nothing of where they were written stays on them")
    func boxWords() throws {
        guard case .list(let tasks) = try #require(Markdown.blocks("- [x] 済み **太字** と [先](https://example.com)").first),
              case .list(let plain) = try #require(Markdown.blocks("- 済み **太字** と [先](https://example.com)").first) else {
            Issue.record("not lists")
            return
        }
        #expect(tasks.items.first?.checked == true)
        #expect(tasks.items.first?.blocks == plain.items.first?.blocks)
    }

    @Test("read a table with its alignments, an empty cell left empty")
    func table() throws {
        let text = """
        | 名前 | 値 | 備考 |
        |:---|---:|:-:|
        | a | **1** | |
        | b | 2 | ok |
        """
        let blocks = Markdown.blocks(text)
        guard case .table(let table) = try #require(blocks.first) else {
            Issue.record("not a table: \(blocks)")
            return
        }
        #expect(table.columns == [.leading, .trailing, .center])
        #expect(table.header.map(words) == ["名前", "値", "備考"])
        #expect(table.rows.map { $0.map(words) } == [["a", "1", ""], ["b", "2", "ok"]])
        #expect(table.rows[0][1].runs.first?.inlinePresentationIntent == .stronglyEmphasized)
    }

    @Test("keep a row with nothing in its cells, among the others in their places")
    func emptyRows() throws {
        let blocks = Markdown.blocks("| | |\n| --- | --- |\n| 一 | あ |\n| | |\n| | |\n| 三 | う |")
        guard case .table(let table) = try #require(blocks.first) else {
            Issue.record("not a table: \(blocks)")
            return
        }
        #expect(table.header.map(words) == ["", ""])
        #expect(table.rows.map { $0.map(words) } == [["一", "あ"], ["", ""], ["", ""], ["三", "う"]])
    }

    @Test("keep inline Markdown and links, and a picture as a link to it")
    func inline() throws {
        let blocks = Markdown.blocks("**太字** と `code` と https://example.com と ![図](https://example.com/a.png)")
        guard case .paragraph(let text) = try #require(blocks.first) else {
            Issue.record("not a paragraph: \(blocks)")
            return
        }
        #expect(words(text) == "太字 と code と https://example.com と 図")
        let runs = Array(text.runs)
        #expect(runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized && words(AttributedString(text[$0.range])) == "太字" })
        #expect(runs.contains { $0.inlinePresentationIntent == .code && words(AttributedString(text[$0.range])) == "code" })
        #expect(runs.contains { $0.link == URL(string: "https://example.com") })
        #expect(runs.contains { $0.link == URL(string: "https://example.com/a.png") && $0.imageURL == nil })
        #expect(runs.allSatisfy { $0.presentationIntent == nil })
    }

    @Test("read a message still being written: an open fence runs to the end")
    func writing() {
        #expect(outline(Markdown.blocks("前置き\n\n```sh\nls -la\n")) == ["p 前置き", "code sh ls -la"])
        #expect(outline(Markdown.blocks("")) == [])
    }

    @Test("keep HTML as the text it is")
    func html() {
        #expect(outline(Markdown.blocks("<div>中身</div>\n\n後")) == ["p <div>中身</div>", "p 後"])
    }

    @Test("cut a text at blank lines outside code, into chunks that join into it again", arguments: [
        ("一\n\n二\n", ["一\n\n", "二\n"]),
        ("一\n\n\n\n二", ["一\n\n\n\n", "二"]),
        ("```\na\n\nb\n```\n\n後", ["```\na\n\nb\n```\n\n", "後"]),
        ("~~~~\na\n\n```\n\nb\n~~~~\n\n後", ["~~~~\na\n\n```\n\nb\n~~~~\n\n", "後"]),
        ("```sh\na\n\nb", ["```sh\na\n\nb"]),
        // A fence of a list item, however far it is set in.
        ("- item\n    ```\n    a\n\n    b\n    ```\n\n後", ["- item\n    ```\n    a\n\n    b\n    ```\n\n", "後"]),
        // A marker set in four spaces more than the fence that opened the block is code, not its end; up to three more ends it.
        ("~~~text\nexample\n    ~~~\n\n# still code\n~~~\n\n後", ["~~~text\nexample\n    ~~~\n\n# still code\n~~~\n\n", "後"]),
        ("1. item\n   ```\n   a\n\n      ```\n\n後", ["1. item\n   ```\n   a\n\n      ```\n\n", "後"]),
        // A block set in up to three columns closes on a line set in no more than three: four is code.
        ("   ```\ncode\n    ```\n\nstill code\n   ```\n\n後", ["   ```\ncode\n    ```\n\nstill code\n   ```\n\n", "後"]),
        ("```\na\n\nb\n   ```\n\n後", ["```\na\n\nb\n   ```\n\n", "後"]),
        // A block of a list item closes on a line set in at most three columns from the item's words, wherever its own fence stood.
        ("- a\n  - b\n    ```\n    x\n\n    y\n       ```\n\n後", ["- a\n  - b\n    ```\n    x\n\n    y\n       ```\n\n", "後"]),
        ("- a\n     ```\n  x\n      ```\n\n  y\n  ```\n\n後", ["- a\n     ```\n  x\n      ```\n\n  y\n  ```\n\n", "後"]),
        // A block that opens on the line of an item's marker.
        ("- ```sh\n  ls\n  ```\n\ntext\n\n```\na\n\nb\n```\n\n後", ["- ```sh\n  ls\n  ```\n\n", "text\n\n", "```\na\n\nb\n```\n\n", "後"]),
        // A line left of the item ends the item, and its code with it.
        ("- item\n  ```\n  code\ntext\n\n```\na\n\nb\n```\n\n後", ["- item\n  ```\n  code\ntext\n\n", "```\na\n\nb\n```\n\n", "後"]),
        // Text that goes on set in less than its item leaves the item open.
        ("- item\nlazy\n  ```\n  a\n\n  b\n     ```\n\n後", ["- item\nlazy\n  ```\n  a\n\n  b\n     ```\n\n", "後"]),
        // Code in a line of text is no fence.
        ("```a``` と\n\n次\n\n```\nx\n\ny\n```\n\n後", ["```a``` と\n\n", "次\n\n", "```\nx\n\ny\n```\n\n", "後"]),
        // A rule is no list item, and a number other than 1 breaks off no text.
        ("- - -\n    ```\n\nx", ["- - -\n    ```\n\n", "x"]),
        ("text\n2. x\n   ```\n   a\n\n   b\n```\n\n後", ["text\n2. x\n   ```\n   a\n\n   b\n```\n\n", "後"]),
        // A table is no text: an item of any number breaks it off, and its code is the item's.
        ("| A | B |\n| --- | --- |\n| a | b |\n2. example\n    ```swift\n    a\n\n    b\n    ```\n\n後", ["| A | B |\n| --- | --- |\n| a | b |\n2. example\n    ```swift\n    a\n\n    b\n    ```\n\n", "後"]),
        // No line goes on with a table from outside its item: the item is over, and the fence is the text's own.
        ("- a | b\n  -|-\nx\n     ```\n\ny", ["- a | b\n  -|-\nx\n     ```\n\n", "y"]),
        ("- a | b\n  c\nx\n     ```\n\ny\n  ```", ["- a | b\n  c\nx\n     ```\n\ny\n  ```"]),
        // Text whose line under a header named another number of cells is text for good.
        ("t\n| --- | --- |\n--- | ---\n2. x\n    ```\n    a\n\n    b", ["t\n| --- | --- |\n--- | ---\n2. x\n    ```\n    a\n\n", "    b"]),
        // HTML that stands as a block breaks off the text of an item from outside it, and the fence after it is the text's own.
        ("- item\n<!-- split -->\n  ~~~md\nfirst\n\n[example](https://example.com)\n~~~\n\n後", ["- item\n<!-- split -->\n  ~~~md\nfirst\n\n[example](https://example.com)\n~~~\n\n", "後"]),
        ("- item\n</DIV>\n\n  ~~~\na\n\nb\n~~~\n\n後", ["- item\n</DIV>\n\n", "  ~~~\na\n\nb\n~~~\n\n", "後"]),
        // The tag of any other element is more of the text.
        ("- item\n<span>\n  ~~~\n  a\n\n  b\n  ~~~\n\n後", ["- item\n<span>\n  ~~~\n  a\n\n  b\n  ~~~\n\n", "後"]),
        // A quote inside a quote: its heading is no text, so the line after it is not of the item.
        ("- > > # Title\ntext\n  ~~~\na\n\n# b\n~~~\n\n後", ["- > > # Title\ntext\n  ~~~\na\n\n# b\n~~~\n\n", "後"]),
        // A line of a wide space is text, not a blank line: it ends the item, and cuts nothing.
        ("- ~~~\n  a\n\u{3000}\n  ~~~\nx\n\n# b\n~~~\n\n後", ["- ~~~\n  a\n\u{3000}\n  ~~~\nx\n\n# b\n~~~\n\n", "後"]),
        ("一\n\u{3000}\n二", ["一\n\u{3000}\n二"]),
        // An item that is a marker alone is over with a blank line, unless the line's spaces reach where its words would begin.
        ("-\n\t\n     ```\n     a\n\n     b\n     ```\n\n後", ["-\n\t\n", "     ```\n     a\n\n     b\n     ```\n\n", "後"]),
        ("-\n\n     ```\n     a\n\n     b", ["-\n\n", "     ```\n     a\n\n", "     b"]),
        // An item whose words begin after a tab.
        ("-\titem\n\n\t```\n\ta\n\n\tb\n\t```\n\n後", ["-\titem\n\n", "\t```\n\ta\n\n\tb\n\t```\n\n", "後"]),
        // Lines that end in a carriage return and a line feed, among others that do not.
        ("```\r\na\r\n\r\nb\n```\r\n\r\n後", ["```\r\na\r\n\r\nb\n```\r\n\r\n", "後"]),
        ("一\r\n\r\n二", ["一\r\n\r\n", "二"]),
        // A carriage return alone ends a line too.
        ("```\ra\r\rb\r```\r\r後", ["```\ra\r\rb\r```\r\r", "後"]),
        ("- item\r  ```\r  a\r\r  b\r     ```\r\r後", ["- item\r  ```\r  a\r\r  b\r     ```\r\r", "後"]),
        ("\n\n一", ["\n\n一"]),
        ("一\n\n", ["一\n\n"]),
        ("", [""]),
    ])
    func chunks(text: String, chunks: [String]) {
        #expect(Markdown.chunks(text) == chunks)
        #expect(Markdown.chunks(text).joined() == text)
    }

    @Test("a line of many markers is read once, not once for each of them")
    func chunksOfManyMarkers() {
        let text = String(repeating: "- ", count: 100_000) + "x\n\n" + String(repeating: "* ", count: 100_000) + "*\n\n後"
        let clock = ContinuousClock()
        var chunks: [String] = []
        let taken = clock.measure { chunks = Markdown.chunks(text) }
        #expect(chunks.count == 3)
        #expect(taken < .seconds(5))
    }

    @Test("lines under a list set in thousands deep are each placed by halving, not by going through the items")
    func chunksUnderDeepItems() {
        let text = String(repeating: "- ", count: 20_000) + "a\n" + String(repeating: "b\n", count: 20_000) + "\n後"
        let clock = ContinuousClock()
        var chunks: [String] = []
        let taken = clock.measure { chunks = Markdown.chunks(text) }
        #expect(chunks.count == 2)
        #expect(taken < .seconds(5))
    }

    /// Numbers that are the same in every run.
    private struct Numbers {
        var state: UInt64
        mutating func next(_ below: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Int((z ^ (z >> 31)) % UInt64(below))
        }
        mutating func one<Element>(of elements: [Element]) -> Element { elements[next(elements.count)] }
    }

    /// The lines a fenced block takes up in `text` as Foundation reads it, the first being 1,
    /// from the line of its fence through its last. Code that is set in rather than fenced is
    /// left out: a blank line in it may cut a chunk.
    private func fencedBlocks(_ text: String) throws -> [ClosedRange<Int>] {
        var options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        options.appliesSourcePositionAttributes = true
        let parsed = try AttributedString(markdown: text, options: options)
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
        var blocks: [Int: (lines: ClosedRange<Int>, fenced: Bool)] = [:]
        for run in parsed.runs {
            guard let block = run.presentationIntent?.components.first(where: { if case .codeBlock = $0.kind { true } else { false } }),
                  let position = run.markdownSourcePosition else { continue }
            let written = String(decoding: Array(lines[position.startLine - 1].utf8).dropFirst(position.startColumn - 1), as: UTF8.self)
            // Code that is set in begins with its own first line; a fenced block begins with its fence, which is not in the code.
            let fenced = (written.hasPrefix("```") || written.hasPrefix("~~~")) && !String(parsed[run.range].characters).hasPrefix(written + "\n")
            let before = blocks[block.identity]
            blocks[block.identity] = (min(before?.lines.lowerBound ?? .max, position.startLine)...max(before?.lines.upperBound ?? 0, position.endLine), fenced || before?.fenced == true)
        }
        return blocks.values.filter(\.fenced).map(\.lines)
    }

    @Test("never cut inside a fenced block as Markdown reads the whole text: lists, fences, quotes, tables, HTML and text set in every which way")
    func chunksKeepFencedBlocksWhole() throws {
        // More rounds, from another number, when asked: `FUZZ_ROUNDS=200000 FUZZ_SEED=7 swift test`.
        let asked = ProcessInfo.processInfo.environment
        var numbers = Numbers(state: asked["FUZZ_SEED"].flatMap { UInt64($0) } ?? 2026)
        let rounds = asked["FUZZ_ROUNDS"].flatMap { Int($0) } ?? 4000
        let markers = ["- ", "* ", "+ ", "1. ", "2) ", "10. ", "-   ", "-      ", "-\t", "-"]
        let fences = ["```", "~~~", "````", "```sh", "``` `x`", "~~~ ~"]
        let tables = ["| a | b |", "| --- | --- |", "a | b", "--- | ---", ":-", "-|-", "- | -", "| - |", "| a |", "|---|:-:|", "x | y | z", "a \\| b", "> | a | b |", "> | - | - |", "> a | b", "- a | b", "1. | a |"]
        let quotes = [">", ">t", ">  ```", "> ---", "> - t", "> > t", ">> ```", "> > # h", "- > > t", "> > ---", ">>", "> > | a |", "===", "--"]
        // HTML that is over with its line: the lines a block of HTML holds after its first are not followed.
        let html = ["<!-- c -->", "<!X>", "<?x ?>", "<![CDATA[x]]>"]
        let ends = ["\n", "\n", "\n", "\n", "\n", "\n", "\r\n", "\r"]
        for _ in 0..<rounds {
            var lines: [String] = []
            for index in 0..<(4 + numbers.next(12)) {
                let indent = String(repeating: " ", count: numbers.next(9))
                switch numbers.next(14) {
                case 12: lines.append(indent + numbers.one(of: quotes))
                case 13: lines.append(indent + numbers.one(of: html))
                case 10, 11: lines.append(indent + numbers.one(of: tables))
                case 0, 1: lines.append(numbers.one(of: ["", "", "", " ", "\t", "\u{3000}"]))
                case 2, 3: lines.append(indent + "t\(index)")
                case 4, 5, 6: lines.append(indent + numbers.one(of: fences))
                case 7: lines.append(indent + numbers.one(of: markers) + numbers.one(of: ["t\(index)", "```", "~~~", "", "- t\(index)"]))
                case 8: lines.append(indent + numbers.one(of: markers) + "t\(index)")
                default: lines.append(indent + numbers.one(of: ["> t\(index)", "> ```", "---", "- - -", "# h\(index)", "\tt\(index)", "\t```"]))
                }
            }
            let text = lines.dropLast().map { $0 + numbers.one(of: ends) }.joined() + (lines.last ?? "")
            let chunks = Markdown.chunks(text)
            #expect(chunks.joined() == text)
            let blocks = try fencedBlocks(text)
            var line = 0
            for chunk in chunks.dropLast() {
                // The chunk ends with line `line`, and the next begins with the one after it.
                line += chunk.count(where: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
                if let cut = blocks.first(where: { $0.lowerBound <= line && line < $0.upperBound }) {
                    Issue.record("a chunk ends with line \(line), inside the fenced block of lines \(cut): \(text.debugDescription)")
                    return
                }
            }
        }
    }
}
