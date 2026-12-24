// The caret of a SwiftUI text field, for a field other than `MessageEditor` that offers
// candidates for a name typed after a slash.
import SwiftUI

extension TextSelection {
    /// Where the caret stands in `text`, in UTF-16 code units: where what is selected begins.
    func caret(in text: String) -> Int? {
        let index: String.Index
        switch indices {
        case .selection(let range):
            index = range.lowerBound
        case .multiSelection(let ranges):
            guard let first = ranges.ranges.first else { return nil }
            index = first.lowerBound
        @unknown default:
            return nil
        }
        // What is selected may be told before the text it is in.
        guard index <= text.endIndex else { return text.utf16.count }
        return index.utf16Offset(in: text)
    }

    /// The caret at `caret` in `text`, counted in UTF-16 code units.
    init(caret: Int, in text: String) {
        self.init(insertionPoint: String.Index(utf16Offset: min(max(caret, 0), text.utf16.count), in: text))
    }
}

/// A SwiftUI text field that tells where its caret stands, and puts it where the model says
/// when the model changed the text: a candidate was taken into it.
///
/// A field tells its text and its selection apart, in an order nobody promises. The model
/// finds the caret of a text the field changed by itself (`SlashCompletion.edited`) from
/// where the caret stood before; the selection is told when it changes, and once more after
/// the field changed the text, in case it was told first. A text the field did not write is
/// the model's own, and so is its caret: a field left to itself puts its caret at the head of
/// a text it is given. So is a caret that moved in a text that stayed: a candidate taken
/// where its name already stood.
public struct CaretTracked<Field: View>: View {
    private let text: () -> String
    private let caret: () -> Int
    private let onText: (String) -> Void
    private let onCaret: (Int) -> Void
    private let field: (Binding<String>, Binding<TextSelection?>) -> Field

    @State private var selection: TextSelection?
    /// What the field wrote last. No state of the view: writing it draws nothing.
    @State private var written = Written()

    private final class Written {
        var text: String?
    }

    /// What the model holds of the field.
    private struct Held: Equatable {
        var text: String
        var caret: Int
    }

    /// - Parameters:
    ///   - text: What the model holds now.
    ///   - caret: Where the model has the caret now, in UTF-16 code units.
    ///   - onText: The field changed the text.
    ///   - onCaret: The caret moved.
    ///   - field: The field, on the text and the selection it is given.
    public init(
        text: @escaping () -> String,
        caret: @escaping () -> Int,
        onText: @escaping (String) -> Void,
        onCaret: @escaping (Int) -> Void,
        @ViewBuilder field: @escaping (Binding<String>, Binding<TextSelection?>) -> Field
    ) {
        self.text = text
        self.caret = caret
        self.onText = onText
        self.onCaret = onCaret
        self.field = field
    }

    public var body: some View {
        let typed = Binding {
            text()
        } set: { new in
            written.text = new
            onText(new)
        }
        field(typed, $selection)
            .onChange(of: selection) { tell() }
            .onChange(of: Held(text: text(), caret: caret())) { before, now in
                if before.text == now.text {
                    // The caret alone moved. Where the field told it, the two already agree.
                    if selection?.caret(in: now.text) != now.caret { selection = TextSelection(caret: now.caret, in: now.text) }
                    return
                }
                if written.text == now.text {
                    Task { @MainActor in tell() }
                } else {
                    selection = TextSelection(caret: now.caret, in: now.text)
                }
                written.text = nil
            }
    }

    private func tell() {
        guard let at = selection?.caret(in: text()), at != caret() else { return }
        onCaret(at)
    }
}
