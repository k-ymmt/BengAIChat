// How the parts look: the colours, the text of a message and how it is read as Markdown, the
// room around the rows of a conversation, and the words read aloud. An app gives one with
// `chatStyle(_:)`; what it does not give is close to what the system draws by itself.
import BengAIChatCore
import SwiftUI

/// The look of the parts of a chat. A value: the parts are drawn again when it changes.
public struct ChatStyle: Equatable, Sendable {
    // MARK: Colours

    /// The text written into the message field. Nil for the system's label colour.
    public var editorText: Color?
    /// Text that stands back: a quote.
    public var muted: Color
    /// The ground of code, in a line of text and as a block.
    public var raised: Color
    /// Lines: a rule, the side of a quote, the lines of a table.
    public var border: Color
    /// What is chosen or marked: a task that is done, the marked candidate, the caret of the field on iOS.
    public var accent: Color

    // MARK: The text of a message

    /// The font of a message's text. Nil for the font the message stands in.
    public var messageFont: Font?
    /// The size of a message's text at the system's default text size: strong words are drawn
    /// in a bold system font of this size, scaled as the body text style is.
    public var messageTextSize: CGFloat
    /// How tall a line of a message's text is, as a multiple of the size of its own text. Nil
    /// for the font's own lines.
    public var messageLineHeight: CGFloat?
    /// The font of a code block in a message.
    public var messageCodeFont: Font
    /// The fonts of headings, the first level first. A deeper level than there are fonts takes the last.
    public var headingFonts: [Font]
    /// How a message's text is read as Markdown where the app wants something other than
    /// Markdown's own rules: which links stay links, and strong words beside letters.
    public var reading: Markdown.Reading

    // MARK: The conversation

    /// The room around the rows of a conversation.
    public var conversation: ConversationMetrics

    // MARK: Words read aloud

    /// What a task's box says to VoiceOver when the task is done, and when it is not.
    public var taskDoneLabel: String
    public var taskOpenLabel: String

    public init(
        editorText: Color? = nil,
        muted: Color = .secondary,
        raised: Color = ChatStyle.systemRaised,
        border: Color = ChatStyle.systemBorder,
        accent: Color = .accentColor,
        messageFont: Font? = nil,
        messageTextSize: CGFloat = ChatStyle.systemBodySize,
        messageLineHeight: CGFloat? = nil,
        messageCodeFont: Font = .callout.monospaced(),
        headingFonts: [Font] = ChatStyle.systemHeadingFonts,
        reading: Markdown.Reading = Markdown.Reading(),
        conversation: ConversationMetrics = ConversationMetrics(),
        taskDoneLabel: String = "Done",
        taskOpenLabel: String = "Not done"
    ) {
        self.editorText = editorText
        self.muted = muted
        self.raised = raised
        self.border = border
        self.accent = accent
        self.messageFont = messageFont
        self.messageTextSize = messageTextSize
        self.messageLineHeight = messageLineHeight
        self.messageCodeFont = messageCodeFont
        self.headingFonts = headingFonts
        self.reading = reading
        self.conversation = conversation
        self.taskDoneLabel = taskDoneLabel
        self.taskOpenLabel = taskOpenLabel
    }

    /// The font of a heading of `level`, the first being 1.
    func headingFont(_ level: Int) -> Font {
        guard !headingFonts.isEmpty else { return .headline }
        return headingFonts[min(max(level, 1), headingFonts.count) - 1]
    }

    // MARK: The system's own

    #if os(macOS)
    /// The size of the body text style at the system's default text size.
    public static let systemBodySize: CGFloat = 13
    /// The system's fill for what is a step raised from its ground.
    public static let systemRaised = Color(nsColor: .tertiarySystemFill)
    public static let systemBorder = Color(nsColor: .separatorColor)
    /// The text styles of headings. Never smaller than the body: the Mac's `.subheadline` is.
    public static let systemHeadingFonts: [Font] = [.title2.bold(), .title3.bold(), .headline]
    #else
    /// The size of the body text style at the system's default text size.
    public static let systemBodySize: CGFloat = 17
    /// The system's fill for what is a step raised from its ground.
    public static let systemRaised = Color(uiColor: .tertiarySystemFill)
    public static let systemBorder = Color(uiColor: .separator)
    /// The text styles of headings.
    public static let systemHeadingFonts: [Font] = [.title2.bold(), .title3.bold(), .headline, .subheadline.bold()]
    #endif
}

/// The room around the rows of a conversation: one column in the middle of the list.
public struct ConversationMetrics: Equatable, Sendable {
    /// How wide the column is at most, with the room on its sides.
    public var maxWidth: CGFloat
    /// The room on either side of the rows.
    public var sidePadding: CGFloat
    /// The room above the first row.
    public var top: CGFloat
    /// The room below the last row.
    public var bottom: CGFloat
    /// The room between two rows.
    public var spacing: CGFloat

    public init(maxWidth: CGFloat = 860, sidePadding: CGFloat = 16, top: CGFloat = 16, bottom: CGFloat = 16, spacing: CGFloat = 14) {
        self.maxWidth = maxWidth
        self.sidePadding = sidePadding
        self.top = top
        self.bottom = bottom
        self.spacing = spacing
    }
}

extension EnvironmentValues {
    /// The look of the parts of a chat that stand in this view.
    @Entry public var chatStyle = ChatStyle()
}

extension View {
    /// Gives the parts of a chat in this view their look.
    public func chatStyle(_ style: ChatStyle) -> some View {
        environment(\.chatStyle, style)
    }

    /// The font and the line height of a message's text, the user's or an agent's, as the
    /// style says. Every line, a heading's and a code block's too, stands the style's
    /// multiple of the size of its own text, as in CSS.
    public func messageText() -> some View {
        modifier(MessageTextStyle())
    }
}

private struct MessageTextStyle: ViewModifier {
    @Environment(\.chatStyle) private var style

    func body(content: Content) -> some View {
        let styled = content.transformEnvironment(\.font) { font in
            if let own = style.messageFont { font = own }
        }
        if let factor = style.messageLineHeight {
            styled.lineHeight(.multiple(factor: factor))
        } else {
            styled
        }
    }
}
