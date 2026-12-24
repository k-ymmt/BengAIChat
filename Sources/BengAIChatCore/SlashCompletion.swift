// What a field offers while the user types a slash: the name being typed, the caret of the
// field, which candidates are for that name, and taking one into the text. Pure, so that it
// can be tested on its own; what can be taken (commands, skills, anything with a name) is the
// app's, and so is reading it from wherever it comes.
//
// A name is being typed while the caret stands in a word that begins with a slash, at the head
// of the text or after a space or a line break, and that has no other slash in it up to the
// caret: a path is no name.
//
// Positions are counted in UTF-16 code units, as the text fields of AppKit and UIKit count.
import Foundation

/// What can be offered for a name typed after a slash.
public protocol SlashCandidate {
    /// The name without the slash.
    var name: String { get }
    /// Other names it is also found by.
    var aliases: [String] { get }
}

/// A candidate as it is shown for what was typed: what the candidates' view, the mark and the
/// keys need of it.
public protocol SlashChoice {
    /// The name without the slash.
    var name: String { get }
    /// The word being typed is this one's name already, letter for letter, and ends at the
    /// caret: there is nothing left to take.
    var exact: Bool { get }
}

/// The name being typed in a field: the word the caret stands in, when it begins with a slash.
public struct SlashName: Equatable, Sendable {
    /// Where its slash is in the text.
    public var at: Int
    /// What was typed after the slash, up to the caret.
    public var query: String
    /// The word goes on after the caret: taking a candidate puts it in the place of all of it.
    public var continues: Bool

    public init(at: Int, query: String, continues: Bool = false) {
        self.at = at
        self.query = query
        self.continues = continues
    }

    /// The same name only as it is spelled: two spellings of one letter are two names, as
    /// they are to `SlashCompletion.matches`.
    public static func == (a: SlashName, b: SlashName) -> Bool {
        a.at == b.at && a.continues == b.continues && Spelled(a.query) == Spelled(b.query)
    }
}

/// A candidate offered for what was typed.
public struct SlashMatch<Candidate> {
    public var candidate: Candidate
    /// The word being typed is this one's name or one of its other names, letter for letter,
    /// and ends at the caret: there is nothing left to take.
    public var exact: Bool

    public init(candidate: Candidate, exact: Bool) {
        self.candidate = candidate
        self.exact = exact
    }
}

extension SlashMatch: Equatable where Candidate: Equatable {}
extension SlashMatch: Sendable where Candidate: Sendable {}
extension SlashMatch: SlashChoice where Candidate: SlashCandidate {
    public var name: String { candidate.name }
}

/// What one field holds of the completion: where its caret stands, and the name whose
/// candidates the user closed.
public struct SlashCompletion: Equatable, Sendable {
    /// Where the caret stands in the text.
    public var caret: Int
    /// Where the name begins whose candidates the user closed. Nil once the caret has left that name.
    public private(set) var closedAt: Int?

    /// For a field that holds `text` with the caret at its end.
    public init(text: String = "") {
        caret = text.utf16.count
    }

    // MARK: The name being typed

    private static let slash: UInt16 = 0x2F
    private static let space: UInt16 = 0x20

    /// What ends a word: a space, a tab, a line break, or the wide space of Japanese text.
    private static func isSpace(_ unit: UInt16) -> Bool {
        unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D || unit == 0x3000
    }

    /// The name the caret stands in: the word up to the caret, when it begins with a
    /// slash and has no other slash in it (a path is no name).
    public static func typed(_ text: String, caret: Int) -> SlashName? {
        typed(Array(text.utf16), caret)
    }

    private static func typed(_ units: [UInt16], _ caret: Int) -> SlashName? {
        guard caret >= 1, caret <= units.count else { return nil }
        var at = caret
        while at > 0, !isSpace(units[at - 1]) { at -= 1 }
        guard at != caret, units[at] == slash else { return nil }
        let query = units[(at + 1)..<caret]
        guard !query.contains(slash) else { return nil }
        return SlashName(at: at, query: String(decoding: query, as: UTF16.self), continues: caret < units.count && !isSpace(units[caret]))
    }

    /// The name being typed in a field that holds `text`, with the caret where it stands. Nil
    /// while none is typed, and while the user has closed the candidates of this one.
    public func typing(text: String) -> SlashName? {
        guard let name = Self.typed(text, caret: caret), name.at != closedAt else { return nil }
        return name
    }

    // MARK: The caret

    /// Where the caret stands after `before` became `after`, when the field did not say: where what changed ends.
    private static func caretAfter(_ before: [UInt16], _ after: [UInt16], _ caret: Int) -> Int {
        // What stood behind the caret usually still does: typing and deleting happen at it.
        let behind = before[min(max(caret, 0), before.count)...]
        if after.count >= behind.count, after[(after.count - behind.count)...].elementsEqual(behind) { return after.count - behind.count }
        // Otherwise it stands after the part that differs.
        var same = 0
        let most = min(before.count, after.count)
        while same < most, before[same] == after[same] { same += 1 }
        var tail = 0
        while tail < most - same, before[before.count - 1 - tail] == after[after.count - 1 - tail] { tail += 1 }
        return after.count - tail
    }

    /// The caret is at `caret` in the text: candidates the user closed stay closed while it stands in the same name.
    private mutating func place(_ units: [UInt16], _ caret: Int) {
        let at = min(max(caret, 0), units.count)
        if let closed = closedAt, Self.typed(units, at)?.at != closed { closedAt = nil }
        self.caret = at
    }

    /// The text of the field changed from `before` to `after`. `caret`: where the field says its caret is now.
    public mutating func edited(before: String, after: String, caret: Int?) {
        let units = Array(after.utf16)
        place(units, caret ?? Self.caretAfter(Array(before.utf16), units, self.caret))
    }

    /// The caret moved in `text`.
    public mutating func moved(text: String, caret: Int) {
        place(Array(text.utf16), caret)
    }

    /// The user closes the candidates of the name being typed: they stay closed until the
    /// caret leaves that name or its slash is gone.
    public mutating func close(text: String) {
        guard let name = Self.typed(text, caret: caret) else { return }
        closedAt = name.at
    }

    // MARK: What is offered

    /// The candidates for the name being typed: the ones named as what was typed, then the
    /// ones whose name or other name begins with it, then the ones whose name has it inside,
    /// each in the order given. Letters match whatever their case, but for the first group.
    /// One of the first group is `exact` unless the word goes on after the caret: then what
    /// was typed is not all of the word, and taking the candidate changes the text.
    public static func matches<Candidate: SlashCandidate>(_ candidates: [Candidate], for name: SlashName) -> [SlashMatch<Candidate>] {
        // Unit for unit: two spellings of one letter are two names.
        let typed = Array(name.query.utf16)
        let low = Array(name.query.lowercased().utf16)
        var exact: [SlashMatch<Candidate>] = []
        var begins: [SlashMatch<Candidate>] = []
        var inside: [SlashMatch<Candidate>] = []
        for candidate in candidates {
            let names = [candidate.name] + candidate.aliases
            if names.contains(where: { Array($0.utf16) == typed }) {
                exact.append(SlashMatch(candidate: candidate, exact: !name.continues))
            } else if names.contains(where: { Array($0.lowercased().utf16).starts(with: low) }) {
                begins.append(SlashMatch(candidate: candidate, exact: false))
            } else if has(Array(candidate.name.lowercased().utf16), low) {
                inside.append(SlashMatch(candidate: candidate, exact: false))
            }
        }
        return exact + begins + inside
    }

    /// Whether `units` has `part` somewhere in it.
    private static func has(_ units: [UInt16], _ part: [UInt16]) -> Bool {
        guard part.count <= units.count else { return false }
        return (0...(units.count - part.count)).contains { units[$0..<($0 + part.count)].elementsEqual(part) }
    }

    /// Takes `name` into `text`: it stands in the place of the name being typed, through that
    /// word's end, with one space after it and the caret after the space. The text it leaves;
    /// nil, and nothing changed, while no name is being typed. Whether `name` is one of the
    /// candidates shown is the caller's to see to.
    public mutating func take(_ name: String, text: String) -> String? {
        let units = Array(text.utf16)
        guard let word = Self.typed(units, caret) else { return nil }
        var end = caret
        while end < units.count, !Self.isSpace(units[end]) { end += 1 }
        // A space that already follows the word is the one after the name.
        let rest = end < units.count && units[end] == Self.space ? units[(end + 1)...] : units[end...]
        let head = Array(units[..<word.at]) + [Self.slash] + Array(name.utf16) + [Self.space]
        caret = head.count
        closedAt = nil
        return String(decoding: head + rest, as: UTF16.self)
    }
}
