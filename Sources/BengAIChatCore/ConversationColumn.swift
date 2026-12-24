// Where the rows of a conversation stand, and where the conversation is scrolled to, as the
// lists of it lay them out (`ConversationList` in BengAIChat). It knows no view: the iOS list (`UICollectionView`) and the macOS one (an `NSScrollView`) each
// hand it the rows, the heights they measured and the room they have, and set their scroll
// offset where it says.
//
// The conversation opens at its end and keeps to it as it grows. A row not yet drawn has an
// estimated height; one drawn has the height measured for it, kept by its id at that width. The
// lists ask where the end is after every layout of theirs, so that the end they keep to is
// always the end as measured then, never a place worked out from heights that changed since.

/// The rows of a conversation in one column, top to bottom, with what each takes.
public struct ConversationColumn: Equatable, Sendable {
    /// The room above the first row and below the last, and between two rows.
    public struct Margins: Equatable, Sendable {
        public var top: Double
        public var bottom: Double
        public var spacing: Double

        public init(top: Double, bottom: Double, spacing: Double) {
            self.top = top
            self.bottom = bottom
            self.spacing = spacing
        }
    }

    public private(set) var margins: Margins
    /// The rows' ids, top to bottom.
    public private(set) var ids: [String] = []
    /// The width the heights were measured at. A new width forgets them.
    public private(set) var width: Double = 0
    /// What each row was measured to take at `width`.
    private var measured: [String: Double] = [:]
    /// What a row not yet measured is taken to take.
    private var estimated: [String: Double] = [:]
    /// Where each id stands in `ids`.
    private var positions: [String: Int] = [:]
    /// Where each row's top stands, in the order of `ids`.
    public private(set) var tops: [Double] = []
    /// What the rows take with the margins.
    public private(set) var contentHeight: Double = 0

    public init(margins: Margins) {
        self.margins = margins
        contentHeight = margins.top + margins.bottom
    }

    /// The rows are now these, each with what it is taken to take until it is measured. A row
    /// kept keeps the height measured for it.
    public mutating func set(ids: [String], estimate: (String) -> Double) {
        self.ids = ids
        positions = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = Set(ids)
        measured = measured.filter { kept.contains($0.key) }
        estimated = Dictionary(uniqueKeysWithValues: ids.map { ($0, max(1, estimate($0))) })
        place()
    }

    /// The room around the rows is now this. The heights measured hold: the rows are as wide as before.
    public mutating func set(margins: Margins) {
        guard margins != self.margins else { return }
        self.margins = margins
        place()
    }

    /// The room is now this wide. Heights measured at another width no longer hold.
    public mutating func set(width: Double) {
        guard width != self.width else { return }
        self.width = width
        measured = [:]
        place()
    }

    /// A row was measured. Returns whether that changed where anything stands.
    @discardableResult
    public mutating func measure(_ id: String, height: Double) -> Bool {
        guard estimated[id] != nil else { return false }
        let height = max(1, height)
        if let old = measured[id], abs(old - height) < 0.5 { return false }
        measured[id] = height
        place()
        return true
    }

    /// Whether the row was measured at the present width.
    public func isMeasured(_ id: String) -> Bool { measured[id] != nil }

    /// What the row takes: as measured, or as estimated.
    public func height(at index: Int) -> Double {
        let id = ids[index]
        return measured[id] ?? estimated[id] ?? 1
    }

    public func index(of id: String) -> Int? { positions[id] }

    /// The first row whose end is below `top`: `ids.count` when there is none.
    public func first(endingBelow top: Double) -> Int {
        var low = 0, high = ids.count
        while low < high {
            let middle = (low + high) / 2
            if tops[middle] + height(at: middle) <= top { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// The rows that are at least partly between `top` and `bottom`.
    public func indices(from top: Double, to bottom: Double) -> Range<Int> {
        guard !ids.isEmpty, bottom >= top else { return 0..<0 }
        let low = first(endingBelow: top)
        var end = low
        while end < ids.count, tops[end] < bottom { end += 1 }
        return low..<end
    }

    /// Where the row stands, if it is one of the rows.
    public func top(of id: String) -> Double? {
        positions[id].map { tops[$0] }
    }

    private mutating func place() {
        var y = margins.top
        tops = []
        tops.reserveCapacity(ids.count)
        for index in ids.indices {
            if index > 0 { y += margins.spacing }
            tops.append(y)
            y += height(at: index)
        }
        contentHeight = y + margins.bottom
    }
}

/// Where a conversation is scrolled to, as far as keeping to its end is concerned. Offsets are
/// those of a scroll view whose content begins at zero, with `insetTop` and `insetBottom` of
/// room covered by what floats over it (the bars above, the composer below, the keyboard).
public struct ConversationScroll: Equatable, Sendable {
    /// Within this of the end, the conversation counts as at its end: the user scrolling back
    /// there follows it again.
    public static let followWithin = 80.0

    public var contentHeight: Double
    public var viewportHeight: Double
    public var insetTop: Double
    public var insetBottom: Double

    public init(contentHeight: Double, viewportHeight: Double, insetTop: Double, insetBottom: Double) {
        self.contentHeight = contentHeight
        self.viewportHeight = viewportHeight
        self.insetTop = insetTop
        self.insetBottom = insetBottom
    }

    /// The offset at which the end of the conversation stands just above what covers the
    /// bottom. A conversation shorter than its room stays at the top.
    public var endOffset: Double {
        max(-insetTop, contentHeight + insetBottom - viewportHeight)
    }

    /// The offset nearest to `offset` that the scroll view can rest at.
    public func clamped(_ offset: Double) -> Double {
        min(max(offset, -insetTop), endOffset)
    }

    /// How far the end of the conversation is below what is in sight at `offset`: less than
    /// zero when it was scrolled past its end.
    public func fromEnd(_ offset: Double) -> Double {
        endOffset - offset
    }

    /// Whether the conversation at `offset` is at its end, as far as following it is concerned.
    public func atEnd(_ offset: Double) -> Bool {
        fromEnd(offset) <= Self.followWithin
    }

    /// Whether the beginning of the conversation is within one screen of what is in sight at
    /// `offset` (the room between what covers the ends): the page of older messages before it
    /// is read then. A conversation shorter than its room is.
    public func nearBeginning(_ offset: Double) -> Bool {
        offset + insetTop <= max(0, viewportHeight - insetTop - insetBottom)
    }
}

/// Whether a conversation keeps to its end, and where its list goes for that after a layout.
/// Both lists hold one and ask it.
///
/// Following the end means going there when the end moves: an item came, text grew, what
/// covers the bottom grew or shrank, the list was resized. It never means taking back what the
/// user did: where the user let the list rest, near its end, it stays until the end itself
/// moves. Only a message sent from here takes it to the end at once.
public struct ConversationFollowing: Equatable, Sendable {
    /// Whether the list keeps to the end of the conversation.
    public private(set) var follows = true
    /// Where the end stood when the user let the list rest near it: while it stands there
    /// still, the list stays where the user left it.
    private var resting: ConversationScroll?

    public init() {}

    /// The list moved at `offset`, by the user (a finger, the glide after it, a live scroll)
    /// or not, and not by its own settling. Reaching the end by any road follows it again;
    /// only the user leaves it, unless a message was sent meanwhile (`endAsked`).
    public mutating func moved(to offset: Double, in scroll: ConversationScroll, byUser: Bool, endAsked: Bool) {
        if scroll.atEnd(offset) {
            follows = true
        } else if byUser, !endAsked {
            follows = false
            resting = nil
        }
    }

    /// The user let the list rest at `offset`: whether to follow is decided by where it rests,
    /// and it stays there. A message sent while the user moved it (`endAsked`) takes it to
    /// the end instead.
    public mutating func letGo(at offset: Double, in scroll: ConversationScroll, endAsked: Bool) {
        if endAsked {
            followEnd()
        } else {
            follows = scroll.atEnd(offset)
            resting = follows ? scroll : nil
        }
    }

    /// A message was sent from here: the list follows the end and goes there.
    public mutating func followEnd() {
        follows = true
        resting = nil
    }

    /// Rows that came in above the rows read were put in their place, at `offset`: whether to
    /// follow is decided by where they left the list, and it stays there,
    /// as where the user let it rest, until the end moves.
    public mutating func held(at offset: Double, in scroll: ConversationScroll) {
        follows = scroll.atEnd(offset)
        resting = follows ? scroll : nil
    }

    /// Where a list that stands at `offset` goes after a layout of its own, as far as following
    /// is concerned: the end while it follows, unless the user let it rest and the end has not
    /// moved since; nil while it does not follow (the row read decides then).
    public mutating func target(from offset: Double, in scroll: ConversationScroll) -> Double? {
        guard follows else { return nil }
        if let resting, resting.sameEnd(as: scroll) { return scroll.clamped(offset) }
        resting = nil
        return scroll.endOffset
    }
}

extension ConversationScroll {
    /// Whether the end of the conversation stands where it stands in `other`: the same content,
    /// room and covers, to half a point.
    func sameEnd(as other: ConversationScroll) -> Bool {
        abs(contentHeight - other.contentHeight) < 0.5
            && abs(viewportHeight - other.viewportHeight) < 0.5
            && abs(insetTop - other.insetTop) < 0.5
            && abs(insetBottom - other.insetBottom) < 0.5
    }
}

/// The rows that are in sight, and how far below the top of what is in sight each one's top
/// stands: what keeps the conversation still while rows above it change their height or come
/// in above it (a page of older messages), when it does not keep to its end. Several rows are
/// kept, so that one whose id changes (a group of rows that older ones joined) leaves the
/// next one to hold.
public struct ConversationAnchor: Equatable, Sendable {
    /// One row and where it stood.
    public struct Mark: Equatable, Sendable {
        public var id: String
        /// The row's top, less the top of what is in sight (the offset and the inset above).
        public var below: Double

        public init(id: String, below: Double) {
            self.id = id
            self.below = below
        }
    }

    /// How many rows an anchor keeps.
    public static let kept = 3

    public var marks: [Mark]

    public init(marks: [Mark]) {
        self.marks = marks
    }

    /// The first rows in sight at `offset`, of those that `holds` takes: a row that stays at
    /// the top whatever comes in below it (the button that reads older messages) holds nothing
    /// in place. Rows that begin in sight come first; a row that begins above it and ends in it
    /// comes last, since what is in sight of it is its end, which moves as it is measured. A row
    /// that begins below what is in sight (`height` below its top) is none: when all that is in
    /// sight is one tall row, rows that come in below it move the rows after it, not the one read.
    public init?(column: ConversationColumn, offset: Double, insetTop: Double, height: Double = .infinity, holds: (String) -> Bool = { _ in true }) {
        let top = offset + insetTop
        var marks: [Mark] = []
        var cut: [Mark] = []
        var index = column.first(endingBelow: top)
        while index < column.ids.count, marks.count < Self.kept, column.tops[index] < top + height {
            let id = column.ids[index]
            if holds(id) {
                let mark = Mark(id: id, below: column.tops[index] - top)
                if mark.below < 0 { cut.append(mark) } else { marks.append(mark) }
            }
            index += 1
        }
        marks += cut
        guard !marks.isEmpty else { return nil }
        self.marks = marks
    }

    /// Whether rows came in above the rows read, now that the column is `next` and was
    /// `before`: the first of its rows still there stands lower than it did (a page
    /// of older items was read, or a group of rows opened above it). The first row may
    /// be gone (an item that was taken away), which leaves the next to tell.
    public func movedDown(from before: ConversationColumn, to next: ConversationColumn) -> Bool {
        for mark in marks {
            guard let now = next.top(of: mark.id) else { continue }
            guard let then = before.top(of: mark.id) else { return false }
            return now > then + 0.5
        }
        return false
    }

    /// The list was scrolled down by `distance` since the anchor was taken (up, less than
    /// zero): its rows stand that much higher in sight, and are kept there. What the user
    /// scrolled while rows that came in waited to be put in their place is not undone.
    public mutating func scrolled(by distance: Double) {
        for index in marks.indices { marks[index].below -= distance }
    }

    /// The offset that puts the first of its rows still there where it was, or nil when they are all gone.
    public func offset(in column: ConversationColumn, insetTop: Double) -> Double? {
        for mark in marks {
            if let index = column.index(of: mark.id) { return column.tops[index] - mark.below - insetTop }
        }
        return nil
    }
}
