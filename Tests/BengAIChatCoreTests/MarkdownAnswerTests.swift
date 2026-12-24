import Foundation
import Testing
@testable import BengAIChatCore

/// An answer written as Japanese prose (a story's notes, lines of dialogue), read as an app
/// reads it that shows such answers: strong words wherever they are marked, and only links
/// that lead to the web. The cases came from an app that read its answers with a reader of
/// its own, and say what that reader gave: here they hold this one to the same.
@Suite("An answer in Japanese prose, read with strong words wherever marked and links to the web only")
struct MarkdownAnswerTests {
    private let reading = Markdown.Reading(links: .web, strongWhereverMarked: true)

    /// The blocks one under another, as a list of lines: each with a space for every list it
    /// stands in, the bullet or the number on the first block of an item, and `> ` in a quote.
    private func plain(_ markdown: String) -> [String] {
        plain(Markdown.blocks(markdown, reading: reading), indent: 0, marker: nil, quoted: false)
    }

    private func plain(_ blocks: [Markdown.Block], indent: Int, marker: String?, quoted: Bool) -> [String] {
        var marker = marker
        var lines: [String] = []
        /// A line of `words`, with the item's marker if this is the item's first.
        func line(_ words: String) {
            lines.append(String(repeating: " ", count: indent) + (marker.map { "\($0) " } ?? "") + (quoted ? "> " : "") + words)
            marker = nil
        }
        for block in blocks {
            switch block {
            case .paragraph(let text): line(String(text.characters))
            case .heading(let level, let text): line("h\(level) " + String(text.characters))
            case .code(_, let text): line("code " + text)
            case .rule: line("rule")
            case .table(let table):
                line(([table.header] + table.rows).map { $0.map { String($0.characters) }.joined(separator: "|") }.joined(separator: "/"))
            case .quote(let blocks):
                lines += plain(blocks, indent: indent, marker: marker, quoted: true)
                marker = nil
            case .list(let list):
                for item in list.items {
                    lines += plain(item.blocks, indent: indent + 1, marker: list.ordered ? "\(item.number)." : "•", quoted: quoted)
                }
            }
        }
        return lines
    }

    /// The strong words of the paragraphs.
    private func bold(_ markdown: String) -> [String] {
        Markdown.blocks(markdown, reading: reading).flatMap { block -> [String] in
            guard case .paragraph(let text) = block else { return [] }
            return text.runs.filter { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }
                .map { String(text[$0.range].characters) }
        }
    }

    @Test func takesAnAnswerApart() {
        #expect(plain("## ミナ\n\n灯台守の娘。\n\n- 髪は赤い\n  - 短い\n- 頬に傷\n\n1. 一つ目\n2. 二つ目\n\n> 引用\n\n---\n\n```\nlet a  = 1\n```") == [
            "h2 ミナ", "灯台守の娘。", " • 髪は赤い", "  • 短い", " • 頬に傷", " 1. 一つ目", " 2. 二つ目", "> 引用", "rule", "code let a  = 1",
        ])
    }

    @Test func keepsLineBreaksAndIndentation() {
        #expect(plain("　港は静かだった。\n「行こう」\n　ミナが言った。") == ["　港は静かだった。\n「行こう」\n　ミナが言った。"])
    }

    @Test func readsTablesWithEmptyCells() {
        // Every row has a cell for each column, empty where the row wrote none.
        #expect(plain("| 名前 | 年齢 | 備考 |\n| --- | --- | --- |\n| ミナ |  | 娘 |\n| リク | 17 | |\n\n以上") == [
            "名前|年齢|備考/ミナ||娘/リク|17|", "以上",
        ])
        // The first row stays the header, and the others in their places.
        #expect(plain("| | |\n| --- | --- |\n| 一 | あ |\n| | |\n| 三 | う |") == ["|/一|あ/|/三|う"])
    }

    @Test func leavesCodeAsItIs() {
        #expect(plain("~~~\nlet x = 1\nlet y = 2\n~~~\n本文") == ["code let x = 1\nlet y = 2", "本文"])
        #expect(plain("````\n```\na\n```\nb\n````") == ["code ```\na\n```\nb"])
        #expect(plain("```\n\na\n\n```") == ["code \na\n"])
        #expect(plain("```a``` と\n次の行") == ["a と\n次の行"])
    }

    @Test func boldWorksNextToJapanese() {
        #expect(bold("これは**「港」**の話で、**灯台**も出る。") == ["「港」", "灯台"])
        #expect(plain("これは**「港」**の話。") == ["これは「港」の話。"])
        // Unfinished while it is written, and code: as they are.
        #expect(plain("これは**「港") == ["これは**「港"])
        #expect(plain("`a**b**c`") == ["a**b**c"])
    }

    @Test func onlyWebLinksOpen() {
        let links = Markdown.blocks("[メモ](/work/memos/ミナ.md) と [web](https://example.com)", reading: reading).flatMap { block -> [String] in
            guard case .paragraph(let text) = block else { return [] }
            return text.runs.compactMap { $0.link?.absoluteString }
        }
        #expect(links == ["https://example.com"])
    }

    // What the cases above leave open of the two settings.

    @Test("strong words wherever marked: in a heading and a cell, around code and a link, and never from marks inside code")
    func strongWhereverMarked() throws {
        #expect(bold("**「一」**の話。") == ["「一」"])
        #expect(bold("これは**「一」**で、普通の **二** も。") == ["「一」", "二"])
        // Words that are code or a link stay so, and are strong too.
        let blocks = Markdown.blocks("これは**「`港`と[灯台](https://example.com)」**の話。", reading: reading)
        guard case .paragraph(let text) = try #require(blocks.first) else {
            Issue.record("not a paragraph: \(blocks)")
            return
        }
        #expect(String(text.characters) == "これは「港と灯台」の話。")
        let strong = text.runs.filter { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }
        #expect(strong.map { String(text[$0.range].characters) }.joined() == "「港と灯台」")
        #expect(strong.contains { $0.inlinePresentationIntent?.contains(.code) == true && String(text[$0.range].characters) == "港" })
        #expect(strong.contains { $0.link == URL(string: "https://example.com") })
        // Marks inside code are the code's letters, also when marks stand outside it.
        #expect(plain("`**` は**「印」**です") == ["** は「印」です"])
        #expect(plain("は**「`a**b`」の") == ["は**「a**b」の"])
        #expect(plain("文`*`**「港」**です") == ["文*「港」です"])
        #expect(bold("文`*`**「港」**です。普通の **灯** も") == ["「港」", "灯"])
        // Raw HTML is kept as it is written, in a line of text and on lines of its own.
        #expect(plain("これは<span title=\"**x**\">**「港」**</span>の話") == ["これは<span title=\"**x**\">「港」</span>の話"])
        #expect(plain("<div data-pattern=\"**x**\">a</div>") == ["<div data-pattern=\"**x**\">a</div>"])
        // Letters that come together once the marks between them are gone.
        #expect(plain("🇯**🇵 **") == ["🇯🇵 "])
        #expect(plain("e**\u{301}「港」**と**「灯」**") == ["e\u{301}「港」と「灯」"])
        // Two pairs of marks with nothing between them mark nothing.
        #expect(plain("は****「港」") == ["は****「港」"])
        // A heading and a cell.
        #expect(plain("## これは**「港」**の章\n\n| 名 |\n| --- |\n| 港の**「灯」**も |") == ["h2 これは「港」の章", "名/港の「灯」も"])
        // Markdown's own rules alone leave the marks as they were written.
        #expect(Markdown.blocks("これは**「港」**の話。").map { block -> String in
            if case .paragraph(let text) = block { String(text.characters) } else { "" }
        } == ["これは**「港」**の話。"])
    }

    @Test("links to the web only: a link to anything else is left as its words, a picture's too")
    func webLinks() {
        func links(_ markdown: String, _ reading: Markdown.Reading) -> [String] {
            Markdown.blocks(markdown, reading: reading).flatMap { block -> [String] in
                guard case .paragraph(let text) = block else { return [] }
                return text.runs.compactMap { $0.link?.absoluteString }
            }
        }
        let text = "[a](HTTPS://example.com/a) [b](http://example.com/b) [c](mailto:c@example.com) [d](file:///tmp/d) [e](notes/e.md) ![f](https://example.com/f.png) ![g](pictures/g.png) <app://open>"
        #expect(links(text, reading) == ["HTTPS://example.com/a", "http://example.com/b", "https://example.com/f.png"])
        #expect(plain(text) == ["a b c d e f g app://open"])
        // Markdown's own rules alone keep every link.
        #expect(links(text, Markdown.Reading()).count == 8)
    }
}
