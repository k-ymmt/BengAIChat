// The demo's one screen: the conversation in `ConversationList`, with the field floating over
// its end and the candidates of a slash above the field.
import BengAIChat
import BengAIChatCore
import SwiftUI

@main
struct DemoApp: App {
    var body: some Scene {
        WindowGroup {
            DemoScreen()
        }
    }
}

/// A row of the demo's conversation.
struct DemoRow: ConversationRowValue {
    enum Kind: Equatable {
        /// Older messages are being read.
        case readingOlder
        case message(DemoMessage)
        /// The answer being written: a view that follows the chat itself, so that a character draws nothing else.
        case writing
    }

    let id: String
    let kind: Kind

    /// The sign above the messages gives way to the page it stands for.
    var keepsPlace: Bool { kind != .readingOlder }

    func estimatedHeight(width: Double) -> Double {
        switch kind {
        case .readingOlder: 32
        case .message(let message): Self.estimatedHeight(characters: message.text.count, width: width)
        case .writing: 40
        }
    }
}

struct DemoScreen: View {
    @State private var chat = DemoChat()
    /// Whether the parts are drawn in a style of the demo's own, or as the system draws.
    @State private var styled = false
    @State private var mark = SlashMark()
    /// The candidates shown above the field: what the chat offers, a frame later.
    @State private var shown: [SlashMatch<DemoCommand>]?
    @State private var focused = false

    private var rows: [DemoRow] {
        var rows: [DemoRow] = []
        if chat.readingOlder { rows.append(DemoRow(id: "older", kind: .readingOlder)) }
        rows += chat.messages.map { DemoRow(id: "message-\($0.id)", kind: .message($0)) }
        if chat.writing != nil { rows.append(DemoRow(id: "writing", kind: .writing)) }
        return rows
    }

    var body: some View {
        NavigationStack {
            ConversationList(
                rows: rows,
                sends: chat.sends,
                onNearBeginning: chat.olderPages > 0 && !chat.readingOlder ? { chat.readOlder() } : nil
            ) { row in
                switch row.kind {
                case .readingOlder:
                    ProgressView().frame(maxWidth: .infinity)
                case .message(let message):
                    MessageView(message: message)
                case .writing:
                    WritingView(chat: chat)
                }
            }
            .safeAreaInset(edge: .bottom) { composer }
            .navigationTitle("BengAIChat")
            .toolbar {
                Toggle("Styled", isOn: $styled)
            }
        }
        .chatStyle(styled ? Self.style : ChatStyle())
    }

    /// A look of the demo's own, to see that the parts take one.
    private static let style = ChatStyle(
        muted: .brown,
        raised: .orange.opacity(0.15),
        border: .orange.opacity(0.5),
        accent: .orange,
        messageFont: .system(size: 16, design: .serif),
        messageTextSize: 16,
        messageLineHeight: 1.6,
        messageCodeFont: .system(size: 13, design: .monospaced),
        conversation: ConversationMetrics(maxWidth: 640, sidePadding: 24, spacing: 20)
    )

    private var composer: some View {
        let typing = focused ? chat.candidates : nil
        let candidates = typing == nil ? nil : shown
        return VStack(spacing: 6) {
            if let candidates {
                SlashCandidatesView(candidates: candidates, marked: markedIndex(candidates), maxHeight: 220, accessibilityLabel: "Commands", take: chat.take) {
                    if candidates.isEmpty {
                        Text("Nothing by that name").foregroundStyle(.secondary).padding(8)
                    }
                } row: { match in
                    HStack {
                        Text(verbatim: "/\(match.candidate.name)").font(.callout.monospaced())
                        Spacer()
                        Text(match.candidate.summary).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                MessageEditor(
                    text: chat.draft,
                    caret: chat.completion.caret,
                    placeholder: "Message, or / for more",
                    accessibilityLabel: "Message",
                    onChange: chat.edit,
                    onCaret: chat.move,
                    onKey: { key in
                        key.act(on: focused && shown != nil ? chat.candidates : nil, mark: $mark, take: chat.take, close: chat.closeCandidates)
                    },
                    onFocus: { focused = $0 },
                    onSubmit: chat.send
                )
                .forgetting($mark, with: chat.candidates)
                Button("Send", systemImage: "arrow.up.circle.fill", action: chat.send)
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .buttonStyle(.plain)
                    .disabled(!chat.canSend)
            }
        }
        .padding(10)
        .showing(typing, in: $shown) { focused ? chat.candidates : nil }
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    /// The candidate the keys act on, where there are keys for it.
    private func markedIndex(_ candidates: [SlashMatch<DemoCommand>]) -> Int? {
        #if os(macOS)
        mark.index(in: candidates)
        #else
        nil
        #endif
    }
}

private struct MessageView: View {
    let message: DemoMessage
    @Environment(\.chatStyle) private var style

    var body: some View {
        switch message.author {
        case .user:
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .messageText()
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(style.raised, in: RoundedRectangle(cornerRadius: 16))
            }
        case .agent:
            MarkdownText(text: message.text)
        }
    }
}

/// The answer being written, drawn again for each piece that arrives; nothing around it is.
private struct WritingView: View {
    let chat: DemoChat

    var body: some View {
        MarkdownText(text: chat.writing ?? "", writing: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            // On a group around it: a label on text that can be selected takes the text's place.
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Answer being written")
    }
}
