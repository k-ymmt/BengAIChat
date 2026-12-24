// The conversation on macOS: an `NSScrollView` whose document places the rows in one column
// itself (`ConversationColumn`), drawing with SwiftUI only the rows in and near sight, each
// measured at the column's width as it is placed. It keeps to the end of the conversation, or
// to the row the user was reading, after every layout of its own
// (`ConversationScrollView.arrange`), as the iOS list does (`ConversationCollection.swift`).
#if os(macOS)
import AppKit
import BengAIChatCore
import SwiftUI

struct ConversationDocument: NSViewRepresentable {
    let rows: [ListedRow]
    /// What covers the list's ends: the toolbar above, the field and what else stands below.
    let insets: EdgeInsets
    /// The look the rows are drawn in.
    let style: ChatStyle
    let sends: Int
    let onNearBeginning: (() -> Void)?
    let onNear: (String) -> Void
    let row: (ListedRow) -> AnyView

    func makeNSView(context: Context) -> ConversationScrollView {
        let view = ConversationScrollView()
        view.sends = sends
        return view
    }

    func updateNSView(_ view: ConversationScrollView, context: Context) {
        view.older = onNearBeginning
        view.near = onNear
        view.update(rows: rows, insets: insets, metrics: style.conversation, sends: sends, row: row)
    }
}

/// The list itself. It follows the end of the conversation until the user scrolls away from
/// it, and keeps the row the user was reading in place otherwise; while the user scrolls,
/// where it goes is the user's.
final class ConversationScrollView: NSScrollView {
    /// Rows this far beyond what is in sight are drawn too, so that scrolling finds them ready.
    private static let reach: CGFloat = 400

    private let document = ConversationDocumentView()
    private var column = ConversationColumn(margins: ConversationMetrics().margins)
    /// The room around the rows.
    private var metrics = ConversationMetrics()
    private var rows: [String: ListedRow] = [:]
    private var row: (ListedRow) -> AnyView = { _ in AnyView(EmptyView()) }
    /// The rows drawn now, by id.
    private var placed: [String: NSHostingView<AnyView>] = [:]
    private var rowX: CGFloat = 16
    /// What covers the list's sides: the sidebar, which floats over the content.
    private var sides: (CGFloat, CGFloat) = (0, 0)
    private var rowWidth: CGFloat = 0
    /// Whether the list keeps to the end of the conversation, and where it goes for that.
    /// Where the user let the list rest near the end, it stays until the end moves.
    private var following = ConversationFollowing()
    /// The row the user was reading.
    private var anchor: ConversationAnchor?
    /// The user scrolls with a trackpad, or the scrolling goes on after it.
    private var liveScrolling = false
    /// The list is putting itself where it belongs: the scrolling that comes of it is not the user's.
    private var settling = false
    /// A message was sent from here while the user scrolled: once the scrolling ends, the list
    /// goes to the end, wherever it is.
    private var endAsked = false
    /// Rows came in above those in sight: the next arranging keeps the row read where it was,
    /// following the end or not (a short conversation that a page of older messages made long),
    /// once.
    private var holding = false
    /// Where the list stood when it last moved, whoever moved it.
    private var seen = 0.0
    private var arranging = false
    var sends = 0
    /// Told once the beginning of the conversation comes within one screen of sight: the time
    /// to read older messages. Nil while there are none to read, they are on their way, or the
    /// failure to read them is shown.
    var older: (() -> Void)? {
        didSet { if older != nil, oldValue == nil { needsLayout = true } }
    }
    /// The list asked for the page before and has not been told it is on its way yet.
    private var olderAsked = false
    /// Told of a row's `nearMark` once the row comes within one screen of sight.
    var near: ((String) -> Void)?
    /// The marks the list told of since the rows last changed.
    private var nearTold: Set<String> = []

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        automaticallyAdjustsContentInsets = false
        documentView = document
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(boundsChanged), name: NSView.boundsDidChangeNotification, object: contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(liveScrollStarted), name: NSScrollView.willStartLiveScrollNotification, object: self)
        NotificationCenter.default.addObserver(self, selector: #selector(liveScrollEnded), name: NSScrollView.didEndLiveScrollNotification, object: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a coder") }

    func update(rows list: [ListedRow], insets: EdgeInsets, metrics: ConversationMetrics, sends: Int, row: @escaping (ListedRow) -> AnyView) {
        self.row = row
        let old = rows
        rows = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        if metrics != self.metrics {
            self.metrics = metrics
            column.set(margins: metrics.margins)
            // The rows are placed and measured again in the room they have now.
            rowWidth = -1
        }
        // The content insets alone place the scroller too: AppKit tiles it inside them, from the
        // lower edge of what floats above (a toolbar, a banner) to the upper edge of what
        // stands below (the field), and follows them as either grows and shrinks.
        // `scrollerInsets` would be added to them, and is left at zero.
        let covered = NSEdgeInsets(top: insets.top, left: 0, bottom: insets.bottom, right: 0)
        if contentInsets.top != covered.top || contentInsets.bottom != covered.bottom {
            contentInsets = covered
        }
        if sides != (insets.leading, insets.trailing) {
            sides = (insets.leading, insets.trailing)
            rowWidth = -1
        }
        let ids = list.map(\.id)
        if ids != column.ids {
            // The rows read are those in sight now, wherever the user has scrolled to: rows
            // that came in above them (a page of older messages, something opened above) leave
            // them where they are, once. Rows that came in anywhere else move nothing while
            // the user scrolls. They are read of the rows as they were, which the column still holds.
            let reading = ConversationAnchor(column: column, offset: Double(contentView.bounds.origin.y), insetTop: contentInsets.top, height: inSight, holds: { old[$0]?.keepsPlace ?? false })
            let before = column
            let width = column.width
            let estimates = Dictionary(list.map { ($0.id, $0.estimatedHeight(width: width)) }, uniquingKeysWith: { _, new in new })
            column.set(ids: ids) { estimates[$0] ?? 40 }
            if let reading, reading.movedDown(from: before, to: column) {
                anchor = reading
                holding = true
            }
            for (id, host) in placed where rows[id] == nil {
                host.removeFromSuperview()
                placed[id] = nil
            }
        }
        // Every row drawn is handed what it draws now: what it reads around it may have changed
        // too. One drawn otherwise is measured again.
        for (id, host) in placed {
            guard let current = rows[id] else { continue }
            host.rootView = content(current)
            if old[id] != current { measure(id, host) }
        }
        if sends != self.sends {
            self.sends = sends
            following.followEnd()
            endAsked = true
        }
        if old != rows { nearTold = [] }
        needsLayout = true
    }

    /// What a row draws: its view at the column's width, as high as it needs, telling of its height when it changes.
    private func content(_ row: ListedRow) -> AnyView {
        let id = row.id
        return AnyView(
            self.row(row)
                .frame(width: rowWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { [weak self] height in
                    guard let self else { return }
                    if self.measured(id, height: Double(height)) { self.needsLayout = true }
                }
        )
    }

    private func measure(_ id: String, _ host: NSHostingView<AnyView>) {
        measured(id, height: Double(host.fittingSize.height.rounded(.up)))
    }

    /// A row was measured. One that begins above what is in sight moves what is in sight with
    /// it, even while the user scrolls, so that what the user sees stands still.
    @discardableResult
    private func measured(_ id: String, height: Double) -> Bool {
        guard let index = column.index(of: id) else { return false }
        let before = column.height(at: index)
        // A row cut by the top of what is in sight counts as above it: what is in sight of it is
        // its end, which stays where it is (a row of a page of older messages, measured as the
        // user scrolls up into it).
        let above = column.tops[index] < Double(contentView.bounds.origin.y + contentInsets.top)
        guard column.measure(id, height: height) else { return false }
        if above {
            let moved = column.height(at: index) - before
            document.setFrameSize(CGSize(width: document.frame.width, height: max(CGFloat(column.contentHeight), 1)))
            settling = true
            contentView.scroll(to: NSPoint(x: 0, y: contentView.bounds.origin.y + moved))
            reflectScrolledClipView(contentView)
            settling = false
        }
        return true
    }

    override func layout() {
        super.layout()
        arrange()
    }

    private var scroll: ConversationScroll {
        ConversationScroll(
            contentHeight: column.contentHeight,
            viewportHeight: contentView.bounds.height,
            insetTop: contentInsets.top,
            insetBottom: contentInsets.bottom
        )
    }

    /// Draws the rows in and near sight, measured, and puts the list at the end while it
    /// follows it, or keeps the row read in place. Putting it somewhere may bring other rows
    /// into sight, which are drawn and measured in turn.
    private func arrange() {
        guard !arranging else { return }
        arranging = true
        defer { arranging = false }
        let room = max(0, contentView.bounds.width - sides.0 - sides.1)
        let band = min(metrics.maxWidth, room)
        let width = max(0, band - metrics.sidePadding * 2)
        // The column stands in the middle of the room, which may change without the width
        // changing (a room wider than the widest column).
        rowX = sides.0 + (room - band) / 2 + metrics.sidePadding
        if width != rowWidth {
            rowWidth = width
            column.set(width: Double(width))
            // The estimates are of the new width too: left as they were, the rows not yet
            // measured would change their heights with the next change of the rows, and what
            // is in sight would move with them.
            let estimates = rows.mapValues { $0.estimatedHeight(width: Double(width)) }
            column.set(ids: column.ids) { estimates[$0] ?? 40 }
            for (id, host) in placed {
                if let current = rows[id] { host.rootView = content(current) }
            }
        }
        guard rowWidth > 0, contentView.bounds.height > 0 else { return }

        for _ in 0..<4 {
            draw()
            let before = contentView.bounds.origin.y
            settle()
            if abs(contentView.bounds.origin.y - before) < 0.5 { break }
        }
        draw()
        remember()
        askOlder()
        askNear()
    }

    /// Tells of every row's mark that is within one screen of sight, above it or below, once
    /// for each change of the rows: what the app reads for a mark changes the rows when it
    /// comes. Told after the list's layout, as `askOlder` is.
    private func askNear() {
        guard let tell = self.near, !holding else { return }
        let top = Double(contentView.bounds.origin.y + contentInsets.top)
        let sight = Double(contentView.bounds.height - contentInsets.top - contentInsets.bottom)
        let near = column.indices(from: top - sight, to: top + sight * 2)
            .compactMap { rows[column.ids[$0]]?.nearMark }
            .filter { !nearTold.contains($0) }
        guard !near.isEmpty else { return }
        nearTold.formUnion(near)
        DispatchQueue.main.async {
            for mark in near { tell(mark) }
        }
    }

    /// Asks for the page before once the beginning is within one screen of sight. Asked after
    /// the list's layout, not inside it: the screen's state changes with it. Not while rows that
    /// came in wait to be put in their place: the list is not yet where they put it.
    private func askOlder() {
        guard let older, !olderAsked, !holding, scroll.nearBeginning(Double(contentView.bounds.origin.y)) else { return }
        olderAsked = true
        DispatchQueue.main.async { [weak self] in
            self?.olderAsked = false
            older()
        }
    }

    /// Draws and measures the rows in and near sight, lets go of the others, and places them all.
    private func draw() {
        // The document takes the column's height before what is in reach is worked out: a
        // shorter document moves what is in sight up, and the rows drawn must be those there.
        var wanted = 0..<0
        for _ in 0..<4 {
            let origin = contentView.bounds.origin.y
            wanted = measureInReach()
            resizeDocument()
            if abs(contentView.bounds.origin.y - origin) < 0.5 { break }
        }
        let kept = Set(wanted.map { column.ids[$0] })
        for (id, host) in placed where !kept.contains(id) {
            host.removeFromSuperview()
            placed[id] = nil
        }
        for index in wanted {
            let id = column.ids[index]
            placed[id]?.frame = CGRect(x: rowX, y: column.tops[index], width: rowWidth, height: column.height(at: index))
        }
    }

    private func resizeDocument() {
        let size = CGSize(width: contentView.bounds.width, height: max(CGFloat(column.contentHeight), 1))
        if document.frame.size != size { document.setFrameSize(size) }
    }

    /// Draws and measures the rows in reach of what is in sight, and says which they are.
    private func measureInReach() -> Range<Int> {
        resizeDocument()
        func reach() -> Range<Int> {
            column.indices(
                from: Double(contentView.bounds.origin.y - Self.reach),
                to: Double(contentView.bounds.origin.y + contentView.bounds.height + Self.reach)
            )
        }
        // Measuring a row moves those below it: measure until what is in reach is all measured.
        var wanted = reach()
        for _ in 0..<8 {
            var measuredAny = false
            for index in wanted {
                let id = column.ids[index]
                guard let current = rows[id] else { continue }
                let host = placed[id] ?? make(current)
                if !column.isMeasured(id) {
                    measure(id, host)
                    measuredAny = true
                }
            }
            let next = reach()
            if !measuredAny, next == wanted { break }
            wanted = next
        }
        return wanted
    }

    private func make(_ row: ListedRow) -> NSHostingView<AnyView> {
        let host = NSHostingView(rootView: content(row))
        host.sizingOptions = [.intrinsicContentSize]
        document.addSubview(host)
        placed[row.id] = host
        return host
    }

    /// Puts the list at the end while it follows it (where the user let it rest near the end,
    /// only once the end has moved: `ConversationFollowing`), else keeps the row the user was
    /// reading where it was. While the user scrolls, only rows that came in above the rows read (a
    /// page of older messages read as the user scrolls up) move it, by as much as the row read
    /// moved: the scrolling goes on from there, with what the user scrolled meanwhile.
    private func settle() {
        defer { holding = false }
        if liveScrolling {
            if holding, let anchor, let kept = anchor.offset(in: column, insetTop: contentInsets.top) {
                if abs(Double(contentView.bounds.origin.y) - kept) > 0.5 {
                    settling = true
                    contentView.scroll(to: NSPoint(x: 0, y: kept))
                    reflectScrolledClipView(contentView)
                    settling = false
                }
            }
            return
        }
        let scroll = scroll
        let offset = Double(contentView.bounds.origin.y)
        // A message sent while the user scrolled goes to the end, even past rows that came in above.
        let sent = endAsked
        endAsked = false
        let target: Double
        if holding, !sent, let anchor, let kept = anchor.offset(in: column, insetTop: scroll.insetTop) {
            target = scroll.clamped(kept)
            following.held(at: target, in: scroll)
        } else if let end = following.target(from: offset, in: scroll) {
            target = end
        } else if let anchor, let kept = anchor.offset(in: column, insetTop: scroll.insetTop) {
            target = scroll.clamped(kept)
        } else {
            target = scroll.clamped(offset)
        }
        guard abs(offset - target) > 0.5 else { return }
        settling = true
        contentView.scroll(to: NSPoint(x: 0, y: target))
        reflectScrolledClipView(contentView)
        settling = false
    }

    private func remember() {
        anchor = ConversationAnchor(column: column, offset: Double(contentView.bounds.origin.y), insetTop: contentInsets.top, height: inSight, holds: { [rows] in rows[$0]?.keepsPlace ?? false })
    }

    /// How tall what is in sight is: the list less the floating bars above and below.
    private var inSight: Double {
        max(0, Double(contentView.bounds.height) - contentInsets.top - contentInsets.bottom)
    }

    // MARK: The user's scrolling

    @objc private func boundsChanged() {
        let offset = Double(contentView.bounds.origin.y)
        let moved = offset - seen
        seen = offset
        guard !settling, !arranging else { return }
        // Rows that came in wait to be put in their place: what is in sight is not yet where
        // they belong, and the rows read are those taken as they came. What the user scrolls
        // meanwhile moves those rows as it moves the list, and is not undone.
        if holding {
            anchor?.scrolled(by: moved)
            needsLayout = true
            return
        }
        if wheeling, !liveScrolling {
            // A mouse's wheel moves the list a notch at a time, with no live scroll around it:
            // each notch is the user letting it rest where it went.
            following.letGo(at: offset, in: scroll, endAsked: endAsked)
        } else {
            following.moved(to: offset, in: scroll, byUser: liveScrolling || wheeling, endAsked: endAsked)
        }
        remember()
        needsLayout = true
    }

    /// A mouse's wheel scrolls without a live scroll: the event's own scrolling is the user's.
    private var wheeling = false

    override func scrollWheel(with event: NSEvent) {
        wheeling = true
        super.scrollWheel(with: event)
        wheeling = false
    }

    @objc private func liveScrollStarted() {
        liveScrolling = true
    }

    @objc private func liveScrollEnded() {
        liveScrolling = false
        following.letGo(at: Double(contentView.bounds.origin.y), in: scroll, endAsked: endAsked)
        // Rows that came in and wait to be put in their place keep the row remembered before them.
        if !holding { remember() }
        needsLayout = true
    }
}

/// The document of the list: top to bottom, as the column is.
final class ConversationDocumentView: NSView {
    override var isFlipped: Bool { true }
}
#endif
