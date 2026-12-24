#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import BengAIChat

/// An app's model that tells the views of its changes one property at a time, and sends what
/// was written on Return.
@MainActor
@Observable
final class SendingModel {
    var text = ""
    var caret = 0
    var sent: [String] = []

    func send() {
        sent.append(text)
        text = ""
        caret = 0
    }
}

/// The field on the Mac, in a window that is never shown: what it takes from the model while
/// an input method's conversion is in progress, and how high it stands at the width it is given.
///
/// A conversion is made as an input method makes one, by handing the text view letters that
/// are not yet confirmed (`setMarkedText`). No input method runs here: what one does once it
/// was told to forget its letters is not seen.
@Suite("The message field on the Mac")
@MainActor
struct MessageEditorTests {
    /// What an app holds of the field: the text and the caret, as the field told them last.
    private final class Model: ObservableObject {
        @Published var text: String
        @Published var caret: Int
        /// Anything else of the app's that the view draws: a change draws the field again.
        @Published var drawn = 0
        /// What the field told.
        var told: [String] = []

        init(_ text: String) {
            self.text = text
            caret = (text as NSString).length
        }
    }

    private struct Root: View {
        @ObservedObject var model: Model

        var body: some View {
            VStack(spacing: 0) {
                Text(verbatim: "\(model.drawn)")
                Spacer(minLength: 0)
                MessageEditor(
                    text: model.text,
                    caret: model.caret,
                    onChange: { text, caret in
                        model.told.append(text)
                        model.text = text
                        model.caret = caret
                    },
                    onCaret: { model.caret = $0 }
                )
            }
        }
    }

    /// A window with the field of `model` in it, `width` wide, and the field's text view.
    private func window(_ model: Model, width: CGFloat) throws -> (window: NSWindow, view: NSTextView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 400), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: Root(model: model))
        window.contentView = hosting
        settle(window)
        func textView(in view: NSView) -> NSTextView? {
            (view as? NSTextView) ?? view.subviews.lazy.compactMap { textView(in: $0) }.first
        }
        return (window, try #require(textView(in: hosting)))
    }

    /// Lets the views take what the model holds now.
    private func settle(_ window: NSWindow) {
        for _ in 0..<4 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
    }

    /// How high the field's box stands.
    private func height(_ view: NSTextView) throws -> CGFloat {
        try #require(view.enclosingScrollView).frame.height
    }

    private let long = Array(repeating: "The quick brown fox jumps over the lazy dog.", count: 3).joined(separator: " ")

    @Test("a conversion in progress is left alone while the model holds what the field told it")
    func conversionKept() throws {
        let model = Model("/cl")
        let (window, view) = try window(model, width: 400)
        window.makeFirstResponder(view)
        view.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        // The letters not yet confirmed are told as text, as an input method's are.
        view.didChangeText()
        settle(window)
        #expect(model.text == "/clかな")
        #expect(view.hasMarkedText())
        // The field is drawn again for something else of the app's.
        model.drawn += 1
        settle(window)
        #expect(view.hasMarkedText())
        #expect(view.string == "/clかな")
    }

    @Test("a conversion whose letters the model was not told is left alone too")
    func conversionUntold() throws {
        let model = Model("/cl")
        let (window, view) = try window(model, width: 400)
        window.makeFirstResponder(view)
        view.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        model.drawn += 1
        settle(window)
        #expect(model.text == "/cl")
        #expect(view.hasMarkedText())
        #expect(view.string == "/clかな")
    }

    @Test("the model's own text goes in while a conversion is in progress, which is then over, and nothing is told back", arguments: [true, false])
    func modelTextDuringConversion(told: Bool) throws {
        let model = Model("/cl")
        let (window, view) = try window(model, width: 400)
        window.makeFirstResponder(view)
        view.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        if told { view.didChangeText() }
        settle(window)
        model.told = []
        // A candidate is taken: the text and the caret are the model's own.
        model.text = "/clear "
        model.caret = 7
        settle(window)
        #expect(view.string == "/clear ")
        #expect(!view.hasMarkedText())
        #expect(view.selectedRange() == NSRange(location: 7, length: 0))
        #expect(model.text == "/clear ")
        #expect(model.told == [])
        // What is written next goes after it, and is told.
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        settle(window)
        #expect(model.text == "/clear x")
        #expect(model.caret == 8)
    }

    @Test("the model's own caret alone ends a conversion and keeps its letters, which the model is told where it was not", arguments: [true, false])
    func modelCaretDuringConversion(told: Bool) throws {
        let model = Model("/cl")
        let (window, view) = try window(model, width: 400)
        window.makeFirstResponder(view)
        view.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        if told { view.didChangeText() }
        settle(window)
        model.caret = 0
        settle(window)
        #expect(!view.hasMarkedText())
        #expect(view.string == "/clかな")
        #expect(model.text == "/clかな")
        #expect(view.selectedRange() == NSRange(location: 0, length: 0))
        #expect(model.caret == 0)
        // What is written next goes where the model put the caret.
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        settle(window)
        #expect(model.text == "x/clかな")
    }

    private struct SendingRoot: View {
        let model: SendingModel

        var body: some View {
            MessageEditor(
                text: model.text,
                caret: model.caret,
                onChange: { text, caret in
                    model.text = text
                    model.caret = caret
                },
                onCaret: { model.caret = $0 },
                onSubmit: model.send
            )
        }
    }

    /// A window with the field of `model` in it, and the field's text view.
    private func window(_ model: SendingModel) throws -> (window: NSWindow, view: NSTextView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: SendingRoot(model: model))
        window.contentView = hosting
        settle(window)
        func textView(in view: NSView) -> NSTextView? {
            (view as? NSTextView) ?? view.subviews.lazy.compactMap { textView(in: $0) }.first
        }
        return (window, try #require(textView(in: hosting)))
    }

    @Test("a word written and sent before the views are drawn again leaves the field")
    func sentAtOnce() throws {
        let model = SendingModel()
        let (window, view) = try window(model)
        window.makeFirstResponder(view)
        for word in ["one", "two"] {
            // The last letter and Return in one turn of the run loop: the model holds an
            // empty text again, as it did when the field was last drawn.
            view.insertText(word, replacementRange: NSRange(location: NSNotFound, length: 0))
            view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            settle(window)
            #expect(view.string == "")
            #expect(view.selectedRange() == NSRange(location: 0, length: 0))
        }
        #expect(model.sent == ["one", "two"])
    }

    @Test("a caret the model puts back before the views are drawn again goes back in the field")
    func caretPutBackAtOnce() throws {
        let model = SendingModel()
        model.text = "one two"
        model.caret = 7
        let (window, view) = try window(model)
        window.makeFirstResponder(view)
        #expect(view.selectedRange() == NSRange(location: 7, length: 0))
        // The user moves the caret, and the model puts it back where it stood when the
        // field was last drawn.
        view.setSelectedRange(NSRange(location: 3, length: 0))
        #expect(model.caret == 3)
        model.caret = 7
        settle(window)
        #expect(view.selectedRange() == NSRange(location: 7, length: 0))
    }

    @Test("the caret goes where the model puts it, and stays where the user put it")
    func caret() throws {
        let model = Model("one two")
        let (window, view) = try window(model, width: 400)
        window.makeFirstResponder(view)
        #expect(view.selectedRange() == NSRange(location: 7, length: 0))
        // The user's: told to the model, and not put back.
        view.setSelectedRange(NSRange(location: 3, length: 0))
        settle(window)
        #expect(model.caret == 3)
        #expect(view.selectedRange() == NSRange(location: 3, length: 0))
        // What the user selected stays selected.
        view.setSelectedRange(NSRange(location: 0, length: 3))
        settle(window)
        #expect(view.selectedRange() == NSRange(location: 0, length: 3))
        // The model's own.
        model.caret = 5
        settle(window)
        #expect(view.selectedRange() == NSRange(location: 5, length: 0))
    }

    @Test("the box is as high as its text at the width it has, also once the width alone changed", arguments: [(700.0, 220.0), (220.0, 700.0), (700.0, 300.0)])
    func heightFollowsWidth(from: Double, to: Double) throws {
        let fresh = try window(Model(long), width: to)
        let expected = try height(fresh.view)
        let (window, view) = try window(Model(long), width: from)
        let before = try height(view)
        window.setContentSize(NSSize(width: to, height: 400))
        settle(window)
        #expect(try height(view) == expected)
        #expect(before != expected)
        // The box holds its text: as high as the text is laid out in the view itself.
        let layout = try #require(view.layoutManager)
        let container = try #require(view.textContainer)
        layout.ensureLayout(for: container)
        #expect(try height(view) == ceil(layout.usedRect(for: container).height + view.textContainerInset.height * 2))
    }

    @Test("the box holds its text whatever it is written in, also a last line that is empty", arguments: [
        "abc\n", "日本語\n", "한국어\n", "日本語の文\n\n", "🙂\n", "日本語と English を混ぜた文", "\n", "한국어\n日本語",
    ])
    func heightHoldsText(text: String) throws {
        // Written by the model at once, and typed.
        let given = try window(Model(text), width: 400)
        let typed = try window(Model(""), width: 400)
        typed.window.makeFirstResponder(typed.view)
        typed.view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        settle(typed.window)
        // Written by the model after the same without its end.
        let grown = Model("")
        let later = try window(grown, width: 400)
        grown.text = String(text.dropLast())
        settle(later.window)
        grown.text = text
        settle(later.window)
        // Typed letter by letter, each line break by its key, and the caret moved away and back.
        let keyed = try window(Model(""), width: 400)
        keyed.window.makeFirstResponder(keyed.view)
        for letter in text {
            if letter == "\n" {
                keyed.view.insertNewlineIgnoringFieldEditor(nil)
            } else {
                keyed.view.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
            }
        }
        settle(keyed.window)
        keyed.view.setSelectedRange(NSRange(location: 0, length: 0))
        keyed.view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        settle(keyed.window)
        for view in [given.view, typed.view, later.view, keyed.view] {
            let layout = try #require(view.layoutManager)
            let container = try #require(view.textContainer)
            layout.ensureLayout(for: container)
            #expect(try height(view) == ceil(layout.usedRect(for: container).height + view.textContainerInset.height * 2))
        }
    }

    @Test("the box grows with its text from the least lines to the most, and no further")
    func heightFollowsText() throws {
        let model = Model("")
        let (window, view) = try window(model, width: 400)
        let one = try height(view)
        model.text = "a\nb\nc"
        settle(window)
        let three = try height(view)
        #expect(three > one)
        model.text = Array(repeating: "a", count: 6).joined(separator: "\n")
        settle(window)
        let six = try height(view)
        model.text = Array(repeating: "a", count: 20).joined(separator: "\n")
        settle(window)
        #expect(try height(view) == six)
        #expect(six > three)
    }
}
#endif
