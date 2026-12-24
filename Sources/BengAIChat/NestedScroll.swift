// What scrolls inside a row of a conversation, or inside anything else that scrolls: a code
// block and a table. It always scrolls sideways, and up and down too when it is given a
// `maxHeight`, past which it scrolls.
//
// On iOS it is SwiftUI's `ScrollView`: UIKit's gestures hand a drag the inner view cannot
// take on to the list around it. On macOS SwiftUI's `ScrollView` takes every scroll of the
// wheel and the trackpad given to it, whichever way it goes, and passes none on to the view
// it stands in: a conversation stands still while the pointer is over a code block or a
// table. There it is `NestedScrollView`, which takes a scroll only where it can move that way
// and hands every other one on to the view around it, as `ScrollTaker` in BengAIChatCore
// decides.
import BengAIChatCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

public struct NestedScroll<Content: View>: View {
    private let maxHeight: CGFloat?
    private let content: Content

    /// - Parameter maxHeight: How high it grows before it scrolls up and down; nil for one
    ///   that only scrolls sideways and is as high as its content.
    public init(maxHeight: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.maxHeight = maxHeight
        self.content = content()
    }

    #if os(macOS)
    /// The Mac's setting of the scroll bars: where they show always, the horizontal one takes
    /// room of its own below the content, and the view is measured again when it changes.
    @State private var scrollerStyle = NSScroller.preferredScrollerStyle
    #endif

    public var body: some View {
        #if os(macOS)
        NestedScrollRepresentable(maxHeight: maxHeight, scrollerStyle: scrollerStyle, content: content)
            .onReceive(NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)) { _ in
                scrollerStyle = NSScroller.preferredScrollerStyle
            }
        #else
        if let maxHeight {
            ScrollView([.vertical, .horizontal]) { content }
                .scrollBounceBehavior(.basedOnSize, axes: [.vertical, .horizontal])
                .frame(maxHeight: maxHeight)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            ScrollView(.horizontal) { content }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        #endif
    }
}

#if os(macOS)
/// The content at its ideal size in a `NestedScrollView`, as wide as it is offered, and as high
/// as the content up to `maxHeight`, with the horizontal scroller below that where it takes
/// room of its own: a content that fits under the limit never scrolls up and down because the
/// scroller took some of its room.
private struct NestedScrollRepresentable<Content: View>: NSViewRepresentable {
    let maxHeight: CGFloat?
    let scrollerStyle: NSScroller.Style
    let content: Content

    func makeNSView(context: Context) -> NestedScrollView {
        let view = NestedScrollView(vertical: maxHeight != nil)
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: NestedScrollView, context: Context) {
        if view.scrollerStyle != scrollerStyle { view.scrollerStyle = scrollerStyle }
        // A limit that came or went since the view was made.
        view.vertical = maxHeight != nil
        view.show(AnyView(shown(context)))
    }

    /// The content laid out at its ideal size, at the top left of the document, with the
    /// environment it stands in: a hosting view of its own starts from none, and the message's
    /// font, line height, colours and text selection come through it.
    ///
    /// The document is as large as the content's ideal size (`idealSize`, measured with nothing
    /// proposed), but a hosting view proposes its own frame to what it hosts. A view whose size
    /// depends on the width it is offered is laid out differently at that width than at its
    /// ideal: a table's `Grid` shared the width among its columns otherwise, a long cell wrapped
    /// into more lines, the table grew taller than its document, and the hosting view, which
    /// centres what is larger than itself, cut it at the top and the bottom (SwiftUI's
    /// `ScrollView` offers its content no width). `fixedSize` lays it out with nothing
    /// proposed, as it was measured.
    private func shown(_ context: Context) -> some View {
        content
            .fixedSize()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(\.self, context.environment)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NestedScrollView, context: Context) -> CGSize? {
        let ideal = view.idealSize
        let width = proposal.width ?? ideal.width
        let shown = min(ideal.height, maxHeight ?? ideal.height)
        return CGSize(width: width, height: view.frameHeight(forContentHeight: shown, width: width))
    }
}

/// A scroll view inside a row of a conversation. Its content is a SwiftUI view at its ideal
/// size, measured and laid out alike (`NestedScrollRepresentable.shown`); it takes a scroll of the wheel or the trackpad only where it can move that way and
/// hands every other one to the view it stands in, up to the conversation (`ScrollTaker`).
final class NestedScrollView: NSScrollView {
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    private var taker = ScrollTaker()
    /// Whether it scrolls up and down too: it does while its content has a limit to its height.
    var vertical: Bool {
        didSet {
            guard vertical != oldValue else { return }
            hasVerticalScroller = vertical
            needsLayout = true
        }
    }

    /// The app's scroll gestures, counted from every scroll event before a view is given it
    /// (`ScrollTaker`): a view is given only the events that come while the pointer is over it.
    private static var gestures = ScrollGestures()
    /// Counts every scroll event of the app, installed with the first view and kept while the app runs.
    private static let counting: Any? = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
        let phase = phase(of: event)
        MainActor.assumeIsolated { gestures.saw(phase) }
        return event
    }

    init(vertical: Bool) {
        _ = Self.counting
        self.vertical = vertical
        super.init(frame: .zero)
        drawsBackground = false
        borderType = .noBorder
        hasHorizontalScroller = true
        hasVerticalScroller = vertical
        autohidesScrollers = true
        automaticallyAdjustsContentInsets = false
        // As SwiftUI's `.scrollBounceBehavior(.basedOnSize)`: no bounce along an axis the
        // content fits (`tile`).
        horizontalScrollElasticity = .none
        verticalScrollElasticity = .none
        host.sizingOptions = [.intrinsicContentSize]
        documentView = host
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a coder") }

    /// Shows `content`, laid out at its ideal size.
    func show(_ content: AnyView) {
        host.rootView = content
        fitDocument()
    }

    /// The content's ideal size.
    var idealSize: CGSize {
        let size = host.intrinsicContentSize
        return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
    }

    /// How high the view is for content of `contentHeight` shown `width` wide: with the
    /// horizontal scroller where it takes room of its own (the "always" setting of the Mac's
    /// scroll bars) and the content is wider than that.
    func frameHeight(forContentHeight contentHeight: CGFloat, width: CGFloat) -> CGFloat {
        // As AppKit, which shows the scroller for content any wider than what is in sight.
        let wider = idealSize.width > width
        let frame = NSScrollView.frameSize(
            forContentSize: CGSize(width: width, height: contentHeight),
            horizontalScrollerClass: wider ? NSScroller.self : nil,
            verticalScrollerClass: nil,
            borderType: .noBorder,
            controlSize: .regular,
            scrollerStyle: scrollerStyle
        )
        return frame.height
    }

    private func fitDocument() {
        let size = idealSize
        if host.frame.size != size { host.setFrameSize(size) }
    }

    override func tile() {
        fitDocument()
        super.tile()
        let visible = contentView.bounds.size
        horizontalScrollElasticity = host.frame.width > visible.width + 0.5 ? .allowed : .none
        verticalScrollElasticity = vertical && host.frame.height > visible.height + 0.5 ? .allowed : .none
    }

    /// Which way the content can still move, from the content's top left.
    private var room: ScrollTaker.Room {
        let visible = contentView.documentVisibleRect
        let bounds = host.bounds
        let fromTop = host.isFlipped ? visible.minY - bounds.minY : bounds.maxY - visible.maxY
        return ScrollTaker.Room(
            content: (width: Double(bounds.width), height: Double(bounds.height)),
            visible: (x: Double(visible.minX - bounds.minX), y: Double(fromTop), width: Double(visible.width), height: Double(visible.height)),
            vertical: vertical
        )
    }

    override func scrollWheel(with event: NSEvent) {
        let who = taker.taker(
            Self.phase(of: event),
            dx: Double(event.scrollingDeltaX),
            dy: Double(event.scrollingDeltaY),
            room: room,
            gestures: Self.gestures
        )
        switch who {
        case .inner: super.scrollWheel(with: event)
        case .outer: nextResponder?.scrollWheel(with: event)
        }
    }

    nonisolated private static func phase(of event: NSEvent) -> ScrollGestures.Phase {
        let momentum = event.momentumPhase
        if momentum.contains(.began) { return .momentumBegan }
        if momentum.contains(.ended) || momentum.contains(.cancelled) { return .momentumEnded }
        if !momentum.isEmpty { return .momentumChanged }
        let phase = event.phase
        if phase.contains(.mayBegin) { return .mayBegin }
        if phase.contains(.began) { return .began }
        if phase.contains(.ended) { return .ended }
        if phase.contains(.cancelled) { return .cancelled }
        if !phase.isEmpty { return .changed }
        return .wheel
    }
}
#endif
