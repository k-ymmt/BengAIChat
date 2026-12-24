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
        /// Each row has a cell for each column, empty where the row wrote none. Rows of
        /// nothing but empty cells after the last row with words are not among them, and a
        /// table of nothing but empty cells is no block at all: Foundation tells of a row
        /// only by its words.
        public var rows: [[AttributedString]]
    }

    /// How a text is read where an app wants something other than Markdown's own rules. What
    /// an app does not say is Markdown as it is written.
    public struct Reading: Hashable, Sendable {
        public enum Links: Hashable, Sendable {
            /// Every link leads where it says.
            case all
            /// Only a link to the web (`http`, `https`) stays a link. Any other (a path, a
            /// scheme of an app's own) is left as its words: where the text names files
            /// the reader cannot open.
            case web
        }

        public var links: Links
        /// Words between two `**` are strong also where Markdown leaves the marks as they
        /// were written. Markdown's rule for the marks was made for text with spaces between
        /// its words: in `これは**「港」**の話` it reads no strong words, since the mark that
        /// opens them stands between a letter and a bracket. With this, every `**` that
        /// Markdown left in a paragraph, a heading or a cell, outside code, is taken with the
        /// next one as the marks around strong words.
        ///
        /// It mends what Markdown left, not what Markdown read: where Markdown itself took
        /// two of the marks for a pair (in `**「一」**と**「二」**` the two in the middle,
        /// around `と`), its reading stands, and the marks left over are paired around it.
        public var strongWhereverMarked: Bool

        public init(links: Links = .all, strongWhereverMarked: Bool = false) {
            self.links = links
            self.strongWhereverMarked = strongWhereverMarked
        }
    }

    /// The blocks of a Markdown text. What cannot be read as Markdown is kept as text.
    public static func blocks(_ text: String, reading: Reading = Reading()) -> [Block] {
        var options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        // Where each run was written is asked only of a text that may hold a task's box:
        // nothing else is looked up in the text as it was written.
        let written = Written(text)
        options.appliesSourcePositionAttributes = written != nil
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            return text.isEmpty ? [] : [.paragraph(AttributedString(text))]
        }
        let pieces = parsed.runs.map { run in
            Piece(path: run.presentationIntent.map { Array($0.components.reversed()) } ?? [], text: parsed[run.range])
        }
        return Reader(reading: reading, written: written).blocks(pieces[...], depth: 0)
    }

    /// The text cut at blank lines outside fenced code blocks, each chunk with the blank lines
    /// that end it, so that a message being written can be read chunk by chunk and only the
    /// last chunk, which the text grows into, read again as characters arrive. Joined, the
    /// chunks are the text again. A construct that spans a blank line (a loose list, an item
    /// continued after one, code set in rather than fenced) is read as separate chunks until
    /// the message is finished, when the whole text is read as one.
    public static func chunks(_ text: String) -> [String] {
        var chunks: [String] = []
        var code = FencedCode()
        var start = text.startIndex
        var position = text.startIndex
        /// Whether the lines since the last cut hold anything but blank lines.
        var written = false
        // A line feed, a carriage return, or the two together (one Character) end a line.
        func lineEnd(from index: String.Index) -> String.Index? { text[index...].firstIndex(where: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }) }
        // A line that Markdown takes for a blank one: nothing but spaces and tabs. A line of other space (a wide space) is text.
        func isBlank(_ line: Substring) -> Bool { line.allSatisfy { $0 == " " || $0 == "\t" } }
        // The column the spaces of a blank line reach: a tab reaches to the next fourth column.
        func reach(_ line: Substring) -> Int { line.reduce(0) { $1 == "\t" ? ($0 / 4 + 1) * 4 : $0 + 1 } }
        while position < text.endIndex {
            let end = lineEnd(from: position)
            let next = end.map { text.index(after: $0) } ?? text.endIndex
            let line = text[position..<(end ?? text.endIndex)]
            if !isBlank(line) {
                code.take(line)
                written = true
            } else if !code.open {
                code.blank(reaching: reach(line))
                // A blank line ends the chunk; the blank lines after it stay with it.
                if written, end != nil {
                    var after = next
                    while after < text.endIndex, let blankEnd = lineEnd(from: after), isBlank(text[after..<blankEnd]) {
                        code.blank(reaching: reach(text[after..<blankEnd]))
                        after = text.index(after: blankEnd)
                    }
                    chunks.append(String(text[start..<after]))
                    start = after
                    written = false
                    position = after
                    continue
                }
            }
            position = next
        }
        if start < text.endIndex || chunks.isEmpty { chunks.append(String(text[start...])) }
        return chunks
    }

    /// Whether the lines of a text are fenced code, followed line by line as Markdown reads
    /// them. A code block stands in a container: the text itself, or a list item, whose
    /// lines are set in as far as the item's words. A fence opens or closes a block only on a
    /// line set in at most three columns from where its container begins, a line left of the
    /// item ends the item and its code with it, and a block may open on the line of the
    /// item's marker (`- ```sh`). So the open list items are followed too, and of the lines
    /// around them as much as tells where an item begins and ends: text that the next line
    /// may go on with, a line under text that makes it a heading, a rule, a quote, HTML that
    /// stands as a block, and a table, whose rows no line goes on with from outside and which
    /// any item breaks off.
    ///
    /// Fenced code in a quote (`> ```) never holds a blank line of the text, and is followed,
    /// through the quotes inside the quote, only to know whether the quote ends in text. Not
    /// followed: a list inside a quote, a tab that reaches across the column an item's words
    /// begin at, and the lines a block of HTML holds after its first, which are read as any
    /// other lines though a fence among them opens no code.
    private struct FencedCode {
        /// The open list items, the outermost first: the column the words of each begin at.
        private var items: [Int] = []
        /// The fence that opened the block the lines are in: its character, how many of it,
        /// and the column its container begins at.
        private var fence: (mark: UInt8, count: Int, base: Int)?
        /// The line before was text that a line may go on with, even a line set in less than
        /// the item the text stands in, or one without the mark of the quote it stands in.
        private var paragraph = false
        /// How many cells the line before holds, were it the header of a table: kept of a line of text.
        private var cells = 0
        /// A line of the text the line before is of was read as the line under a header,
        /// and the line above it held another number of cells: Markdown looks for no table
        /// in that text again.
        private var tried = false
        /// The line before was the line under the header of a table, or a row of one. A line
        /// of the same item and quote is a row too unless it begins something.
        private var table = false
        /// The line before was a line of a quote, or went on with the text of one.
        private var quoted = false
        /// How many quotes, one inside another, the line before stood in: what it was is kept of the innermost.
        private var quotes = 0
        /// The fence that opened the block the lines of the quote are in, and how many quotes that block stands in.
        private var quotedFence: (mark: UInt8, count: Int, quotes: Int)?
        /// The line before was the marker of a list item and nothing else.
        private var bare = false

        /// The lines are in a block of fenced code.
        var open: Bool { fence != nil }

        /// How many of the open items a line whose words begin at `column` stands in. Each
        /// item begins right of the one it stands in, so the items are halved, not gone
        /// through: a text may open thousands on one line.
        private func within(_ column: Int) -> Int {
            var low = 0
            var high = items.count
            while low < high {
                let middle = (low + high) / 2
                if items[middle] > column { high = middle } else { low = middle + 1 }
            }
            return low
        }

        /// A blank line outside code, whose spaces reach `column`.
        mutating func blank(reaching column: Int) {
            paragraph = false
            table = false
            quoted = false
            quotedFence = nil
            // An item that is a marker and nothing else is over with a blank line, unless
            // the line's spaces reach the column its words would begin at.
            if bare, let words = items.last, column < words {
                items.removeLast()
                bare = false
            }
        }

        /// A line that is not blank.
        mutating func take(_ text: Substring) {
            var line = Line(text.utf8)
            line.skipSpace()
            bare = false
            if let open = fence {
                if line.column >= open.base {
                    if line.column - open.base <= 3, line.run(of: open.mark) >= open.count, line.onlySpaceLeft { fence = nil }
                    return
                }
                // Left of the item the block stands in: the item is over, and its code with it.
                fence = nil
            }
            // The items the line stands in.
            let depth = within(line.column)
            var base = depth > 0 ? items[depth - 1] : 0
            /// The line may go on with the text of the line before, in the same item and quote.
            var continues = paragraph
            /// The line may be a row of the table the line before was of.
            var rows = table
            table = false
            let inQuote = quoted
            if depth < items.count || (quoted && !line.isQuote(set: line.column - base)) {
                // Outside an item or the quote the line before stood in: more of its text
                // all the same, unless the line begins something. Such a line keeps the
                // space it is set in with, which the others do not.
                if paragraph, !line.begins(set: line.column - base) {
                    cells = line.cells(afterSpace: line.column > base)
                    return
                }
                items.removeLast(items.count - depth)
                continues = false
                rows = false
                quotedFence = nil
            }
            quoted = false
            while true {
                // Set in four columns or more: more of the text, or code that is set in.
                guard line.column - base <= 3 else {
                    paragraph = continues
                    if continues { cells = line.cells(afterSpace: false) }
                    return
                }
                if let found = line.fence() {
                    fence = (found.mark, found.count, base)
                    paragraph = false
                    return
                }
                // A line under text that makes the text a heading; a rule; a heading; HTML.
                if (continues && line.isUnderline) || line.isRule || line.isHeading || line.isHtml {
                    paragraph = false
                    return
                }
                if line.isQuote(set: 0) {
                    line.stepQuote()
                    takeQuoted(line, continues: continues && inQuote, rows: rows && inQuote)
                    quoted = true
                    return
                }
                guard let words = line.item(interrupting: continues) else {
                    takeWords(line, continues: continues, rows: rows)
                    return
                }
                items.append(words)
                base = words
                continues = false
                rows = false
                if line.atEnd {
                    paragraph = false
                    bare = true
                    return
                }
            }
        }

        /// A line of words, from where `line` stands: a row of the table the line before was
        /// of (`rows`), the line under the header of a table when the line before was text
        /// (`continues`) of as many cells, or text.
        private mutating func takeWords(_ line: Line, continues: Bool, rows: Bool) {
            if rows {
                table = true
                paragraph = false
                return
            }
            if continues, !tried, let under = line.cellsUnderHeader {
                if under == cells {
                    table = true
                    paragraph = false
                    return
                }
                tried = true
            }
            if !continues { tried = false }
            paragraph = true
            cells = line.cells(afterSpace: false)
        }

        /// What a line of a quote holds after its mark: whether the quote ends in text, which
        /// the next line may go on with. `continues`: the line before was text of the quote;
        /// `rows`: it was of a table in the quote.
        private mutating func takeQuoted(_ rest: Line, continues: Bool, rows: Bool) {
            var line = rest
            var continues = continues
            var rows = rows
            // The quotes the line stands in, one inside another: a mark for each.
            var quotes = 1
            var set = 0
            while true {
                let from = line.column
                line.skipSpace()
                set = line.column - from
                if let open = quotedFence, open.quotes == quotes {
                    // A line of the code: a mark after these is a letter of it.
                    if set <= 3, line.run(of: open.mark) >= open.count, line.onlySpaceLeft { quotedFence = nil }
                    paragraph = false
                    return
                }
                guard line.isQuote(set: set) else { break }
                line.stepQuote()
                quotes += 1
            }
            // Outside the quote the code stood in: that quote is over, and its code with it.
            quotedFence = nil
            if quotes != self.quotes {
                // Fewer marks than the line before: more of its text all the same, unless the
                // line begins something. More marks begin a quote inside, which breaks the text off.
                if quotes < self.quotes, continues, !line.atEnd, !line.begins(set: set) {
                    cells = line.cells(afterSpace: set > 0)
                    return
                }
                continues = false
                rows = false
            }
            self.quotes = quotes
            if line.atEnd {
                paragraph = false
            } else if set > 3 {
                paragraph = continues
                if continues { cells = line.cells(afterSpace: false) }
            } else if let found = line.fence() {
                quotedFence = (found.mark, found.count, quotes)
                paragraph = false
            } else if (continues && line.isUnderline) || line.isRule || line.isHeading || line.isHtml {
                paragraph = false
            } else {
                takeWords(line, continues: continues, rows: rows)
            }
        }
    }

    /// A line of the text, read from its left: where the reading stands, and the column that is.
    private struct Line {
        private let bytes: Substring.UTF8View
        private var at: Substring.UTF8View.Index
        /// The column the reading stands at: a tab reaches to the next fourth column.
        private(set) var column = 0
        /// No rule of `mark` stands anywhere from where the reading stood up to `at`: a
        /// line of many markers is not read to its end once for each of them.
        private var noRule: (mark: UInt8, at: Substring.UTF8View.Index)?

        init(_ bytes: Substring.UTF8View) {
            self.bytes = bytes
            at = bytes.startIndex
        }

        var atEnd: Bool { at == bytes.endIndex }
        private var byte: UInt8? { atEnd ? nil : bytes[at] }
        private static func isSpace(_ byte: UInt8?) -> Bool { byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") }

        private mutating func step() {
            column = bytes[at] == UInt8(ascii: "\t") ? (column / 4 + 1) * 4 : column + 1
            at = bytes.index(after: at)
        }

        mutating func skipSpace() {
            while Self.isSpace(byte) { step() }
        }

        /// Reads over the `mark`s that stand here: how many there were.
        mutating func run(of mark: UInt8) -> Int {
            var count = 0
            while byte == mark {
                step()
                count += 1
            }
            return count
        }

        /// Nothing but spaces and tabs is left of the line.
        var onlySpaceLeft: Bool { bytes[at...].allSatisfy { Self.isSpace($0) } }

        /// The fence that opens a code block here: three or more ` or ~. A line of ` that
        /// has another ` after them is no fence: it is code in a line of text.
        func fence() -> (mark: UInt8, count: Int)? {
            guard let mark = byte, mark == UInt8(ascii: "`") || mark == UInt8(ascii: "~") else { return nil }
            var rest = self
            let count = rest.run(of: mark)
            guard count >= 3 else { return nil }
            if mark == UInt8(ascii: "`"), bytes[rest.at...].contains(mark) { return nil }
            return (mark, count)
        }

        /// A rule stands here: three or more of `*`, `-` or `_`, with nothing but spaces among them.
        var isRule: Bool {
            mutating get {
                guard let mark = byte, mark == UInt8(ascii: "*") || mark == UInt8(ascii: "-") || mark == UInt8(ascii: "_") else { return false }
                if let noRule, noRule.mark == mark, at <= noRule.at { return false }
                var count = 0
                var index = at
                while index < bytes.endIndex {
                    if bytes[index] == mark {
                        count += 1
                    } else if !Self.isSpace(bytes[index]) {
                        noRule = (mark, index)
                        return false
                    }
                    index = bytes.index(after: index)
                }
                if count < 3 { noRule = (mark, bytes.endIndex) }
                return count >= 3
            }
        }

        /// How many cells the rest of the line holds as the header of a table: its words
        /// between `|`, of which one may stand before the first and one after the last. A
        /// `|` after a backslash is a letter of its cell. `afterSpace`: space stands before the
        /// line's words and is kept with them, when a first `|` ends a cell of that space.
        func cells(afterSpace: Bool) -> Int {
            var rest = self
            var count = 0
            if rest.byte == UInt8(ascii: "|") {
                rest.step()
                rest.skipSpace()
                if afterSpace { count = 1 }
            }
            while !rest.atEnd {
                var letters = false
                while let byte = rest.byte, byte != UInt8(ascii: "|") {
                    rest.step()
                    // Whatever is written after a backslash is a letter, also a `|`.
                    if byte == UInt8(ascii: "\\"), let escaped = rest.byte, Self.isPunctuation(escaped) { rest.step() }
                    letters = true
                }
                let ended = rest.byte == UInt8(ascii: "|")
                if ended {
                    rest.step()
                    rest.skipSpace()
                }
                if letters || ended { count += 1 }
                if !ended { break }
            }
            return count
        }

        /// How many cells the rest of the line names as the line under the header of a
        /// table (`| --- | :-: |`): each `-`s, with a `:` before or after them or both. Nil
        /// for any other line.
        var cellsUnderHeader: Int? {
            var rest = self
            var count = 0
            if rest.byte == UInt8(ascii: "|") { rest.step() }
            while true {
                rest.skipSpace()
                if rest.byte == UInt8(ascii: ":") { rest.step() }
                guard rest.run(of: UInt8(ascii: "-")) > 0 else { return nil }
                if rest.byte == UInt8(ascii: ":") { rest.step() }
                rest.skipSpace()
                count += 1
                if rest.atEnd { return count }
                guard rest.byte == UInt8(ascii: "|") else { return nil }
                rest.step()
                if rest.onlySpaceLeft { return count }
            }
        }

        private static func isPunctuation(_ byte: UInt8) -> Bool {
            (0x21...0x2F).contains(byte) || (0x3A...0x40).contains(byte) || (0x5B...0x60).contains(byte) || (0x7B...0x7E).contains(byte)
        }

        /// Nothing but `=`, or nothing but `-`, stands here: under a line of text, the line that makes it a heading.
        var isUnderline: Bool {
            guard let mark = byte, mark == UInt8(ascii: "=") || mark == UInt8(ascii: "-") else { return false }
            var rest = self
            _ = rest.run(of: mark)
            return rest.onlySpaceLeft
        }

        /// A heading begins here: one to six `#` and a space, or nothing, after them.
        var isHeading: Bool {
            var rest = self
            let count = rest.run(of: UInt8(ascii: "#"))
            return (1...6).contains(count) && (rest.atEnd || Self.isSpace(rest.byte))
        }

        /// Reads over the marker of a list item that begins here, and the spaces after it:
        /// the column the item's words begin at. Nil, and nothing read, where no item begins.
        /// `interrupting`: the line before was text, which only an item with words, and of
        /// numbered items only one numbered 1, breaks off.
        mutating func item(interrupting: Bool) -> Int? {
            var rest = self
            var first = true
            if let mark = rest.byte, mark == UInt8(ascii: "-") || mark == UInt8(ascii: "+") || mark == UInt8(ascii: "*") {
                rest.step()
            } else {
                var digits = 0
                var number = 0
                while let digit = rest.byte, digit >= UInt8(ascii: "0"), digit <= UInt8(ascii: "9"), digits < 10 {
                    number = number * 10 + Int(digit - UInt8(ascii: "0"))
                    digits += 1
                    rest.step()
                }
                guard (1...9).contains(digits), rest.byte == UInt8(ascii: ".") || rest.byte == UInt8(ascii: ")") else { return nil }
                rest.step()
                first = number == 1
            }
            guard rest.atEnd || Self.isSpace(rest.byte) else { return nil }
            let marker = rest.column
            rest.skipSpace()
            if interrupting, rest.atEnd || !first { return nil }
            self = rest
            // An item without words, or with words set in five columns or more, which are
            // code: its words begin one column after the marker.
            return atEnd || column - marker >= 5 ? marker + 1 : column
        }

        /// The elements whose tag, opening or closing, breaks off text: those of CommonMark,
        /// of its versions 0.29 and 0.31 both.
        private static let blockElements: Set<String> = [
            "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption", "center", "col", "colgroup",
            "dd", "details", "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer", "form", "frame",
            "frameset", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr", "html", "iframe", "legend", "li", "link",
            "main", "menu", "menuitem", "nav", "noframes", "ol", "optgroup", "option", "p", "param", "search", "section",
            "source", "summary", "table", "tbody", "td", "tfoot", "th", "thead", "title", "tr", "track", "ul",
        ]
        /// The elements whose opening tag alone does, and not when `/>` ends its name.
        private static let spanningElements: Set<String> = ["pre", "script", "style", "textarea"]

        /// HTML that breaks off text begins here: a comment, a declaration, an instruction,
        /// or the tag of an element that stands as a block (`<!--`, `<?`, `<!` and a letter,
        /// `<![CDATA[`, and a tag whose name a space, a tab, `>`, `/>` or the line ends). No
        /// line goes on with it as with text. A tag of any other element breaks off no text.
        var isHtml: Bool {
            guard byte == UInt8(ascii: "<") else { return false }
            let rest = bytes[bytes.index(after: at)...]
            if rest.starts(with: "!--".utf8) || rest.starts(with: "?".utf8) || rest.starts(with: "![CDATA[".utf8) { return true }
            var index = rest.startIndex
            func letter(_ byte: UInt8) -> UInt8? {
                switch byte {
                case UInt8(ascii: "a")...UInt8(ascii: "z"): byte
                case UInt8(ascii: "A")...UInt8(ascii: "Z"): byte + 32
                default: nil
                }
            }
            if rest.first == UInt8(ascii: "!") {
                index = rest.index(after: index)
                return index < rest.endIndex && letter(rest[index]) != nil
            }
            let closing = rest.first == UInt8(ascii: "/")
            if closing { index = rest.index(after: index) }
            var name: [UInt8] = []
            while index < rest.endIndex, name.count <= 10,
                  let next = letter(rest[index]) ?? ((UInt8(ascii: "0")...UInt8(ascii: "9")).contains(rest[index]) ? rest[index] : nil) {
                name.append(next)
                index = rest.index(after: index)
            }
            let ended = index == rest.endIndex || Self.isSpace(rest[index]) || rest[index] == UInt8(ascii: ">")
            let named = String(decoding: name, as: UTF8.self)
            if !closing, Self.spanningElements.contains(named) { return ended }
            return Self.blockElements.contains(named) && (ended || rest[index...].starts(with: "/>".utf8))
        }

        /// Reads over the mark of a quote that stands here, and the one space after it.
        mutating func stepQuote() {
            step()
            if byte == UInt8(ascii: " ") { step() }
        }

        /// A line of a quote begins here, on a line set in `set` columns from where its container begins.
        func isQuote(set: Int) -> Bool {
            set <= 3 && byte == UInt8(ascii: ">")
        }

        /// Something begins here that breaks off the text of the line before: a line set in
        /// `set` columns from where its container begins.
        func begins(set: Int) -> Bool {
            guard set <= 3 else { return false }
            var rest = self
            if fence() != nil || rest.isRule || isHeading || isHtml || byte == UInt8(ascii: ">") { return true }
            // The text broken off is not of the container the item would stand in: any item does.
            return rest.item(interrupting: false) != nil
        }
    }

    // MARK: - Reading

    /// A run of the parsed text with the blocks it stands in, the outermost first.
    private struct Piece {
        var path: [PresentationIntent.IntentType]
        var text: AttributedSubstring
    }

    /// The text as it was written, line by line, for a text that may hold a task's box
    /// (`[ ]`, `[x]`): Foundation hands the box on as the letters it is made of, and the same
    /// letters written any other way (`\[x\]`, `&#91;x]`) too. Only the text as it was
    /// written tells them apart.
    private struct Written {
        /// Where each line begins and ends in `bytes`.
        private var lines: [Range<Int>] = []
        private let bytes: [UInt8]

        private static let open = UInt8(ascii: "["), close = UInt8(ascii: "]"), space = UInt8(ascii: " ")
        private static func isMark(_ byte: UInt8) -> Bool { byte == space || byte == UInt8(ascii: "x") || byte == UInt8(ascii: "X") }

        /// Nil for a text that holds no box as it is written: none of its items is a task.
        init?(_ text: String) {
            let bytes = Array(text.utf8)
            guard bytes.count >= 3, (0...(bytes.count - 3)).contains(where: { bytes[$0] == Self.open && Self.isMark(bytes[$0 + 1]) && bytes[$0 + 2] == Self.close }) else { return nil }
            self.bytes = bytes
            // A line ends at a line feed, at a carriage return, or at the two together.
            var start = 0
            var index = 0
            while index < bytes.count {
                let byte = bytes[index]
                if byte == 0x0A || byte == 0x0D {
                    lines.append(start..<index)
                    if byte == 0x0D, index + 1 < bytes.count, bytes[index + 1] == 0x0A { index += 1 }
                    start = index + 1
                }
                index += 1
            }
            lines.append(start..<bytes.count)
        }

        /// The box written at `position`, checked or not: `[`, a space or an x, `]`, and a
        /// space or a tab after them. Nil where anything else is written.
        func box(at position: AttributedString.MarkdownSourcePosition) -> Bool? {
            guard lines.indices.contains(position.startLine - 1) else { return nil }
            let line = lines[position.startLine - 1]
            let at = line.lowerBound + position.startColumn - 1
            guard at >= line.lowerBound, at + 3 < line.upperBound, bytes[at] == Self.open, Self.isMark(bytes[at + 1]), bytes[at + 2] == Self.close,
                  bytes[at + 3] == Self.space || bytes[at + 3] == UInt8(ascii: "\t") else { return nil }
            return bytes[at + 1] != Self.space
        }
    }

    /// Turns the runs of a parsed text into blocks.
    private struct Reader {
        let reading: Reading
        /// The text as it was written. Nil for a text without a task's box.
        let written: Written?

        /// The pieces cut where the block at `depth` changes. Pieces in no block that deep (text
        /// Foundation marked as no block, as HTML) go together.
        private func groups(_ pieces: ArraySlice<Piece>, depth: Int) -> [ArraySlice<Piece>] {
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

        func blocks(_ pieces: ArraySlice<Piece>, depth: Int) -> [Block] {
            groups(pieces, depth: depth).flatMap { block($0, depth: depth) }
        }

        private func block(_ group: ArraySlice<Piece>, depth: Int) -> [Block] {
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

        private func item(_ group: ArraySlice<Piece>, depth: Int) -> Item {
            var number = 1
            if let first = group.first, depth < first.path.count, case .listItem(let ordinal) = first.path[depth].kind { number = ordinal }
            var blocks = blocks(group, depth: depth + 1)
            // GitHub's task list: Foundation leaves the box as text at the start of the item.
            // It is a box where the item's first paragraph begins with one as it was written:
            // not the same letters in code or strong words, in a link, or written with a
            // backslash or as an entity, which show the letters and are no box.
            var checked: Bool?
            if let written, let first = group.first, first.text.inlinePresentationIntent == nil, first.text.link == nil, first.text.imageURL == nil,
               let position = first.text.markdownSourcePosition, let box = written.box(at: position),
               case .paragraph(var text) = blocks.first, text.characters.count >= 4 {
                checked = box
                text.removeSubrange(text.startIndex..<text.characters.index(text.startIndex, offsetBy: 4))
                blocks[0] = .paragraph(text)
            }
            return Item(number: number, checked: checked, blocks: blocks)
        }

        private func table(_ group: ArraySlice<Piece>, columns: [PresentationIntent.TableColumn], depth: Int) -> Table {
            let alignments: [Table.Alignment] = columns.map {
                switch $0.alignment {
                case .center: .center
                case .right: .trailing
                default: .leading
                }
            }
            let empty = Array(repeating: AttributedString(), count: columns.count)
            var header = empty
            var rows: [[AttributedString]] = []
            for row in groups(group, depth: depth + 1) {
                guard let first = row.first, depth + 1 < first.path.count else { continue }
                var cells = empty
                for cell in groups(row, depth: depth + 2) {
                    guard let first = cell.first, depth + 2 < first.path.count,
                          case .tableCell(let column) = first.path[depth + 2].kind, cells.indices.contains(column) else { continue }
                    cells[column] = inline(cell)
                }
                switch first.path[depth + 1].kind {
                case .tableHeaderRow:
                    header = cells
                case .tableRow(let index):
                    // A row with nothing in its cells has no run: the row's number, the first
                    // below the header being 1, tells how many were left out before this one.
                    while rows.count < index - 1 { rows.append(empty) }
                    rows.append(cells)
                default:
                    rows.append(cells)
                }
            }
            return Table(columns: alignments, header: header, rows: rows)
        }

        /// The inline Markdown of a paragraph, a heading or a cell, without the blocks it stood in.
        /// A line break in a paragraph stays a line break, as the agent wrote it.
        private func inline(_ group: ArraySlice<Piece>) -> AttributedString {
            var result = AttributedString()
            for piece in group {
                var text = AttributedString(piece.text)
                text.presentationIntent = nil
                // Where it was written is this reader's to know, not a view's.
                text.markdownSourcePosition = nil
                if let intent = piece.text.inlinePresentationIntent, intent.contains(.softBreak) {
                    text = AttributedString("\n")
                }
                // A picture is not drawn: its words stand for it, as a link to it.
                if let image = piece.text.imageURL, piece.text.link == nil {
                    text.link = image
                    text.imageURL = nil
                }
                if reading.links == .web, let link = text.link, !["http", "https"].contains(link.scheme?.lowercased()) {
                    text.link = nil
                }
                result.append(text)
            }
            return reading.strongWhereverMarked ? Self.strongWhereMarked(result) : result
        }

        /// `text` with every `**` Markdown left in it, outside code and raw HTML, taken with
        /// the next one as the marks around strong words. A mark with none after it stays as
        /// it is written: the words of a message still being written.
        private static func strongWhereMarked(_ text: AttributedString) -> AttributedString {
            /// Letters that are kept as they were written: code, and raw HTML.
            let verbatim: InlinePresentationIntent = [.code, .inlineHTML, .blockHTML]
            // The marks, found in the text as Markdown left it: nothing is looked for in a
            // text that marks were taken out of, where letters that stood apart may have
            // come together as one.
            var marks: [Range<AttributedString.Index>] = []
            var from = text.startIndex
            while let found = text[from...].range(of: "**") {
                if text[found].runs.contains(where: { $0.inlinePresentationIntent?.isDisjoint(with: verbatim) == false }) {
                    // One of the two is a letter kept as written: the other may be a mark's first.
                    from = text.characters.index(after: found.lowerBound)
                } else {
                    marks.append(found)
                    from = found.upperBound
                }
            }
            var result = AttributedString()
            /// Up to where `text` is taken into `result`.
            var taken = text.startIndex
            var index = 0
            while index + 1 < marks.count {
                let opening = marks[index], closing = marks[index + 1]
                guard closing.lowerBound > opening.upperBound else {
                    // Nothing between the two: the first is no mark of anything.
                    index += 1
                    continue
                }
                result.append(text[taken..<opening.lowerBound])
                result.append(AttributedString(text[opening.upperBound..<closing.lowerBound]).transformingAttributes(\.inlinePresentationIntent) { intent in
                    intent.value = (intent.value ?? []).union(.stronglyEmphasized)
                })
                taken = closing.upperBound
                index += 2
            }
            guard taken > text.startIndex else { return text }
            result.append(text[taken...])
            return result
        }
    }
}
