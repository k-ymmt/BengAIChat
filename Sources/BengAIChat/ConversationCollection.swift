// The conversation on iOS: a `UICollectionView` whose own layout places the rows in one
// column from the heights its cells measured (`ConversationColumn`), and which keeps to the
// end of the conversation, or to the row the user was reading, after every layout of its
// own (`ConversationCollectionView.layoutSubviews`). Each cell draws its row with SwiftUI.
#if os(iOS)
import BengAIChatCore
import SwiftUI
import UIKit

struct ConversationCollection: UIViewRepresentable {
    let rows: [ListedRow]
    /// What covers the list's ends: the bars above, the field and what else stands below, the keyboard.
    let insets: EdgeInsets
    /// The look the rows are drawn in: a row drawn is drawn again when it changes.
    let style: ChatStyle
    let sends: Int
    let onNearBeginning: (() -> Void)?
    let onNear: (String) -> Void
    let row: (ListedRow) -> AnyView

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ConversationCollectionView {
        let view = ConversationCollectionView()
        context.coordinator.attach(view)
        context.coordinator.sends = sends
        return view
    }

    func updateUIView(_ view: ConversationCollectionView, context: Context) {
        view.older = onNearBeginning
        view.near = onNear
        view.layout.metrics = style.conversation
        context.coordinator.update(rows: rows, insets: insets, style: style, sends: sends, row: row)
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegate {
        private weak var view: ConversationCollectionView?
        private var dataSource: UICollectionViewDiffableDataSource<Int, String>?
        private var rows: [String: ListedRow] = [:]
        private var row: (ListedRow) -> AnyView = { _ in AnyView(EmptyView()) }
        private var style: ChatStyle?
        var sends = 0

        func attach(_ view: ConversationCollectionView) {
            self.view = view
            view.delegate = self
            let cell = UICollectionView.CellRegistration<ConversationCell, String> { [weak self] cell, _, id in
                guard let self, let row = self.rows[id] else { return }
                let content = self.row(row)
                cell.contentConfiguration = UIHostingConfiguration { content }
                    .margins(.all, 0)
                    .minSize(width: 0, height: 0)
                cell.backgroundConfiguration = .clear()
            }
            dataSource = UICollectionViewDiffableDataSource(collectionView: view) { collection, path, id in
                collection.dequeueConfiguredReusableCell(using: cell, for: path, item: id)
            }
        }

        func update(rows list: [ListedRow], insets: EdgeInsets, style: ChatStyle, sends: Int, row: @escaping (ListedRow) -> AnyView) {
            guard let view, let dataSource else { return }
            self.row = row
            // A cell keeps what it drew: under another look, every row drawn is drawn again.
            let restyled = self.style != nil && self.style != style
            self.style = style
            let old = rows
            rows = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
            view.cover(top: insets.top, bottom: insets.bottom, leading: insets.leading, trailing: insets.trailing)

            let ids = list.map(\.id)
            var snapshot = dataSource.snapshot()
            var moved = false
            if snapshot.sectionIdentifiers.isEmpty || snapshot.itemIdentifiers != ids {
                // The rows read are those in sight now, wherever the user has moved the list
                // to: rows that came in above them (a page of older messages, something opened
                // above) leave them where they are, once. Rows that came in anywhere else move
                // nothing while the user moves the list.
                let reading = view.reading()
                let before = view.layout.column
                view.layout.set(rows: list)
                if let reading, reading.movedDown(from: before, to: view.layout.column) { view.hold(reading) }
                snapshot = NSDiffableDataSourceSnapshot()
                snapshot.appendSections([0])
                snapshot.appendItems(ids)
                moved = true
            }
            // A row that is drawn otherwise now: drawn again, and measured again by its cell.
            let changed = list.filter { old[$0.id] != nil && (restyled || old[$0.id] != $0) }.map(\.id)
            if !changed.isEmpty {
                // What such a row says of itself may have changed with what it shows: the
                // layout is asked for a row's mark and whether it keeps its place.
                if !moved { view.layout.refresh(rows: list) }
                snapshot.reconfigureItems(changed)
            }
            if moved || !changed.isEmpty {
                view.rowsChanged()
                dataSource.apply(snapshot, animatingDifferences: false)
            }

            if sends != self.sends {
                self.sends = sends
                view.followEnd()
            }
        }

        // MARK: The user's scrolling

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            view?.scrolled()
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { view?.letGo() }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            view?.letGo()
        }

        func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
            view?.letGo()
        }
    }
}

/// The list itself. It keeps to the end of the conversation while it follows it, and else
/// to the row the user was reading, after each of its layouts: rows measured, rows that came
/// or went, what covers its ends changed, its size changed. While the user moves it, where it
/// goes is the user's.
final class ConversationCollectionView: UICollectionView {
    let layout = ConversationLayout()
    /// Whether the list keeps to the end of the conversation, and where it goes for that. Only
    /// the user scrolling away from the end turns it off; reaching the end by any road turns
    /// it on. Where the user let the list rest near the end, it stays until the end moves.
    private var following = ConversationFollowing()
    /// The row the user was reading, kept in place while the list does not follow the end.
    private var anchor: ConversationAnchor?
    /// The list is putting itself where it belongs: the scrolling that comes of it is not the user's.
    private var settling = false
    /// A message was sent from here while the list was moving: once it comes to rest, it goes
    /// to the end, wherever it rests.
    private var endAsked = false
    /// Rows came in above those in sight: the next layout keeps the row read where it was,
    /// following the end or not (a short conversation that a page of older messages made long),
    /// once.
    private var holding = false
    /// Where the list stood when it last moved, whoever moved it.
    private var seen: CGFloat = 0
    /// The list lays itself out: what moves it meanwhile (rows above what is in sight measured
    /// otherwise than they were taken to be) is not the user's.
    private var laying = false
    /// Told once the beginning of the conversation comes within one screen of sight: the time
    /// to read older messages. Nil while there are none to read, they are on their way, or the
    /// failure to read them is shown.
    var older: (() -> Void)? {
        didSet { if older != nil, oldValue == nil { setNeedsLayout() } }
    }
    /// The list asked for the page before and has not been told it is on its way yet.
    private var olderAsked = false
    /// Told of a row's `nearMark` once the row comes within one screen of sight.
    var near: ((String) -> Void)?
    /// The marks the list told of since the rows last changed.
    private var nearTold: Set<String> = []

    init() {
        super.init(frame: .zero, collectionViewLayout: layout)
        backgroundColor = .clear
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        // The keyboard of the screen follows the user's finger down as the conversation is
        // dragged, and is put away once dragged below its top edge; scrolling up to read leaves it.
        keyboardDismissMode = .interactive
        selfSizingInvalidation = .enabledIncludingConstraints
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a coder") }

    /// Whether the user's finger moves the list, or the list goes on moving after it.
    var userMoving: Bool { isTracking || isDragging || isDecelerating }

    private var scroll: ConversationScroll {
        ConversationScroll(
            contentHeight: contentSize.height,
            viewportHeight: bounds.height,
            insetTop: adjustedContentInset.top,
            insetBottom: adjustedContentInset.bottom
        )
    }

    /// What covers the list's ends changed: the list keeps the end, or the row read, in sight.
    func cover(top: CGFloat, bottom: CGFloat, leading: CGFloat, trailing: CGFloat) {
        let insets = UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
        if contentInset != insets {
            contentInset = insets
            verticalScrollIndicatorInsets = insets
            setNeedsLayout()
        }
        if layout.sides != (leading, trailing) {
            layout.sides = (leading, trailing)
            layout.invalidateLayout()
        }
    }

    /// A message was sent from here: the list follows the end again, and goes there.
    func followEnd() {
        following.followEnd()
        endAsked = true
        setNeedsLayout()
    }

    /// How tall what is in sight is: the list less the floating bars above and below.
    private var inSight: Double {
        max(0, bounds.height - adjustedContentInset.top - adjustedContentInset.bottom)
    }

    /// The rows the user is reading now, where the list stands now.
    func reading() -> ConversationAnchor? {
        ConversationAnchor(column: layout.column, offset: contentOffset.y, insetTop: adjustedContentInset.top, height: inSight, holds: layout.keepsPlace)
    }

    /// Rows came in above `reading`, the rows read: the next layout keeps them where they were.
    func hold(_ reading: ConversationAnchor) {
        anchor = reading
        holding = true
        setNeedsLayout()
    }

    /// The rows changed: a mark that is near is told of again.
    func rowsChanged() {
        nearTold = []
    }

    override func layoutSubviews() {
        laying = true
        super.layoutSubviews()
        laying = false
        settle()
    }

    /// Puts the list at the end while it follows it (where the user let it rest near the end,
    /// only once the end has moved: `ConversationFollowing`), else keeps the row the user was
    /// reading where it was. While the user moves it, only rows that changed (a page of older messages
    /// read as the user scrolls up) move it, by as much as the row read moved: the finger, or
    /// the glide after it, goes on from there.
    private func settle() {
        guard bounds.height > 0 else { return }
        defer {
            askOlder()
            askNear()
        }
        if userMoving {
            if holding, let anchor, let offset = anchor.offset(in: layout.column, insetTop: adjustedContentInset.top) {
                let target = CGFloat(offset)
                if abs(contentOffset.y - target) > 0.5 {
                    settling = true
                    contentOffset = CGPoint(x: contentOffset.x, y: target)
                    settling = false
                }
                remember()
            }
            holding = false
            return
        }
        let scroll = scroll
        // A message sent while the list moved goes to the end, even past rows that came in above.
        let sent = endAsked
        endAsked = false
        let target: CGFloat?
        if holding, !sent, let anchor, let offset = anchor.offset(in: layout.column, insetTop: scroll.insetTop) {
            let kept = scroll.clamped(offset)
            target = kept
            following.held(at: kept, in: scroll)
        } else if let end = following.target(from: contentOffset.y, in: scroll) {
            target = end
        } else if let anchor, let offset = anchor.offset(in: layout.column, insetTop: scroll.insetTop) {
            target = scroll.clamped(offset)
        } else {
            target = scroll.clamped(contentOffset.y)
        }
        holding = false
        if let target, abs(contentOffset.y - target) > 0.5 {
            settling = true
            contentOffset = CGPoint(x: contentOffset.x, y: target)
            settling = false
        }
        remember()
    }

    /// The list moved.
    func scrolled() {
        let moved = contentOffset.y - seen
        seen = contentOffset.y
        guard !settling else { return }
        // Rows that came in wait to be put in their place: the rows read are those taken as they
        // came. What the user moves meanwhile moves those rows as it moves the list, and is not
        // undone.
        if holding {
            if userMoving, !laying { anchor?.scrolled(by: Double(moved)) }
            return
        }
        following.moved(to: contentOffset.y, in: scroll, byUser: userMoving, endAsked: endAsked)
        // Only where the user moved it: the list also moves while its rows are measured, half
        // way to where it settles, and the row read is not where it stands then. Nor while rows
        // that came in wait to be put in their place: the rows are new, and the list is not yet
        // where they belong (UIKit moves it as the new rows are measured).
        if userMoving { remember() }
        askOlder()
        askNear()
    }

    /// Asks for the page before once the beginning is within one screen of sight. Asked after
    /// the list's layout, not inside it: the screen's state changes with it. Not while rows that
    /// came in wait to be put in their place: the list is not yet where they put it.
    private func askOlder() {
        guard let older, !olderAsked, !holding, scroll.nearBeginning(contentOffset.y) else { return }
        olderAsked = true
        DispatchQueue.main.async { [weak self] in
            self?.olderAsked = false
            older()
        }
    }

    /// Tells of every row's mark that is within one screen of sight, above it or below, once
    /// for each change of the rows: what the app reads for a mark changes the rows when it
    /// comes. Told after the list's layout, as `askOlder` is.
    private func askNear() {
        guard let tell = self.near, !holding else { return }
        let top = Double(contentOffset.y + adjustedContentInset.top)
        let sight = Double(bounds.height - adjustedContentInset.top - adjustedContentInset.bottom)
        let near = layout.column.indices(from: top - sight, to: top + sight * 2)
            .compactMap { layout.row(at: $0)?.nearMark }
            .filter { !nearTold.contains($0) }
        guard !near.isEmpty else { return }
        nearTold.formUnion(near)
        DispatchQueue.main.async {
            for mark in near { tell(mark) }
        }
    }

    /// The user let go: whether to follow is decided by where the list is now, and the list
    /// stays there; a message sent meanwhile takes it to the end.
    func letGo() {
        following.letGo(at: contentOffset.y, in: scroll, endAsked: endAsked)
        // Rows that came in and wait to be put in their place keep the row remembered before them.
        if !holding { remember() }
        setNeedsLayout()
    }

    private func remember() {
        anchor = ConversationAnchor(column: layout.column, offset: contentOffset.y, insetTop: adjustedContentInset.top, height: inSight, holds: layout.keepsPlace)
    }
}

/// A cell that is as high as what it draws at the width the layout gives it.
final class ConversationCell: UICollectionViewCell {
    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        let fitted = attributes.copy() as! UICollectionViewLayoutAttributes
        let size = contentView.systemLayoutSizeFitting(
            CGSize(width: attributes.size.width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        fitted.size.height = max(1, size.height.rounded(.up))
        return fitted
    }
}

/// One column of rows in the middle, no wider than the metrics say, with their room on either side.
final class ConversationLayout: UICollectionViewLayout {
    private(set) var column = ConversationColumn(margins: ConversationMetrics().margins)
    /// The room around the rows.
    var metrics = ConversationMetrics() {
        didSet {
            guard metrics != oldValue else { return }
            column.set(margins: metrics.margins)
            invalidateLayout()
        }
    }
    /// What covers the list's sides (a phone on its side).
    var sides: (CGFloat, CGFloat) = (0, 0)
    private var rows: [ListedRow] = []
    /// The rows that keep the conversation still around them, as the column stands.
    private var keeping: Set<String> = []
    private var rowX: CGFloat = 16
    private var rowWidth: CGFloat = 0

    /// The row at `index`, as the column stands.
    func row(at index: Int) -> ListedRow? {
        rows.indices.contains(index) ? rows[index] : nil
    }

    /// Whether the row of this id keeps the conversation still around it, as the column stands.
    func keepsPlace(_ id: String) -> Bool {
        keeping.contains(id)
    }

    /// The rows are now these. Called before the collection view is told of them.
    func set(rows: [ListedRow]) {
        self.rows = rows
        keeping = Set(rows.lazy.filter(\.keepsPlace).map(\.id))
        let width = column.width
        let estimates = Dictionary(rows.map { ($0.id, $0.estimatedHeight(width: width)) }, uniquingKeysWith: { _, new in new })
        column.set(ids: rows.map(\.id)) { estimates[$0] ?? 40 }
        invalidateLayout()
    }

    /// The same rows in the same order, as they are now: a row may say otherwise of itself
    /// (its mark, whether it keeps the conversation still) once what it shows has changed.
    /// The column and what was measured stay.
    func refresh(rows: [ListedRow]) {
        self.rows = rows
        keeping = Set(rows.lazy.filter(\.keepsPlace).map(\.id))
    }

    override func prepare() {
        super.prepare()
        guard let collectionView else { return }
        let room = max(0, collectionView.bounds.width - sides.0 - sides.1)
        let band = min(metrics.maxWidth, room)
        rowWidth = max(0, band - metrics.sidePadding * 2)
        rowX = sides.0 + (room - band) / 2 + metrics.sidePadding
        if Double(rowWidth) != column.width {
            column.set(width: Double(rowWidth))
            // The estimates are of the new width too.
            let width = column.width
            let estimates = Dictionary(rows.map { ($0.id, $0.estimatedHeight(width: width)) }, uniquingKeysWith: { _, new in new })
            column.set(ids: column.ids) { estimates[$0] ?? 40 }
        }
    }

    override var collectionViewContentSize: CGSize {
        CGSize(width: collectionView?.bounds.width ?? 0, height: column.contentHeight)
    }

    private func attributes(_ index: Int) -> UICollectionViewLayoutAttributes {
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: index, section: 0))
        attributes.frame = CGRect(x: rowX, y: column.tops[index], width: rowWidth, height: column.height(at: index))
        return attributes
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        column.indices(from: Double(rect.minY), to: Double(rect.maxY)).map(attributes)
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard indexPath.section == 0, column.ids.indices.contains(indexPath.item) else { return nil }
        return attributes(indexPath.item)
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }

    override func shouldInvalidateLayout(forPreferredLayoutAttributes preferred: UICollectionViewLayoutAttributes, withOriginalAttributes original: UICollectionViewLayoutAttributes) -> Bool {
        abs(preferred.size.height - original.size.height) >= 0.5
    }

    override func invalidationContext(forPreferredLayoutAttributes preferred: UICollectionViewLayoutAttributes, withOriginalAttributes original: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forPreferredLayoutAttributes: preferred, withOriginalAttributes: original)
        let index = preferred.indexPath.item
        guard column.ids.indices.contains(index) else { return context }
        let before = column.height(at: index)
        column.measure(column.ids[index], height: Double(preferred.size.height))
        // A row above what is in sight came out higher or lower than it was taken to be: what
        // is in sight moves with it, even while the user scrolls, so that it stands still.
        // A row cut by the top of what is in sight counts as above it: what is in sight of it is
        // its end, which stays where it is (a row of a page of older messages, measured as the
        // user scrolls up into it).
        if let collectionView, original.frame.minY < collectionView.contentOffset.y + collectionView.adjustedContentInset.top {
            context.contentOffsetAdjustment = CGPoint(x: 0, y: column.height(at: index) - before)
        }
        return context
    }
}
#endif
