// An agent's message read as Markdown blocks, for a view to draw:
// headings, paragraphs, lists (with task boxes), quotes, code, tables and rules, each
// paragraph and cell holding its inline Markdown as `inlinePresentationIntent`, links and
// all. Foundation reads the Markdown (GitHub's dialect);
// this only turns the blocks it marks on the text into a tree.
import Foundation

public enum Markdown {
    public enum Block: Equatable, Sendable {
        case paragraph(AttributedString)
        /// Level 1 to 6.
        case heading(level: Int, AttributedString)
        case list(List)
        case quote([Block])
        /// The code without the line break that ends it. The language is what follows the opening fence, if anything.
        case code(language: String?, text: String)
        case table(Table)
        case rule
    }

    public struct List: Equatable, Sendable {
        public var ordered: Bool
        public var items: [Item]
    }

    public struct Item: Equatable, Sendable {
        /// The item's number in an ordered list, as written (a list may start at any number).
        public var number: Int
        /// The box of a task list item (`- [ ]`, `- [x]`), checked or not; nil for an item without one.
        public var checked: Bool?
        public var blocks: [Block]
    }

    public struct Table: Equatable, Sendable {
        public enum Alignment: Equatable, Sendable { case leading, center, trailing }
        public var columns: [Alignment]
        public var header: [AttributedString]
        /// Each row has a cell for each column, empty where the row wrote none.
        public var rows: [[AttributedString]]
    }

    /// The blocks of a Markdown text. What cannot be read as Markdown is kept as text.
    public static func blocks(_ text: String) -> [Block] {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            return text.isEmpty ? [] : [.paragraph(AttributedString(text))]
        }
        let pieces = parsed.runs.map { run in
            Piece(path: run.presentationIntent.map { Array($0.components.reversed()) } ?? [], text: parsed[run.range])
        }
        return blocks(pieces[...], depth: 0)
    }

    /// The text cut at blank lines outside fenced code blocks, each chunk with the blank lines
    /// that end it, so that a message being written can be read chunk by chunk and only the
    /// last chunk, which the text grows into, read again as characters arrive. Joined, the
    /// chunks are the text again. A construct that spans a blank line (a loose list, an item
    /// continued after one) is read as separate chunks until the message is finished, when
    /// the whole text is read as one.
    public static func chunks(_ text: String) -> [String] {
        var chunks: [String] = []
        /// The fence that opened the code block the line is in, with how far it is set in, or nil outside one.
        var fence: (marker: Substring, indent: Int)?
        var start = text.startIndex
        var position = text.startIndex
        /// Whether the lines since the last cut hold anything but blank lines.
        var written = false
        // A carriage return and a line feed together are one Character, and end a line as a line feed does.
        func lineEnd(from index: String.Index) -> String.Index? { text[index...].firstIndex(where: { $0 == "\n" || $0 == "\r\n" }) }
        while position < text.endIndex {
            let end = lineEnd(from: position)
            let next = end.map { text.index(after: $0) } ?? text.endIndex
            let line = text[position..<(end ?? text.endIndex)]
            let found = fenceMarker(line)
            if fence == nil, let found {
                fence = found
                written = true
            } else if let open = fence, let found, found.marker.first == open.marker.first, found.marker.count >= open.marker.count,
                      found.indent <= open.indent + 3, line.trimmingCharacters(in: .whitespaces) == found.marker {
                fence = nil
            } else if fence == nil, line.allSatisfy(\.isWhitespace) {
                // A blank line ends the chunk; the blank lines after it stay with it.
                if written, end != nil {
                    var after = next
                    while after < text.endIndex, let blankEnd = lineEnd(from: after),
                          text[after..<blankEnd].allSatisfy(\.isWhitespace) {
                        after = text.index(after: blankEnd)
                    }
                    chunks.append(String(text[start..<after]))
                    start = after
                    written = false
                    position = after
                    continue
                }
            } else {
                written = true
            }
            position = next
        }
        if start < text.endIndex || chunks.isEmpty { chunks.append(String(text[start...])) }
        return chunks
    }

    // MARK: - Reading

    /// A run of the parsed text with the blocks it stands in, the outermost first.
    private struct Piece {
        var path: [PresentationIntent.IntentType]
        var text: AttributedSubstring
    }

    /// The marker of a line that opens or closes a fenced code block, and how far the line is
    /// set in: three or more ` or ~, however far that is. A fence of a list item is set in as
    /// far as the item's words; taking a line set in four spaces or more for a fence where
    /// Markdown reads it as code only cuts less. A line closes a block only when it is set in
    /// at most three spaces more than the fence that opened it (`chunks`): set in further it
    /// is a line of the code, as Markdown reads it.
    private static func fenceMarker(_ line: Substring) -> (marker: Substring, indent: Int)? {
        let indent = line.prefix(while: { $0 == " " })
        guard let first = line.dropFirst(indent.count).first, first == "`" || first == "~" else { return nil }
        let marker = line.dropFirst(indent.count).prefix(while: { $0 == first })
        return marker.count >= 3 ? (marker, indent.count) : nil
    }

    /// The pieces cut where the block at `depth` changes. Pieces in no block that deep (text
    /// Foundation marked as no block, as HTML) go together.
    private static func groups(_ pieces: ArraySlice<Piece>, depth: Int) -> [ArraySlice<Piece>] {
        var groups: [ArraySlice<Piece>] = []
        var start = pieces.startIndex
        func identity(_ piece: Piece) -> Int? { depth < piece.path.count ? piece.path[depth].identity : nil }
        for index in pieces.indices.dropFirst() where identity(pieces[index]) != identity(pieces[index - 1]) {
            groups.append(pieces[start..<index])
            start = index
        }
        if start < pieces.endIndex { groups.append(pieces[start...]) }
        return groups
    }

    private static func blocks(_ pieces: ArraySlice<Piece>, depth: Int) -> [Block] {
        groups(pieces, depth: depth).flatMap { block($0, depth: depth) }
    }

    private static func block(_ group: ArraySlice<Piece>, depth: Int) -> [Block] {
        guard let first = group.first, depth < first.path.count else {
            var text = inline(group)
            while let last = text.characters.last, last.isNewline { text.characters.removeLast() }
            return text.characters.allSatisfy(\.isWhitespace) ? [] : [.paragraph(text)]
        }
        switch first.path[depth].kind {
        case .paragraph:
            return [.paragraph(inline(group))]
        case .header(let level):
            return [.heading(level: level, inline(group))]
        case .codeBlock(let language):
            var code = group.map { String($0.text.characters) }.joined()
            if code.hasSuffix("\n") { code.removeLast() }
            return [.code(language: language.flatMap { $0.isEmpty ? nil : $0 }, text: code)]
        case .thematicBreak:
            return [.rule]
        case .blockQuote:
            return [.quote(blocks(group, depth: depth + 1))]
        case .orderedList, .unorderedList:
            let ordered = if case .orderedList = first.path[depth].kind { true } else { false }
            return [.list(List(ordered: ordered, items: groups(group, depth: depth + 1).map { item($0, depth: depth + 1) }))]
        case .table(let columns):
            return [.table(table(group, columns: columns, depth: depth))]
        default:
            // A block this does not know (a list item or a row outside its list or table, or one
            // Foundation adds later): what is in it.
            return blocks(group, depth: depth + 1)
        }
    }

    private static func item(_ group: ArraySlice<Piece>, depth: Int) -> Item {
        var number = 1
        if let first = group.first, depth < first.path.count, case .listItem(let ordinal) = first.path[depth].kind { number = ordinal }
        var blocks = blocks(group, depth: depth + 1)
        // GitHub's task list: Foundation leaves the box as text at the start of the item.
        var checked: Bool?
        if case .paragraph(var text) = blocks.first {
            let start = Array(text.characters.prefix(4))
            // A box is the three letters and a space or a tab after them, written as words:
            // inside code (`[x]`) the same letters are what the writer shows, not a box.
            let written = text.runs.first.map { $0.inlinePresentationIntent?.contains(.code) != true } ?? false
            if written, start.count == 4, start[0] == "[", start[2] == "]", start[3] == " " || start[3] == "\t", [" ", "x", "X"].contains(start[1]) {
                checked = start[1] != " "
                text.removeSubrange(text.startIndex..<text.characters.index(text.startIndex, offsetBy: 4))
                blocks[0] = .paragraph(text)
            }
        }
        return Item(number: number, checked: checked, blocks: blocks)
    }

    private static func table(_ group: ArraySlice<Piece>, columns: [PresentationIntent.TableColumn], depth: Int) -> Table {
        let alignments: [Table.Alignment] = columns.map {
            switch $0.alignment {
            case .center: .center
            case .right: .trailing
            default: .leading
            }
        }
        var header = Array(repeating: AttributedString(), count: columns.count)
        var rows: [[AttributedString]] = []
        for row in groups(group, depth: depth + 1) {
            guard let first = row.first, depth + 1 < first.path.count else { continue }
            var cells = Array(repeating: AttributedString(), count: columns.count)
            for cell in groups(row, depth: depth + 2) {
                guard let first = cell.first, depth + 2 < first.path.count,
                      case .tableCell(let column) = first.path[depth + 2].kind, cells.indices.contains(column) else { continue }
                cells[column] = inline(cell)
            }
            if case .tableHeaderRow = first.path[depth + 1].kind { header = cells } else { rows.append(cells) }
        }
        return Table(columns: alignments, header: header, rows: rows)
    }

    /// The inline Markdown of a paragraph, a heading or a cell, without the blocks it stood in.
    /// A line break in a paragraph stays a line break, as the agent wrote it.
    private static func inline(_ group: ArraySlice<Piece>) -> AttributedString {
        var result = AttributedString()
        for piece in group {
            var text = AttributedString(piece.text)
            text.presentationIntent = nil
            if let intent = piece.text.inlinePresentationIntent, intent.contains(.softBreak) {
                text = AttributedString("\n")
            }
            // A picture is not drawn: its words stand for it, as a link to it.
            if let image = piece.text.imageURL, piece.text.link == nil {
                text.link = image
                text.imageURL = nil
            }
            result.append(text)
        }
        return result
    }
}
