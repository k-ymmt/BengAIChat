import Foundation
import Testing
@testable import BengAIChatCore

/// A description or a comment written for GitHub, read by Markdown's own rules. The cases
/// came from an app that read such texts with a reader of its own, which told the blocks one
/// under another, each with how many quotes and lists it stood in. Here the same cases hold
/// this reader to what that one gave: `parse` tells its tree of blocks the same way.
@Suite("A description or a comment written for GitHub, read by Markdown's own rules")
struct MarkdownDocumentTests {
    /// One block, with what it stands in.
    private struct Flat {
        enum ListMarker: Equatable {
            case bullet
            case ordered(Int)
            case task(done: Bool)
            /// A later paragraph of an item whose marker a block before it carries.
            case continuation
        }

        enum Kind {
            case heading(level: Int, text: AttributedString)
            case paragraph(AttributedString)
            case codeBlock(String)
            case listItem(depth: Int, marker: ListMarker, text: AttributedString)
            case table(header: [AttributedString], rows: [[AttributedString]])
            case thematicBreak
        }

        /// How many quotes the block stands in.
        var quoteDepth: Int
        /// How far a block that is no paragraph is set in for the list item it stands in.
        var listIndent = 0
        var kind: Kind
    }

    /// The list item blocks stand in: how many items it stands in itself, and its marker until a block carried it.
    private struct InItem {
        var depth: Int
        var marker: Flat.ListMarker
    }

    private func parse(_ markdown: String) -> [Flat] {
        var item: InItem?
        return flat(Markdown.blocks(markdown), quoteDepth: 0, item: &item)
    }

    private func flat(_ blocks: [Markdown.Block], quoteDepth: Int, item: inout InItem?) -> [Flat] {
        var result: [Flat] = []
        /// A block that is no paragraph: set in as the item's words, and carrying its marker.
        func other(_ kind: Flat.Kind) {
            result.append(Flat(quoteDepth: quoteDepth, listIndent: item.map { $0.depth + 1 } ?? 0, kind: kind))
            item?.marker = .continuation
        }
        for block in blocks {
            switch block {
            case .paragraph(let text):
                if let inItem = item {
                    result.append(Flat(quoteDepth: quoteDepth, kind: .listItem(depth: inItem.depth, marker: inItem.marker, text: text)))
                    item?.marker = .continuation
                } else {
                    result.append(Flat(quoteDepth: quoteDepth, kind: .paragraph(text)))
                }
            case .heading(let level, let text): other(.heading(level: level, text: text))
            case .code(_, let text): other(.codeBlock(text))
            case .table(let table): other(.table(header: table.header, rows: table.rows))
            case .rule: result.append(Flat(quoteDepth: quoteDepth, kind: .thematicBreak))
            case .quote(let blocks): result += flat(blocks, quoteDepth: quoteDepth + 1, item: &item)
            case .list(let list):
                for entry in list.items {
                    var inner: InItem? = InItem(
                        depth: item.map { $0.depth + 1 } ?? 0,
                        marker: entry.checked.map { .task(done: $0) } ?? (list.ordered ? .ordered(entry.number) : .bullet)
                    )
                    result += flat(entry.blocks, quoteDepth: quoteDepth, item: &inner)
                }
                item?.marker = .continuation
            }
        }
        return result
    }

    private func plain(_ text: AttributedString) -> String {
        String(text.characters)
    }

    @Test func headingAndParagraph() throws {
        let blocks = parse("# Title\n\nHello **world**")
        #expect(blocks.count == 2, "one heading + one paragraph")
        guard case .heading(let level, let text) = blocks[0].kind else {
            Issue.record("expected heading, got \(blocks[0].kind)")
            return
        }
        #expect(level == 1 && plain(text) == "Title")
        guard case .paragraph(let body) = blocks[1].kind else {
            Issue.record("expected paragraph, got \(blocks[1].kind)")
            return
        }
        #expect(plain(body) == "Hello world", "inline markup is folded into the text")
    }

    @Test func unorderedListWithNesting() throws {
        let blocks = parse("- outer\n  - inner\n- second")
        #expect(blocks.count == 3)
        guard case .listItem(let depth0, let marker0, let text0) = blocks[0].kind,
              case .listItem(let depth1, _, let text1) = blocks[1].kind else {
            Issue.record("expected list items")
            return
        }
        #expect(depth0 == 0 && marker0 == .bullet && plain(text0) == "outer")
        #expect(depth1 == 1 && plain(text1) == "inner", "nested item is one level deeper")
    }

    @Test func orderedListOrdinals() throws {
        let blocks = parse("1. first\n2. second")
        guard case .listItem(_, .ordered(let first), _) = blocks[0].kind,
              case .listItem(_, .ordered(let second), _) = blocks[1].kind else {
            Issue.record("expected ordered list items")
            return
        }
        #expect(first == 1 && second == 2)
    }

    @Test func taskListCheckboxes() throws {
        let blocks = parse("- [x] done\n- [ ] todo")
        guard case .listItem(_, .task(let done), let doneText) = blocks[0].kind,
              case .listItem(_, .task(let open), let openText) = blocks[1].kind else {
            Issue.record("expected task list items, got \(blocks.map(\.kind))")
            return
        }
        #expect(done == true && plain(doneText) == "done", "literal [x] becomes a checked marker")
        #expect(open == false && plain(openText) == "todo")
    }

    @Test func fencedCodeBlock() throws {
        let blocks = parse("```swift\nlet a = 1\nlet b = 2\n```")
        #expect(blocks.count == 1)
        guard case .codeBlock(let code) = blocks[0].kind else {
            Issue.record("expected code block, got \(blocks[0].kind)")
            return
        }
        #expect(code == "let a = 1\nlet b = 2", "code keeps interior newlines, drops the trailing one")
    }

    @Test func blockQuoteDepth() throws {
        let blocks = parse("> quoted\n\n>> deeper")
        #expect(blocks.count == 2)
        #expect(blocks[0].quoteDepth == 1)
        #expect(blocks[1].quoteDepth == 2)
    }

    @Test func table() throws {
        let blocks = parse("| Name | Value |\n| --- | --- |\n| a | 1 |\n| b | 2 |")
        #expect(blocks.count == 1)
        guard case .table(let header, let rows) = blocks[0].kind else {
            Issue.record("expected table, got \(blocks[0].kind)")
            return
        }
        #expect(header.map(plain) == ["Name", "Value"])
        #expect(rows.map { $0.map(plain) } == [["a", "1"], ["b", "2"]])
    }

    @Test func thematicBreak() throws {
        let blocks = parse("above\n\n---\n\nbelow")
        #expect(blocks.count == 3)
        guard case .thematicBreak = blocks[1].kind else {
            Issue.record("expected thematic break, got \(blocks[1].kind)")
            return
        }
    }

    // GitHub renders a lone newline inside a comment's paragraph as a line break; a line
    // break of a paragraph stays one here too.
    @Test func singleNewlineBecomesHardBreak() throws {
        let blocks = parse("line one\nline two")
        #expect(blocks.count == 1, "still a single paragraph")
        guard case .paragraph(let text) = blocks[0].kind else {
            Issue.record("expected paragraph")
            return
        }
        #expect(plain(text) == "line one\nline two", "the paragraph keeps the line break")
    }

    @Test func hardBreaksSkipFencedCode() throws {
        let blocks = parse("para\nnext\n```\ncode line\nmore code\n```")
        #expect(blocks.count == 2)
        guard case .paragraph(let text) = blocks[0].kind, case .codeBlock(let code) = blocks[1].kind else {
            Issue.record("expected a paragraph and a code block, got \(blocks.map(\.kind))")
            return
        }
        #expect(plain(text) == "para\nnext", "paragraph lines keep their break")
        #expect(code == "code line\nmore code", "fenced code lines stay untouched")
    }

    @Test func windowsNewlinesAndEmptyInput() {
        #expect(parse("").isEmpty)
        #expect(parse("  \n").isEmpty)
        let blocks = parse("# A\r\n\r\nB")
        #expect(blocks.count == 2, "CRLF input parses the same as LF")
    }

    // A fence inside a block quote is read as one too: nothing leaks into the quoted code.
    @Test func quotedFencedCodeKeepsContentClean() throws {
        let blocks = parse("> ```\n> let a = 1\n> let b = 2\n> ```")
        #expect(blocks.count == 1)
        #expect(blocks[0].quoteDepth == 1)
        guard case .codeBlock(let code) = blocks[0].kind else {
            Issue.record("expected code block, got \(blocks[0].kind)")
            return
        }
        #expect(code == "let a = 1\nlet b = 2", "no trailing spaces injected into quoted code")
    }

    // CommonMark: a tilde fence closes only with tildes, so backtick lines
    // inside it are content and must stay untouched.
    @Test func tildeFenceMayContainBackticks() throws {
        let blocks = parse("~~~\n```\ninner code\n```\n~~~")
        guard case .codeBlock(let code) = blocks[0].kind else {
            Issue.record("expected code block, got \(blocks[0].kind)")
            return
        }
        #expect(code == "```\ninner code\n```")
    }

    // A backtick fence whose info string contains a backtick is not a fence: the lines
    // after it are a paragraph's, and keep their breaks.
    @Test func falseFenceDoesNotSwallowHardBreaks() throws {
        let blocks = parse("``` `` x\nplain one\nplain two")
        #expect(blocks.count == 1)
        guard case .paragraph(let text) = blocks[0].kind else {
            Issue.record("expected paragraph, got \(blocks[0].kind)")
            return
        }
        #expect(plain(text).hasSuffix("plain one\nplain two"), "paragraph lines after the false fence keep their breaks")
    }

    // A ``` marker indented four spaces is indented-code content, not a fence.
    @Test func indentedFenceMarkerDoesNotToggle() throws {
        let blocks = parse("    ```\nplain one\nplain two")
        #expect(blocks.count == 2)
        guard case .codeBlock(let code) = blocks[0].kind, case .paragraph(let text) = blocks[1].kind else {
            Issue.record("expected code and a paragraph, got \(blocks.map(\.kind))")
            return
        }
        #expect(code == "```", "the indented marker itself stays untouched")
        #expect(plain(text) == "plain one\nplain two")
    }

    @Test func closingFenceMustMatchCharAndLength() throws {
        let mixed = parse("```\ncode\n~~~\nmore\n```")
        guard case .codeBlock(let mixedCode) = mixed[0].kind else {
            Issue.record("expected code block")
            return
        }
        #expect(mixedCode == "code\n~~~\nmore", "tildes don't close a backtick fence")

        let longer = parse("````\n```\ncode\n````")
        guard case .codeBlock(let longerCode) = longer[0].kind else {
            Issue.record("expected code block")
            return
        }
        #expect(longerCode == "```\ncode", "a shorter run doesn't close a longer fence")
    }

    // A heading as a list item's first block consumes the item's marker slot:
    // the follow-up paragraph is a continuation, not a second marker.
    @Test func headingFirstListItemDoesNotDuplicateMarkers() throws {
        let blocks = parse("- ## Head\n\n  para under\n- second")
        #expect(blocks.count == 3)
        guard case .heading(_, let head) = blocks[0].kind else {
            Issue.record("expected heading, got \(blocks[0].kind)")
            return
        }
        #expect(plain(head) == "Head")
        #expect(blocks[0].listIndent == 1, "the heading indents as list content")
        guard case .listItem(_, .continuation, _) = blocks[1].kind else {
            Issue.record("expected continuation, got \(blocks[1].kind)")
            return
        }
        guard case .listItem(_, .bullet, _) = blocks[2].kind else {
            Issue.record("expected bullet, got \(blocks[2].kind)")
            return
        }
    }

    @Test func codeBlockInsideListItemIndents() throws {
        let blocks = parse("1. item\n\n   ```\n   code\n   ```\n\n2. two")
        let codeBlock = try #require(blocks.first {
            if case .codeBlock = $0.kind { return true } else { return false }
        })
        #expect(codeBlock.listIndent == 1, "code inside a list item is indented as list content")
    }

    // A picture is not drawn, so its words become a link to it.
    @Test func imageBecomesLinkToItsURL() throws {
        let blocks = parse("![screenshot](https://example.com/a.png)")
        guard case .paragraph(let text) = blocks[0].kind else {
            Issue.record("expected paragraph, got \(blocks[0].kind)")
            return
        }
        #expect(plain(text) == "screenshot")
        let linked = text.runs.compactMap(\.link)
        #expect(linked == [URL(string: "https://example.com/a.png")!], "alt text links to the image URL")
    }

    @Test func multiParagraphListItemMarksContinuation() throws {
        let blocks = parse("- first paragraph\n\n  second paragraph\n- next item")
        let markers: [Flat.ListMarker] = blocks.compactMap {
            if case .listItem(_, let marker, _) = $0.kind { return marker } else { return nil }
        }
        #expect(markers == [.bullet, .continuation, .bullet], "only the item's first paragraph gets a bullet")
    }
}
