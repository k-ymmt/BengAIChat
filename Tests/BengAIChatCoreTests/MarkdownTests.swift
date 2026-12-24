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
        // Lines that end in a carriage return and a line feed, among others that do not.
        ("```\r\na\r\n\r\nb\n```\r\n\r\n後", ["```\r\na\r\n\r\nb\n```\r\n\r\n", "後"]),
        ("一\r\n\r\n二", ["一\r\n\r\n", "二"]),
        ("\n\n一", ["\n\n一"]),
        ("一\n\n", ["一\n\n"]),
        ("", [""]),
    ])
    func chunks(text: String, chunks: [String]) {
        #expect(Markdown.chunks(text) == chunks)
        #expect(Markdown.chunks(text).joined() == text)
    }
}
