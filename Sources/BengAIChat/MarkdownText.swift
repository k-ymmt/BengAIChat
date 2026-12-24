// An agent's message drawn as Markdown: headings, paragraphs, lists, task boxes, quotes,
// code, tables and rules. The text is read into blocks by `Markdown` (BengAIChatCore); this
// only draws them, as the chat's style says (`ChatStyle`).
import BengAIChatCore
import SwiftUI

/// An agent's message, or any text written as Markdown. `writing` for one still being
/// written: it is read chunk by chunk, and only the chunk it grows into is read again as
/// characters arrive. It is read as the chat's style says (`ChatStyle.reading`).
///
/// Its text can be selected. Put no accessibility label on it: give one to a view around it.
public struct MarkdownText: View {
    private let text: String
    private let writing: Bool

    @Environment(\.chatStyle) private var style

    public init(text: String, writing: Bool = false) {
        self.text = text
        self.writing = writing
    }

    /// A text and how it was read.
    private struct Read: Hashable {
        /// As it is spelled: two spellings of the same letters are two texts, whose links
        /// lead where each of them says.
        var text: Spelled
        var reading: Markdown.Reading
    }

    /// The texts read before: a message being written is drawn again for each piece that
    /// arrives, and a conversation draws a finished one again whenever it comes into view.
    @MainActor private static var read: [Read: [Markdown.Block]] = [:]

    @MainActor private static func blocks(_ text: String, reading: Markdown.Reading, keep: Bool, room: Int = 500) -> [Markdown.Block] {
        let key = Read(text: Spelled(text), reading: reading)
        if let known = read[key] { return known }
        let blocks = Markdown.blocks(text, reading: reading)
        // The chunk a message is still being written into is a new text with each piece
        // that arrives, and is never read as it was again: it is not kept.
        guard keep else { return blocks }
        // Kept small: what the screens show now, not every message ever drawn. `room` is
        // more than one message's chunks, or a long one would be read whole for every piece.
        if read.count >= room { read.removeAll(keepingCapacity: true) }
        read[key] = blocks
        return blocks
    }

    public var body: some View {
        let blocks: [Markdown.Block] = if writing {
            {
                let chunks = Markdown.chunks(text)
                let room = max(500, chunks.count * 2)
                return chunks.indices.flatMap { Self.blocks(chunks[$0], reading: style.reading, keep: $0 < chunks.count - 1, room: room) }
            }()
        } else {
            Self.blocks(text, reading: style.reading, keep: true)
        }
        MarkdownBlocks(blocks: blocks)
            .messageText()
            .textSelection(.enabled)
    }
}

/// Blocks one under another: a message's, a quote's or a list item's.
private struct MarkdownBlocks: View {
    let blocks: [Markdown.Block]
    /// How many lists these blocks stand in, for the bullet of a list among them.
    var listDepth = 0
    var spacing: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                MarkdownBlockView(block: block, listDepth: listDepth)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MarkdownBlockView: View {
    let block: Markdown.Block
    let listDepth: Int

    @Environment(\.chatStyle) private var style

    var body: some View {
        switch block {
        case .paragraph(let text):
            InlineText(text: text, style: style)
                .fixedSize(horizontal: false, vertical: true)
        case .heading(let level, let text):
            // The whole heading is bold already: its strong words are drawn as the rest.
            Text(styled(text, strongSize: nil, raised: style.raised))
                .font(style.headingFont(level))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, level <= 2 ? 6 : 2)
                .accessibilityAddTraits(.isHeader)
        case .list(let list):
            MarkdownList(list: list, depth: listDepth)
        case .quote(let blocks):
            // A quote holds blocks, and blocks hold quotes: the view is erased where it repeats.
            AnyView(MarkdownBlocks(blocks: blocks, listDepth: listDepth))
                .foregroundStyle(style.muted)
                .padding(.leading, 13)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(style.border)
                        .frame(width: 3)
                }
        case .code(_, let text):
            CodeBlock(text: text, maxHeight: 360, font: style.messageCodeFont)
        case .table(let table):
            MarkdownTable(table: table)
        case .rule:
            Rectangle()
                .fill(style.border)
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }
}

/// Inline Markdown in the message's font (`messageText`).
private struct InlineText: View {
    let text: AttributedString
    let raised: Color
    /// The size of the message's text, as the user's text size makes it.
    @ScaledMetric private var size: CGFloat

    init(text: AttributedString, style: ChatStyle) {
        self.text = text
        raised = style.raised
        _size = ScaledMetric(wrappedValue: style.messageTextSize, relativeTo: .body)
    }

    var body: some View {
        Text(styled(text, strongSize: size, raised: raised))
    }
}

/// The inline Markdown as SwiftUI draws it, with code on a raised ground. Strong words get a
/// bold system font of `strongSize`: drawn bold in the body's text style alone, as SwiftUI
/// draws `**…**`, Japanese in them stays in the regular weight.
private func styled(_ text: AttributedString, strongSize: CGFloat?, raised: Color) -> AttributedString {
    var text = text
    for run in text.runs {
        guard let intent = run.inlinePresentationIntent else { continue }
        if intent.contains(.code) {
            text[run.range].backgroundColor = raised
        }
        if let strongSize, intent.contains(.stronglyEmphasized) {
            var font = Font.system(size: strongSize, weight: .bold, design: intent.contains(.code) ? .monospaced : .default)
            if intent.contains(.emphasized) { font = font.italic() }
            text[run.range].font = font
        }
    }
    return text
}

private struct MarkdownList: View {
    let list: Markdown.List
    let depth: Int

    @Environment(\.chatStyle) private var style

    var body: some View {
        let widest = list.items.map(\.number).max() ?? 1
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(list.items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    marker(item, widest: widest)
                    AnyView(MarkdownBlocks(blocks: item.blocks, listDepth: depth + 1, spacing: 6))
                }
            }
        }
    }

    @ViewBuilder private func marker(_ item: Markdown.Item, widest: Int) -> some View {
        if let checked = item.checked {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .foregroundStyle(checked ? AnyShapeStyle(style.accent) : AnyShapeStyle(.secondary))
                .accessibilityLabel(checked ? style.taskDoneLabel : style.taskOpenLabel)
        } else if list.ordered {
            // As wide as the widest number, so that the items' text starts in one line.
            Text(verbatim: "\(widest).")
                .hidden()
                .overlay(alignment: .trailing) {
                    Text(verbatim: "\(item.number).")
                }
                .monospacedDigit()
        } else {
            Text(verbatim: ["•", "◦", "▪"][depth % 3])
                .foregroundStyle(.secondary)
        }
    }
}

/// A table, scrolling sideways when it is wider than the message, as `NestedScroll` does, which
/// hands a scroll it cannot take on to the conversation. Each column is as wide as its widest
/// cell, and a cell wraps rather than grow wider than `cellWidth`.
private struct MarkdownTable: View {
    let table: Markdown.Table
    private let cellWidth: CGFloat = 240

    @Environment(\.chatStyle) private var style

    var body: some View {
        NestedScroll {
            Grid(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline), horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(table.header.indices, id: \.self) { column in
                        cell(table.header[column], column: column)
                            .fontWeight(.semibold)
                            .gridColumnAlignment(alignment(column).horizontal)
                    }
                }
                ForEach(table.rows.indices, id: \.self) { row in
                    Rectangle()
                        .fill(style.border)
                        .frame(height: row == 0 ? 1.5 : 0.5)
                        .gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(table.rows[row].indices, id: \.self) { column in
                            cell(table.rows[row][column], column: column)
                        }
                    }
                }
            }
            .padding(.vertical, 2)
            .overlay {
                RoundedRectangle(cornerRadius: 6).strokeBorder(style.border, lineWidth: 1)
            }
        }
    }

    private func alignment(_ column: Int) -> Alignment {
        switch table.columns[column] {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private func cell(_ text: AttributedString, column: Int) -> some View {
        let alignment = alignment(column)
        return WidthLimit(width: cellWidth) {
            InlineText(text: text, style: style)
                .multilineTextAlignment(alignment == .trailing ? .trailing : alignment == .center ? .center : .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }
}

/// Its content at the width offered, but never wider than `width`, also where the width
/// offered is none (in a view that scrolls sideways), so that a long text wraps there.
private struct WidthLimit: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        return content.sizeThatFits(ProposedViewSize(width: min(proposal.width ?? width, width), height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}
