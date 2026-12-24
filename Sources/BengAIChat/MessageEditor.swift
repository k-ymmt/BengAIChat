// The field a message is written in, on each system: the text, where the caret stands in
// it, the keys the candidates of a name typed after a slash take first, and whether the user
// is in it. What stands around it (a send button, a frame) is the app's.
import BengAIChatCore
import SwiftUI

/// The field a message is written in. It starts `lines.lowerBound` lines high and grows with
/// its text up to `lines.upperBound` lines; past that it scrolls.
///
/// It holds no text of its own: it shows `text` with the caret at `caret`, counted in UTF-16
/// code units, tells what the user wrote with where the caret then stands (`onChange`), and
/// the caret alone when only that moved (`onCaret`). It puts the caret where the app says
/// when the app moved it itself, which is after a candidate was taken into the text.
///
/// An input method's conversion is left alone: a Return that confirms one neither sends nor
/// breaks the line, and no key is asked of `onKey` while one is in progress. Only a text or
/// a caret of the app's own ends one: it is confirmed, as its letters stand, before the
/// app's text is put in. A caret of the app's alone keeps the letters where they are.
///
/// The app keeps the caret as the field tells it, from `onChange` and from `onCaret`: a
/// `caret` that is not the one the field told last is taken for the app's own, and the
/// field's caret is put there. It keeps them at once, inside those closures: once it was
/// told something the field is drawn again with what the app holds then, and a text or a
/// caret that is not the one told is the app's own (a message sent in the same turn of the
/// run loop as its last letter leaves an empty field).
///
/// On the Mac the keys the candidates take are asked of `onKey` first, and Return does what
/// `returnKey` says. On iOS no key is asked and Return always breaks the line: a candidate
/// is taken by touching it, and a button of the app's sends.
public struct MessageEditor: View {
    /// What Return does on the Mac.
    public enum ReturnKey: Sendable {
        /// Return sends (`onSubmit`), and Shift+Return breaks the line.
        case sends
        /// Return breaks the line. The app sends by a key of its own (a button's keyboard shortcut).
        case breaksLine
    }

    private let text: String
    private let caret: Int
    private let placeholder: String
    private let label: String?
    private let lines: ClosedRange<Int>
    private let returnKey: ReturnKey
    private let onChange: (String, Int) -> Void
    private let onCaret: (Int) -> Void
    private let onKey: (SlashKey) -> Bool
    private let onFocus: (Bool) -> Void
    private let onSubmit: () -> Void

    @Environment(\.chatStyle) private var style

    /// Counts what the field told the app, so that the field is drawn again each time, with
    /// what the app holds then. SwiftUI draws a view again only when what it is given is not
    /// what it was given last, and an app may hold, a moment after it was told, just what
    /// it held when the field was last drawn: a word written and sent before the views were
    /// drawn again leaves the app with the empty text it had, and the field, never drawn
    /// again, would keep the word.
    @State private var told = 0

    /// - Parameters:
    ///   - text: What the field holds.
    ///   - caret: Where the caret stands in it, in UTF-16 code units.
    ///   - placeholder: What an empty field says.
    ///   - accessibilityLabel: What the field is called.
    ///   - lines: How many lines high the field is at its least and at its most.
    ///   - returnKey: What Return does on the Mac.
    ///   - onChange: The user changed the text: the text, and where the caret stands in it.
    ///   - onCaret: The caret alone moved.
    ///   - onKey: A key the candidates may take (the Mac). True when it was taken, and is not the field's.
    ///   - onFocus: The user came into the field, or left it.
    ///   - onSubmit: Return was pressed to send (the Mac, `ReturnKey.sends`).
    public init(
        text: String,
        caret: Int,
        placeholder: String = "",
        accessibilityLabel: String? = nil,
        lines: ClosedRange<Int> = 1...6,
        returnKey: ReturnKey = .sends,
        onChange: @escaping (String, Int) -> Void,
        onCaret: @escaping (Int) -> Void = { _ in },
        onKey: @escaping (SlashKey) -> Bool = { _ in false },
        onFocus: @escaping (Bool) -> Void = { _ in },
        onSubmit: @escaping () -> Void = {}
    ) {
        self.text = text
        self.caret = caret
        self.placeholder = placeholder
        label = accessibilityLabel
        self.lines = lines.lowerBound >= 1 ? lines : 1...max(1, lines.upperBound)
        self.returnKey = returnKey
        self.onChange = onChange
        self.onCaret = onCaret
        self.onKey = onKey
        self.onFocus = onFocus
        self.onSubmit = onSubmit
    }

    public var body: some View {
        #if os(macOS)
        MessageField(text: text, caret: caret, told: told, lines: lines, returnKey: returnKey, textColor: style.editorText, onChange: tellChange, onCaret: tellCaret, onKey: onKey, onFocus: onFocus, onSubmit: onSubmit)
            .overlay(alignment: .topLeading) {
                if text.isEmpty, !placeholder.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, MessageField.inset.width + MessageField.linePadding)
                        .padding(.top, MessageField.inset.height)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityLabel(label ?? placeholder)
        #else
        MessageField(text: text, caret: caret, told: told, lines: lines, label: label ?? placeholder, textColor: style.editorText, tint: style.accent, onChange: tellChange, onCaret: tellCaret, onFocus: onFocus)
            .overlay(alignment: .topLeading) {
                if text.isEmpty, !placeholder.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        #endif
    }

    private func tellChange(_ text: String, _ caret: Int) {
        told &+= 1
        onChange(text, caret)
    }

    private func tellCaret(_ caret: Int) {
        told &+= 1
        onCaret(caret)
    }
}

#if os(macOS)
/// The message box on the Mac. Shift+Return breaks the line, and Return does what
/// `returnKey` says. A Return that confirms an input method's conversion does neither: the
/// text system keeps that key to itself, and `insertNewline` is only asked for once the
/// conversion is over.
///
/// It tells its text with where the caret stands in it, counted in UTF-16 code units as
/// AppKit counts, and the caret alone when only that moved (not while a conversion is in
/// progress: the caret is then the input method's). It takes the model's text and caret
/// when they are not what the field told last or was given last: the model changed them
/// itself (a candidate taken, a message sent, a draft put back). A conversion in progress
/// is then confirmed first, as its letters stand, and the input method told to forget it,
/// or it would put its letters in again, into the model's text, when it confirmed them.
/// The keys the candidates take (`SlashCandidates.swift`) are asked of `onKey` first.
private struct MessageField: NSViewRepresentable {
    var text: String
    var caret: Int
    /// How often the field told the app something (`MessageEditor.told`): a field that told
    /// is given what the app holds again, also when that is what the field was given last.
    var told: Int
    /// The box starts `lines.lowerBound` lines high and grows with its text up to
    /// `lines.upperBound` lines, as the field on iOS does; past that it scrolls.
    var lines: ClosedRange<Int>
    var returnKey: MessageEditor.ReturnKey
    /// Nil for the system's label colour.
    var textColor: Color?
    var onChange: (String, Int) -> Void
    var onCaret: (Int) -> Void
    /// True when the key was taken, and is not the field's.
    var onKey: (SlashKey) -> Bool
    var onFocus: (Bool) -> Void
    var onSubmit: () -> Void

    static let inset = NSSize(width: 0, height: 4)
    static let linePadding: CGFloat = 4

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let view = FocusTellingTextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        view.onFocus = { [coordinator = context.coordinator] focused in
            // Not in the middle of drawing: the window moves its focus while views are made.
            Task { @MainActor in coordinator.parent.onFocus(focused) }
        }
        view.isRichText = false
        view.allowsUndo = true
        view.font = .preferredFont(forTextStyle: .body)
        view.textColor = textColor.map { NSColor($0) } ?? .labelColor
        view.drawsBackground = false
        view.textContainerInset = Self.inset
        view.textContainer?.lineFragmentPadding = Self.linePadding
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false

        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        context.coordinator.measure(view)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        let shown = coordinator.parent.textColor
        coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        if shown != textColor { view.textColor = textColor.map { NSColor($0) } ?? .labelColor }
        // As it is spelled: the caret is counted in the units of the model's text.
        let spelled = Spelled(text)
        // The model holds what the field told it last or was given last: nothing is the
        // model's own doing. What the field holds beyond that while a conversion is in
        // progress, letters not yet confirmed and the caret among them, is the input method's.
        let textIsModels = spelled != coordinator.agreedText
        guard textIsModels || caret != coordinator.agreedCaret else { return }
        // The model changed the text (a candidate was taken, a message sent, a draft put
        // back) or moved the caret itself (a candidate taken where its name already stood).
        // What it holds is not told back.
        coordinator.applying = true
        defer { coordinator.applying = false }
        if view.hasMarkedText() {
            // The input method keeps no conversion across a text it did not write: its
            // letters are confirmed as they stand, and it is told to forget them.
            view.unmarkText()
            view.inputContext?.discardMarkedText()
        }
        if textIsModels {
            if Spelled(view.string) != spelled { view.string = text }
            coordinator.agreedText = spelled
        } else if Spelled(view.string) != spelled {
            // Only the caret is the model's, and the field holds letters the model was
            // never told: those of a conversion, confirmed just now. They are the user's
            // writing and stay, and the model is told them once the views are drawn: by
            // the run loop's next turn, whatever it is run from.
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { coordinator.tellText(of: view) }
            }
        }
        // In the place of what was selected too: the model's caret is where the next letter goes.
        let place = NSRange(location: min(max(caret, 0), (view.string as NSString).length), length: 0)
        if view.selectedRange() != place { view.setSelectedRange(place) }
        view.scrollRangeToVisible(place)
        coordinator.agreedCaret = caret
    }

    /// As high as the text laid out at the width SwiftUI offers, between `lines.lowerBound`
    /// and `lines.upperBound` lines. The width offered is not the width the box has: SwiftUI
    /// asks before it gives the box a new width, and does not ask again once the box has it.
    /// So the text is laid out a second time, apart from the view, at the width asked
    /// about (`Coordinator.height`): a width SwiftUI only asks about is never put on the view,
    /// since nothing would put it back.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        guard let view = scroll.documentView as? NSTextView,
              let layout = view.layoutManager, let container = view.textContainer else { return nil }
        let used: CGFloat
        if let offered = proposal.width, offered.isFinite, offered > 0 {
            // What a scroller that keeps room of its own takes from the box stays taken.
            let scroller = max(0, scroll.frame.width - scroll.contentSize.width)
            used = context.coordinator.height(of: view, width: offered - scroller - Self.inset.width * 2)
        } else {
            layout.ensureLayout(for: container)
            used = layout.usedRect(for: container).height
        }
        let line = layout.defaultLineHeight(for: view.font ?? .preferredFont(forTextStyle: .body))
        let shown = min(max(used, line * CGFloat(lines.lowerBound)), line * CGFloat(lines.upperBound))
        return CGSize(width: proposal.width ?? view.frame.width, height: ceil(shown + Self.inset.height * 2))
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MessageField
        /// The view is being given what the model holds.
        var applying = false
        /// The text the field told the model last, or was given by it last. A text of the
        /// model's that is not this one is the model's own doing. Nil until the field was given one.
        var agreedText: Spelled?
        /// The caret the field told the model last, or was given by it last.
        var agreedCaret = 0
        /// The view's text laid out a second time, in a container of whatever width is asked about.
        private var measuring: (layout: NSLayoutManager, container: NSTextContainer)?

        init(_ parent: MessageField) {
            self.parent = parent
        }

        /// Lays the text of `view` out a second time, apart from the view, so that its height
        /// at another width can be asked without giving the view that width.
        func measure(_ view: NSTextView) {
            guard let storage = view.textStorage else { return }
            let layout = NSLayoutManager()
            let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
            container.lineFragmentPadding = view.textContainer?.lineFragmentPadding ?? MessageField.linePadding
            layout.addTextContainer(container)
            storage.addLayoutManager(layout)
            measuring = (layout, container)
        }

        /// How high the text of `view` stands in a container `width` wide.
        func height(of view: NSTextView, width: CGFloat) -> CGFloat {
            guard let measuring else { return 0 }
            // A container changes its width only when asked about another: its layout is kept until then.
            let width = max(width, 1)
            if measuring.container.size.width != width {
                measuring.container.size = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
            }
            measuring.layout.ensureLayout(for: measuring.container)
            return measuring.layout.usedRect(for: measuring.container).height
        }

        func textDidChange(_ notification: Notification) {
            guard !applying, let view = notification.object as? NSTextView else { return }
            agreedText = Spelled(view.string)
            agreedCaret = view.selectedRange().location
            parent.onChange(view.string, agreedCaret)
        }

        /// Tells the model the text of `view` where it was not told it yet.
        func tellText(of view: NSTextView) {
            guard !applying, Spelled(view.string) != agreedText else { return }
            agreedText = Spelled(view.string)
            agreedCaret = view.selectedRange().location
            parent.onChange(view.string, agreedCaret)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            // While a conversion is in progress the caret is the input method's.
            guard !applying, let view = notification.object as? NSTextView, !view.hasMarkedText() else { return }
            agreedCaret = view.selectedRange().location
            parent.onCaret(agreedCaret)
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    return true
                }
                if textView.hasMarkedText() { return false }
                if parent.onKey(.enter) { return true }
                switch parent.returnKey {
                case .sends:
                    parent.onSubmit()
                    return true
                case .breaksLine:
                    // The text view breaks the line itself.
                    return false
                }
            case #selector(NSResponder.moveUp(_:)):
                return !textView.hasMarkedText() && parent.onKey(.up)
            case #selector(NSResponder.moveDown(_:)):
                return !textView.hasMarkedText() && parent.onKey(.down)
            case #selector(NSResponder.insertTab(_:)):
                return !textView.hasMarkedText() && parent.onKey(.tab)
            case #selector(NSResponder.cancelOperation(_:)), #selector(NSResponder.complete(_:)):
                // Escape, which a text view would otherwise answer with its own completions.
                return !textView.hasMarkedText() && parent.onKey(.escape)
            default:
                return false
            }
        }
    }
}

/// A text view that tells when the user comes into it and leaves it.
private final class FocusTellingTextView: NSTextView {
    var onFocus: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocus?(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onFocus?(false) }
        return resigned
    }
}
#else
/// The message box on iOS, drawn as SwiftUI's vertical `TextField` was: the body font, one
/// line high and growing with its text up to `lines.upperBound` lines, past which it scrolls.
/// Return breaks the line; the button sends.
///
/// It is a text view of UIKit's own because an input method's conversion has to be ended
/// before the model's text is put into it. While a conversion is in progress the field
/// holds the letters not yet confirmed, and so does the model's text: a candidate taken then
/// (`SlashCompletion.take`) stands in their place. A field that is only given the new text
/// leaves the input method holding those letters, and it put them in again, after the
/// candidate, once it confirmed them. SwiftUI's field can neither tell that a conversion is
/// in progress nor end it. Here, whenever the model's text is not the field's, the
/// conversion is confirmed first, as the letters already stand, and the input method is
/// told that the text changed under it; then the model's text goes in.
///
/// It tells its text with where the caret stands in it, counted in UTF-16 code units as
/// UIKit counts, and the caret alone when only that moved (not while a conversion is in
/// progress: the caret is then the input method's). It puts the caret where the model
/// says when the model moved it itself, which is after a candidate was taken: then too
/// a conversion in progress is confirmed first, and what was selected gives way to the caret.
private struct MessageField: UIViewRepresentable {
    var text: String
    var caret: Int
    /// How often the field told the app something (`MessageEditor.told`): a field that told
    /// is given what the app holds again, also when that is what the field was given last.
    var told: Int
    /// The box starts `lines.lowerBound` lines high and grows with its text up to
    /// `lines.upperBound` lines; past that it scrolls.
    var lines: ClosedRange<Int>
    /// What the field is called.
    var label: String
    /// Nil for the system's label colour.
    var textColor: Color?
    /// The caret and what is selected.
    var tint: Color
    var onChange: (String, Int) -> Void
    var onCaret: (Int) -> Void
    var onFocus: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> MessageTextView {
        let view = MessageTextView()
        view.delegate = context.coordinator
        Self.lay(view, font: .preferredFont(forTextStyle: .body))
        view.adjustsFontForContentSizeCategory = true
        view.textColor = textColor.map { UIColor($0) } ?? .label
        // The caret and what is selected, in the accent, as a field of SwiftUI's draws them under a tint.
        view.tintColor = UIColor(tint)
        view.backgroundColor = .clear
        view.isScrollEnabled = true
        view.showsHorizontalScrollIndicator = false
        // Taller than its text only by what SwiftUI gives it; no bounce while the text fits.
        view.alwaysBounceVertical = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.accessibilityLabel = label
        context.coordinator.applying = true
        view.text = text
        // The model's caret from the start: a field given a text puts its own at the end.
        view.selectedRange = NSRange(location: min(max(caret, 0), (text as NSString).length), length: 0)
        context.coordinator.applying = false
        context.coordinator.agreed = caret
        return view
    }

    func updateUIView(_ view: MessageTextView, context: Context) {
        let coordinator = context.coordinator
        let shown = coordinator.parent
        coordinator.parent = self
        if shown.textColor != textColor { view.textColor = textColor.map { UIColor($0) } ?? .label }
        if shown.tint != tint { view.tintColor = UIColor(tint) }
        if shown.label != label { view.accessibilityLabel = label }
        // As it is spelled: the caret is counted in the units of the model's text.
        let changed = Spelled(view.text) != Spelled(text)
        // The field and the model already agree. While a conversion is in progress the
        // input method may move the caret inside it without a word: that is no caret of the model's.
        guard changed || caret != coordinator.agreed else { return }
        // The model changed the text (a candidate was taken, a message sent, a draft put
        // back) or moved the caret itself (a candidate taken where its name already stood).
        // What it holds is not told back.
        coordinator.applying = true
        defer { coordinator.applying = false }
        // The input method keeps no conversion, nor letters of its own, across a change it did not make.
        view.inputDelegate?.textWillChange(view)
        if view.markedTextRange != nil {
            // The letters not yet confirmed already stand in the text: confirm them as they are.
            view.unmarkText()
        }
        if changed { view.text = text }
        // In the place of what was selected too: the model's caret is where the next letter goes.
        view.selectedRange = NSRange(location: min(max(caret, 0), (view.text as NSString).length), length: 0)
        view.inputDelegate?.textDidChange(view)
        coordinator.agreed = caret
        if changed {
            // From the top, as a field given a text shows it, with the caret in sight once the
            // box has taken the height of its new text, not in the height it had.
            view.revealing = true
            view.setNeedsLayout()
        } else {
            view.scrollRangeToVisible(view.selectedRange)
        }
    }

    /// As high as the text laid out at the width SwiftUI offers, between one line and
    /// `lines.upperBound` lines.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: MessageTextView, context: Context) -> CGSize? {
        let offered = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? view.bounds.width
        guard offered > 0 else { return nil }
        let bounds = context.coordinator.heights(of: view.font ?? .preferredFont(forTextStyle: .body), lines: lines)
        let fitted = view.sizeThatFits(CGSize(width: offered, height: .greatestFiniteMagnitude)).height
        return CGSize(width: offered, height: ceil(min(max(fitted, bounds.least), bounds.most)))
    }

    /// Gives `view` the look of the field: the font, no inset, no padding.
    fileprivate static func lay(_ view: UITextView, font: UIFont) {
        view.font = font
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: MessageField
        /// The view is being given what the model holds.
        var applying = false
        /// The caret the field told the model last, or was given by it last. A caret of the
        /// model's that is not this one is the model's own doing.
        var agreed = 0
        /// How high the box stands at its least and at its most, for the font and the lines they were measured for.
        private var measured: (font: UIFont, lines: ClosedRange<Int>, least: CGFloat, most: CGFloat)?

        init(_ parent: MessageField) {
            self.parent = parent
        }

        /// How high `lines.lowerBound` and `lines.upperBound` lines are, laid out as the field
        /// lays them out: a line of Japanese or Latin text is taller than the font's own line height.
        func heights(of font: UIFont, lines: ClosedRange<Int>) -> (least: CGFloat, most: CGFloat) {
            if let measured, measured.font == font, measured.lines == lines { return (measured.least, measured.most) }
            let view = UITextView()
            MessageField.lay(view, font: font)
            func height(_ lines: Int) -> CGFloat {
                view.text = Array(repeating: "A", count: lines).joined(separator: "\n")
                return view.sizeThatFits(CGSize(width: 1000, height: CGFloat.greatestFiniteMagnitude)).height
            }
            let least = height(lines.lowerBound)
            let most = height(lines.upperBound)
            measured = (font, lines, least, most)
            return (least, most)
        }

        func textViewDidChange(_ view: UITextView) {
            guard !applying else { return }
            (view as? MessageTextView)?.revealing = false
            agreed = view.selectedRange.location
            parent.onChange(view.text, agreed)
        }

        func textViewDidChangeSelection(_ view: UITextView) {
            guard !applying, view.markedTextRange == nil else { return }
            (view as? MessageTextView)?.revealing = false
            agreed = view.selectedRange.location
            parent.onCaret(agreed)
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            (scrollView as? MessageTextView)?.revealing = false
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            // Not in the middle of drawing: the focus may move while views are made.
            Task { @MainActor in self.parent.onFocus(true) }
        }

        func textViewDidEndEditing(_ view: UITextView) {
            Task { @MainActor in self.parent.onFocus(false) }
        }
    }
}

/// The text view of `MessageEditor` on iOS. Given a text by the model, it shows it from the top
/// with the caret in sight in whatever height the box comes to have (`revealing`): left to
/// itself, UIKit brought the caret into sight in the height the box had before its new text,
/// and the text stood scrolled once the box had grown.
private final class MessageTextView: UITextView {
    /// The model gave the text, and the user has neither written, moved the caret nor scrolled since.
    var revealing = false

    override func layoutSubviews() {
        super.layoutSubviews()
        guard revealing, bounds.height > 0, let end = selectedTextRange?.end else { return }
        let caret = caretRect(for: end)
        guard !caret.isNull, !caret.isInfinite else { return }
        let most = max(0, contentSize.height - bounds.height)
        let y = min(max(0, caret.maxY - bounds.height), most)
        if contentOffset.y != y { contentOffset = CGPoint(x: contentOffset.x, y: y) }
    }
}
#endif
