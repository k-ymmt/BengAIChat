# BengAIChat

The parts of an AI chat's screen for SwiftUI apps on iOS and macOS, which know nothing of what
the app talks to: the conversation's list, an agent's message drawn as Markdown, the field a
message is written in, and the candidates offered for a name typed after a slash.

The app keeps its own model, its own transport and its own words. The parts draw what they
are given and tell what the user did.

- iOS 26, macOS 26
- Swift 6.2, Swift 6 language mode
- No dependencies

## Adding it

```swift
dependencies: [
    .package(url: "https://github.com/k-ymmt/BengAIChat.git", revision: "<a commit>"),
],
targets: [
    // The layer that holds state: no SwiftUI.
    .target(name: "MyModel", dependencies: [.product(name: "BengAIChatCore", package: "BengAIChat")]),
    // The views.
    .target(name: "MyApp", dependencies: [.product(name: "BengAIChat", package: "BengAIChat")]),
]
```

There are no released versions yet: pin a revision.

## The two modules

| Module | What it holds | Imports |
|---|---|---|
| `BengAIChatCore` | Markdown read into blocks (`Markdown`), where a conversation's rows stand and where it is scrolled to (`ConversationColumn`, `ConversationScroll`, `ConversationFollowing`, `ConversationAnchor`), who takes a scroll over a view that scrolls inside another (`ScrollTaker`), the name typed after a slash and what is offered for it (`SlashCompletion`), a text as a key (`Spelled`) | Foundation |
| `BengAIChat` | The views: `ConversationList`, `MarkdownText`, `CodeBlock`, `NestedScroll`, `MessageEditor`, `SlashCandidatesView`, `CaretTracked`, and the look an app gives them (`ChatStyle`) | SwiftUI, UIKit or AppKit, `BengAIChatCore` |

`BengAIChatCore` is for the layer of an app that holds state and is tested without a view. An
app's views import `BengAIChat`, and `BengAIChatCore` too where they name its types.

## The parts

### The conversation: `ConversationList`

A list of rows that UIKit (iOS) or AppKit (macOS) lays out and scrolls, each row drawn by
SwiftUI. It opens at the end of the conversation and keeps to it as the conversation grows,
until the user scrolls away from the end; from then on it keeps the row the user was reading
where it is, whatever comes in above it or is measured anew. A page of older messages that
comes in above moves nothing in sight.

What a row is belongs to the app: a type that conforms to `ConversationRowValue`.

```swift
struct Row: ConversationRowValue {
    enum Kind: Equatable { case readingOlder, message(Message), writing }
    let id: String
    let kind: Kind

    // The sign above the messages gives way to the page it stands for.
    var keepsPlace: Bool { kind != .readingOlder }

    func estimatedHeight(width: Double) -> Double {
        if case .message(let message) = kind { Self.estimatedHeight(characters: message.text.count, width: width) } else { 40 }
    }
}

ConversationList(
    rows: rows,
    sends: sends,                                  // each message sent brings the list back to its end
    onNearBeginning: hasOlder ? { readOlder() } : nil
) { row in
    RowView(row: row)
}
.safeAreaInset(edge: .bottom) { composer }         // the conversation scrolls beneath what floats over it
```

A row is drawn outside the list's own SwiftUI hierarchy. Of the environment it is handed the
chat's style alone: hand it whatever else it reads (`.environment(…)`) in the row's closure.

Draw the answer being written as a row of its own whose view follows the model itself, so that
a character that arrives draws that row and nothing else.

### Markdown: `MarkdownText`, `CodeBlock`, `NestedScroll`

```swift
MarkdownText(text: message.text)
MarkdownText(text: writing, writing: true)   // read chunk by chunk as it grows
```

Headings, paragraphs, lists, task boxes, quotes, code, tables and rules. Raw HTML is kept as
the text it is, and a line break inside a paragraph stays a line break. A code block and a
table scroll inside the message (`NestedScroll`) and hand a scroll they cannot take on to the
conversation: on macOS SwiftUI's own `ScrollView` would keep it. `CodeBlock` and `NestedScroll`
can be used on their own.

A text is read by Markdown's own rules (GitHub's dialect) unless the app says otherwise with
`Markdown.Reading`, which it gives with the style and which reaches every `MarkdownText` below:

```swift
ContentView()
    .chatStyle(ChatStyle(reading: Markdown.Reading(
        links: .web,                 // only links to the web stay links; a path is left as its words
        strongWhereverMarked: true   // `これは**「港」**の話`: strong, though Markdown's rule leaves the marks
    )))
```

`Markdown.blocks(_:reading:)` gives the same blocks without a view, for a model or a test.

The text can be selected. Put no accessibility label on a `MarkdownText` itself: label a
group around it (`.accessibilityElement(children: .contain)`).

### The field: `MessageEditor`

```swift
MessageEditor(
    text: model.draft,
    caret: model.completion.caret,
    placeholder: "Message",
    returnKey: .sends,                              // or .breaksLine (macOS)
    onChange: { text, caret in model.edit(text, caret: caret) },
    onCaret: { model.move(caret: $0) },
    // The candidates as they are now, while any are shown: what is shown is a frame behind.
    onKey: { key in key.act(on: shown != nil ? model.candidates : nil, mark: $mark, take: model.take, close: model.close) },
    onFocus: { focused = $0 },
    onSubmit: model.send
)
```

It grows with its text between `lines.lowerBound` and `lines.upperBound` lines (one to six
unless told otherwise), at whatever width it is given, and holds no text of its own. An input
method's conversion is left alone: a Return that confirms one neither sends nor breaks the
line. Only a text or a caret of the app's own (a candidate taken) ends one: it is confirmed,
as its letters stand, before the app's text is put in.

Keep the caret as the field tells it, from `onChange` and from `onCaret`, also in an app that
offers no candidates: a `caret` that is not the one the field told last is taken for the
app's own, and the field's caret is put there.

Keep what the field tells at once, inside `onChange` and `onCaret`. Each time it told
something the field is drawn again with what the app holds then, so that a text the app takes
back in the same turn of the run loop (a message sent with its last letter) leaves the field
too; a text or a caret other than the one told is, there as anywhere, the app's own.

On the Mac, Return sends and Shift+Return breaks the line, or Return breaks the line and the
app sends by a key of its own (`returnKey`). On iOS Return breaks the line and a button of the
app's sends.

### A name after a slash: `SlashCompletion`, `SlashCandidatesView`

`SlashCompletion` (no view) holds the field's caret, finds the name being typed, says which
candidates are for it, and takes one into the text. What can be taken is the app's: anything
that conforms to `SlashCandidate`.

```swift
struct Command: SlashCandidate, Equatable { let name: String; var aliases: [String] = [] }

// In the model:
var completion = SlashCompletion()
var candidates: [SlashMatch<Command>]? {
    completion.typing(text: draft).map { SlashCompletion.matches(commands, for: $0) }
}
func edit(_ text: String, caret: Int) { completion.edited(before: draft, after: text, caret: caret); draft = text }
func take(_ name: String) { if let text = completion.take(name, text: draft) { draft = text } }

// In the view, above the field:
SlashCandidatesView(candidates: shown, marked: mark.index(in: shown), accessibilityLabel: "Commands", take: model.take) { match in
    Text(verbatim: "/\(match.candidate.name)")
}
```

A candidate whose name is the word typed is `exact`, and Return is then the field's (it sends
`/name` as it stands), unless the word goes on after the caret: there Return takes the
candidate, as Tab does.

`showing(_:in:now:)` shows the candidates a frame after the field changed, so that the field
never waits for them: hand the keys the model's candidates as they are now, as above, not the
ones shown; `SlashMark`, `SlashKey.act` and `forgetting(_:with:)` are the mark and the
keys (Up, Down, Tab, Return, Escape on the Mac). `CaretTracked` gives a SwiftUI `TextEditor` or
`TextField` the same caret, for a field other than `MessageEditor`.

### The look: `ChatStyle`

```swift
ContentView()
    .chatStyle(ChatStyle(
        raised: Color("Raised"),
        accent: Color("Accent"),
        messageFont: .system(size: 15),
        messageTextSize: 15,
        messageLineHeight: 1.6
    ))
```

Colours, the font, size and line height of a message's text, the fonts of headings and of code,
how Markdown is read (`reading`, above), the room around the conversation's rows, and the words
read aloud. What an app does not give is close to what the system draws by itself. `messageText()` gives any text of the app's own (the
user's message) the font and the line height of a message.

## Trying it

```sh
swift test                      # BengAIChatCore, the mark and keys of the candidates, and on macOS the field in a window that is never shown
./Checks/nested-scroll.sh       # macOS: scrolls a real window for a few seconds
cd Demo && xcodegen generate    # a small app that shows the parts with a made-up conversation
```

## License

MIT. See [LICENSE](LICENSE).
