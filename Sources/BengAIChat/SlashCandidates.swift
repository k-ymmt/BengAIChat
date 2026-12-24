// The candidates offered above a field while the user types a name after a slash. What is
// offered, and for which name, is the app's model's (`SlashCompletion` in BengAIChatCore);
// the keys, which candidate is marked, and the scrolling are here.
//
// On the Mac, while candidates are shown: Up and Down mark one, Tab and Return take the
// marked one into the text, and Escape closes them. Return is left to the field when what
// was typed is already the marked one's name: there is nothing to take. On iOS a candidate
// is taken by touching it.
//
// The field never waits for the candidates: what was typed is drawn first, and the
// candidates a moment later (`showing`), and only the candidates that can be seen are made
// (a lazy stack): a slash alone may offer some hundred.
import BengAIChatCore
import SwiftUI

/// A key the candidates may take from the field.
public enum SlashKey: Sendable {
    case up, down, tab, enter, escape

    /// What the key does while `candidates` are shown; nil while none are, not even an empty
    /// list of them. Up and Down move `mark`, Tab and Return take the marked one (Return not
    /// when what was typed is its name already), Escape closes them. False when the key is
    /// the field's own.
    @MainActor
    public func act(on candidates: [some SlashChoice]?, mark: Binding<SlashMark>, take: (String) -> Void, close: () -> Void) -> Bool {
        guard let candidates else { return false }
        if self == .escape {
            close()
            return true
        }
        guard !candidates.isEmpty else { return false }
        let at = mark.wrappedValue.index(in: candidates)
        switch self {
        case .down:
            mark.wrappedValue.set((at + 1) % candidates.count, in: candidates)
        case .up:
            mark.wrappedValue.set((at + candidates.count - 1) % candidates.count, in: candidates)
        case .tab:
            take(candidates[at].name)
        case .enter:
            guard !candidates[at].exact else { return false }
            take(candidates[at].name)
        case .escape:
            break
        }
        return true
    }
}

/// Which candidate is marked: the first whenever the candidates are others than before.
public struct SlashMark: Equatable, Sendable {
    private var names: [String] = []
    private var at = 0

    public init() {}

    public func index(in candidates: [some SlashChoice]) -> Int {
        names == candidates.map(\.name) ? min(at, max(candidates.count - 1, 0)) : 0
    }

    public mutating func set(_ at: Int, in candidates: [some SlashChoice]) {
        names = candidates.map(\.name)
        self.at = at
    }
}

/// How long after the field changed the candidates are taken up: about a frame, so that
/// the field has drawn what was typed before the candidates are laid out.
private let candidatesLater: Duration = .milliseconds(16)

extension View {
    /// Keeps `shown`, what the view shows of the candidates, to what the model offers now
    /// (`now`), a frame after `typing` changed, so that laying the candidates out never
    /// holds back the field: the field draws what was typed first. Candidates that go are
    /// taken away at once: the keys are the field's again from then on.
    public func showing<Typing: Equatable>(_ typing: Typing?, in shown: Binding<Typing?>, now: @escaping @MainActor () -> Typing?) -> some View {
        onChange(of: typing, initial: true) { _, typing in
            guard typing != nil else {
                shown.wrappedValue = nil
                return
            }
            Task { @MainActor in
                try? await Task.sleep(for: candidatesLater)
                // What the model offers by then, which a later change may have closed.
                shown.wrappedValue = now()
            }
        }
    }

    /// Forgets the mark with the candidates it was among: the same ones shown again later begin at the first.
    public func forgetting(_ mark: Binding<SlashMark>, with candidates: [some SlashChoice]?) -> some View {
        onChange(of: candidates?.map(\.name)) { mark.wrappedValue = SlashMark() }
    }
}

/// The candidates for the name being typed, one under another, each drawn by the app and
/// taken by pressing it, with a line below them, between them and the field. `note` stands
/// above them: word that they are being read, or could not be.
public struct SlashCandidatesView<Choice: SlashChoice, Note: View, Row: View>: View {
    private let candidates: [Choice]
    private let marked: Int?
    private let maxHeight: CGFloat
    private let label: String
    private let take: (String) -> Void
    private let note: Note
    private let row: (Choice) -> Row

    @Environment(\.chatStyle) private var style

    /// - Parameters:
    ///   - candidates: What is offered for the name being typed.
    ///   - marked: Which candidate the keys act on. Nil where no key does.
    ///   - maxHeight: How high the list may stand before it scrolls: about six candidates.
    ///   - accessibilityLabel: What the list is called.
    ///   - take: A candidate was pressed: its name.
    ///   - note: What stands above the candidates.
    ///   - row: What a candidate draws.
    public init(
        candidates: [Choice],
        marked: Int? = nil,
        maxHeight: CGFloat = 290,
        accessibilityLabel: String,
        take: @escaping (String) -> Void,
        @ViewBuilder note: () -> Note = { EmptyView() },
        @ViewBuilder row: @escaping (Choice) -> Row
    ) {
        self.candidates = candidates
        self.marked = marked
        self.maxHeight = maxHeight
        label = accessibilityLabel
        self.take = take
        self.note = note()
        self.row = row
    }

    private var markedName: String? {
        marked.flatMap { candidates.indices.contains($0) ? candidates[$0].name : nil }
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Lazy: only the rows that can be seen are made and measured.
                LazyVStack(alignment: .leading, spacing: 0) {
                    note
                    ForEach(candidates, id: \.name) { candidate in
                        Button {
                            take(candidate.name)
                        } label: {
                            row(candidate)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(candidate.name == markedName ? AnyShapeStyle(style.accent.opacity(0.18)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
                        .id(candidate.name)
                    }
                }
                .padding(4)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: maxHeight)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: markedName) { _, name in
                if let name { proxy.scrollTo(name) }
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
