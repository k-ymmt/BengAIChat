// Who takes a scroll of the Mac's wheel or trackpad over a view that scrolls inside a row of a
// conversation (a code block, a table): that view, or the conversation around it. It knows no
// view: `NestedScrollView` in BengAIChat hands it each scroll event's phase and deltas and the room the
// view has, and passes the event where it says.
//
// AppKit gives a scroll event to the view under the pointer, and a scroll view takes every
// one it is given, whichever way it goes and whether or not it can move that way: SwiftUI's
// `ScrollView` on macOS passes nothing on to an AppKit scroll view around it either. So a view
// that scrolls inside the conversation kept the conversation from scrolling while the pointer
// was over it. Here the inner view takes a scroll only where it can move that way, as a
// browser hands a scroll on to the page, and the conversation takes every other one.
//
// A trackpad's scroll is a gesture: its events carry phases, and after the fingers lift the
// scroll goes on as momentum events. Who takes a gesture is decided once, at its beginning,
// and stays for the whole of it and of its momentum, so that a gesture a little off its axis
// does not change hands halfway. A view is given only the events that come while the pointer
// is over it, and the pointer moves during a gesture (content scrolling under it, a Magic
// Mouse): so the gestures are counted by one `ScrollGestures` that sees every scroll event of
// the app, and a view takes the events of the gesture it took at its beginning and of no
// other: its end, however it ends, and its momentum, which is a gesture's only when it comes
// right after that gesture's end. The end of fingers that touched and never scrolled goes
// where their touch went. A mouse's wheel has no gesture: each of its events is decided by
// itself.

/// The gestures of the app, counted from every scroll event, whichever view it goes to.
public struct ScrollGestures: Equatable, Sendable {
    /// Where a scroll event stands in its gesture.
    public enum Phase: Equatable, Sendable {
        /// A mouse's wheel, or any scroll that has no gesture.
        case wheel
        /// Fingers touched the trackpad: a gesture may begin, and momentum under way stops.
        case mayBegin
        case began
        case changed
        case ended
        /// Fingers lifted without scrolling, or a gesture was cut short.
        case cancelled
        /// The scroll goes on after the fingers lifted.
        case momentumBegan
        case momentumChanged
        case momentumEnded
    }

    /// The gesture under way or ended last, counted from one at each `began`.
    public private(set) var current = 0
    /// The touches of the trackpad, counted at each `mayBegin`.
    public private(set) var touches = 0
    /// What the events of a phase that ends something (`changed`, `ended`, `cancelled`) are
    /// of: the gesture that began last, or fingers that touched since and have not scrolled.
    public private(set) var latest: Latest = .touch
    /// The gesture whose momentum is under way or ended last; nil when the last momentum did
    /// not follow the end of a gesture the app saw (a gesture that began outside the app).
    public private(set) var momentumOf: Int?
    /// A momentum is under way.
    public private(set) var coasting = false
    /// The last event counted ended the current gesture: a momentum that comes next is its.
    private var justEnded = false

    public enum Latest: Equatable, Sendable {
        case touch
        case gesture
    }

    public init() {}

    /// Counts an event, before any view is given it.
    public mutating func saw(_ phase: Phase) {
        let ended = justEnded
        justEnded = false
        switch phase {
        case .mayBegin:
            touches += 1
            latest = .touch
        case .began:
            current += 1
            latest = .gesture
            coasting = false
        case .ended:
            justEnded = latest == .gesture
        case .momentumBegan:
            momentumOf = ended ? current : nil
            coasting = true
        case .momentumEnded:
            coasting = false
        case .wheel, .changed, .cancelled, .momentumChanged:
            break
        }
    }
}

/// Decides, event by event, whether one view that scrolls inside the conversation takes a
/// scroll or hands it on to the conversation.
public struct ScrollTaker: Equatable, Sendable {
    /// Which way the view can still move what it shows: toward its top, bottom, left or right.
    public struct Room: Equatable, Sendable {
        public var up: Bool
        public var down: Bool
        public var left: Bool
        public var right: Bool

        public init(up: Bool, down: Bool, left: Bool, right: Bool) {
            self.up = up
            self.down = down
            self.left = left
            self.right = right
        }

        /// The room of a view whose content of `content` is shown in `visible`, measured from
        /// the content's top left, along the axes it scrolls along. Less than half a point is
        /// no room.
        public init(content: (width: Double, height: Double), visible: (x: Double, y: Double, width: Double, height: Double), vertical: Bool) {
            up = vertical && visible.y > 0.5
            down = vertical && visible.y + visible.height < content.height - 0.5
            left = visible.x > 0.5
            right = visible.x + visible.width < content.width - 0.5
        }
    }

    public enum Taker: Equatable, Sendable {
        /// The view the pointer is over.
        case inner
        /// The conversation around it.
        case outer
    }

    /// The gesture this view took, by its count in `ScrollGestures`.
    private var taken: Int?
    /// The touch this view took to stop its momentum, by its count in `ScrollGestures`.
    private var touched: Int?

    public init() {}

    /// Who takes an event, once `gestures` has counted it. `dx` and `dy` are the event's
    /// scrolling deltas as AppKit gives them: positive brings the content's left or top edge
    /// toward sight, which needs room toward the left or the top. Every event of a gesture, its
    /// end and its momentum go where its beginning went, and the end of a touch where the touch went.
    public mutating func taker(_ phase: ScrollGestures.Phase, dx: Double, dy: Double, room: Room, gestures: ScrollGestures) -> Taker {
        switch phase {
        case .wheel:
            return Self.decide(dx: dx, dy: dy, room: room)
        case .mayBegin:
            // Touching stops the momentum under way: this view's if it has one, else the
            // conversation's, which may be scrolling under the pointer.
            let own = gestures.coasting && gestures.momentumOf == gestures.current && taken == gestures.current
            touched = own ? gestures.touches : nil
            return own ? .inner : .outer
        case .began:
            let taker = Self.decide(dx: dx, dy: dy, room: room)
            taken = taker == .inner ? gestures.current : nil
            return taker
        case .changed, .ended, .cancelled:
            switch gestures.latest {
            case .gesture: return taken == gestures.current ? .inner : .outer
            case .touch: return touched == gestures.touches ? .inner : .outer
            }
        case .momentumBegan, .momentumChanged, .momentumEnded:
            return gestures.momentumOf == gestures.current && taken == gestures.current ? .inner : .outer
        }
    }

    /// The inner view takes a scroll that goes mostly along an axis it can still move along,
    /// that way; the conversation takes every other. A scroll that goes nowhere, or as much
    /// along both axes, is decided along the vertical one.
    static func decide(dx: Double, dy: Double, room: Room) -> Taker {
        if dx == 0, dy == 0 { return .outer }
        if abs(dx) > abs(dy) {
            return (dx > 0 ? room.left : room.right) ? .inner : .outer
        }
        return (dy > 0 ? room.up : room.down) ? .inner : .outer
    }
}
