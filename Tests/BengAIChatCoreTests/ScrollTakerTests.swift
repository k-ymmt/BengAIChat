import Testing
@testable import BengAIChatCore

@Suite("Who takes a scroll over a view that scrolls inside the conversation")
struct ScrollTakerTests {
    /// A table wider than the message, scrolled to its left edge: it can move only to the right.
    private let wide = ScrollTaker.Room(up: false, down: false, left: false, right: true)
    /// A code block taller than its limit, scrolled to its top: it can move only down.
    private let tall = ScrollTaker.Room(up: false, down: true, left: false, right: false)
    private let none = ScrollTaker.Room(up: false, down: false, left: false, right: false)

    /// The app's gestures, and the events of them given to views: each event is counted
    /// first, as the app's monitor counts it, then given to the view the pointer is over.
    private struct App {
        var gestures = ScrollGestures()

        /// An event the pointer gives to `view`.
        mutating func give(_ phase: ScrollGestures.Phase, dx: Double = 0, dy: Double = 0, room: ScrollTaker.Room, to view: inout ScrollTaker) -> ScrollTaker.Taker {
            gestures.saw(phase)
            return view.taker(phase, dx: dx, dy: dy, room: room, gestures: gestures)
        }

        /// An event that goes elsewhere: over the conversation itself, or another view.
        mutating func elsewhere(_ phase: ScrollGestures.Phase) {
            gestures.saw(phase)
        }
    }

    @Test("a wheel's scroll up or down over a table that only scrolls sideways is the conversation's")
    func wheelOverTable() {
        var app = App()
        var table = ScrollTaker()
        #expect(app.give(.wheel, dy: -3, room: wide, to: &table) == .outer)
        #expect(app.give(.wheel, dy: 3, room: wide, to: &table) == .outer)
    }

    @Test("a sideways scroll is the inner view's while it can move that way, the conversation's at its edge")
    func sideways() {
        var app = App()
        var table = ScrollTaker()
        #expect(app.give(.wheel, dx: -3, room: wide, to: &table) == .inner)
        #expect(app.give(.wheel, dx: 3, room: wide, to: &table) == .outer)
    }

    @Test("a wheel scrolls a tall code block down to its end, then the conversation")
    func wheelThroughCode() {
        var app = App()
        var code = ScrollTaker()
        #expect(app.give(.wheel, dy: -3, room: tall, to: &code) == .inner)
        let atEnd = ScrollTaker.Room(up: true, down: false, left: false, right: false)
        #expect(app.give(.wheel, dy: -3, room: atEnd, to: &code) == .outer)
        #expect(app.give(.wheel, dy: 3, room: atEnd, to: &code) == .inner)
    }

    @Test("an event that scrolls nowhere is the conversation's, and as much along both axes is decided along the vertical")
    func still() {
        var app = App()
        var table = ScrollTaker()
        #expect(app.give(.wheel, room: wide, to: &table) == .outer)
        #expect(app.give(.wheel, dx: -3, dy: -3, room: wide, to: &table) == .outer)
    }

    @Test("a scroll goes mostly along one axis: that axis decides")
    func dominantAxis() {
        var app = App()
        var table = ScrollTaker()
        #expect(app.give(.wheel, dx: -2, dy: 5, room: wide, to: &table) == .outer)
        #expect(app.give(.wheel, dx: -5, dy: 2, room: wide, to: &table) == .inner)
    }

    @Test("a trackpad gesture is decided at its beginning and keeps its taker to its end and through its momentum")
    func gestureKeepsItsTaker() {
        var app = App()
        var table = ScrollTaker()
        #expect(app.give(.mayBegin, room: wide, to: &table) == .outer)
        #expect(app.give(.began, dx: -4, dy: 1, room: wide, to: &table) == .inner)
        // Drifting toward the vertical, or reaching the edge, does not change hands.
        #expect(app.give(.changed, dy: -6, room: wide, to: &table) == .inner)
        #expect(app.give(.changed, dx: -4, room: none, to: &table) == .inner)
        #expect(app.give(.ended, room: none, to: &table) == .inner)
        #expect(app.give(.momentumBegan, dx: -3, room: none, to: &table) == .inner)
        #expect(app.give(.momentumChanged, dx: -2, room: none, to: &table) == .inner)
        #expect(app.give(.momentumEnded, room: none, to: &table) == .inner)
    }

    @Test("a vertical gesture over a table is the conversation's, momentum and all")
    func verticalGesture() {
        var app = App()
        var table = ScrollTaker()
        #expect(app.give(.mayBegin, room: wide, to: &table) == .outer)
        #expect(app.give(.began, dy: -4, room: wide, to: &table) == .outer)
        #expect(app.give(.changed, dx: -8, room: wide, to: &table) == .outer)
        #expect(app.give(.ended, room: wide, to: &table) == .outer)
        #expect(app.give(.momentumBegan, dy: -3, room: wide, to: &table) == .outer)
        #expect(app.give(.momentumChanged, dx: -3, room: wide, to: &table) == .outer)
    }

    @Test("a gesture whose beginning the view never saw is the conversation's, whatever the view took before")
    func unseenGesture() {
        var app = App()
        var table = ScrollTaker()
        // The view took a sideways gesture once.
        _ = app.give(.began, dx: -4, room: wide, to: &table)
        _ = app.give(.ended, room: wide, to: &table)
        // Later a gesture begins over the conversation and scrolls the view under the pointer.
        app.elsewhere(.began)
        #expect(app.give(.changed, dx: -4, dy: -1, room: wide, to: &table) == .outer)
        #expect(app.give(.ended, room: wide, to: &table) == .outer)
        #expect(app.give(.momentumBegan, dx: -3, room: wide, to: &table) == .outer)
        #expect(app.give(.momentumChanged, dx: -3, room: wide, to: &table) == .outer)
    }

    @Test("a gesture the view took whose end went elsewhere does not hold the view's next gestures")
    func endMissed() {
        var app = App()
        var code = ScrollTaker()
        // A Magic Mouse's gesture begins over the code block and ends over the conversation.
        _ = app.give(.began, dy: -4, room: tall, to: &code)
        app.elsewhere(.changed)
        app.elsewhere(.ended)
        // Another begins over the conversation and the pointer comes over the code block.
        app.elsewhere(.began)
        #expect(app.give(.changed, dy: -4, room: tall, to: &code) == .outer)
        #expect(app.give(.ended, room: tall, to: &code) == .outer)
    }

    @Test("momentum of a gesture that began elsewhere is the conversation's, however soon it follows the view's own gesture")
    func otherMomentum() {
        var app = App()
        var table = ScrollTaker()
        _ = app.give(.began, dx: -4, room: wide, to: &table)
        _ = app.give(.ended, room: wide, to: &table)
        app.elsewhere(.began)
        #expect(app.give(.ended, room: wide, to: &table) == .outer)
        #expect(app.give(.momentumBegan, dy: -3, room: wide, to: &table) == .outer)
    }

    @Test("touching the trackpad stops the inner view's momentum, else the conversation's, and lifting goes to the same")
    func touching() {
        var app = App()
        var table = ScrollTaker()
        _ = app.give(.began, dx: -4, room: wide, to: &table)
        _ = app.give(.ended, room: wide, to: &table)
        _ = app.give(.momentumBegan, dx: -3, room: wide, to: &table)
        #expect(app.give(.mayBegin, room: wide, to: &table) == .inner)
        #expect(app.give(.cancelled, room: wide, to: &table) == .inner)
        // Its momentum ended; touching again stops the conversation's.
        _ = app.give(.momentumEnded, room: wide, to: &table)
        #expect(app.give(.mayBegin, room: wide, to: &table) == .outer)
        #expect(app.give(.cancelled, room: wide, to: &table) == .outer)
    }

    @Test("a gesture cut short ends where it began")
    func cutShort() {
        var app = App()
        var table = ScrollTaker()
        #expect(app.give(.mayBegin, room: wide, to: &table) == .outer)
        #expect(app.give(.began, dx: -4, room: wide, to: &table) == .inner)
        #expect(app.give(.cancelled, room: wide, to: &table) == .inner)
    }

    @Test("fingers that touch and lift without scrolling end where they touched, whatever the view took before")
    func touchOnly() {
        var app = App()
        var table = ScrollTaker()
        _ = app.give(.began, dx: -4, room: wide, to: &table)
        _ = app.give(.ended, room: wide, to: &table)
        _ = app.give(.momentumBegan, dx: -3, room: wide, to: &table)
        _ = app.give(.momentumEnded, room: wide, to: &table)
        #expect(app.give(.mayBegin, room: wide, to: &table) == .outer)
        #expect(app.give(.ended, room: wide, to: &table) == .outer)
        #expect(app.give(.mayBegin, room: wide, to: &table) == .outer)
        #expect(app.give(.cancelled, room: wide, to: &table) == .outer)
    }

    @Test("momentum that does not follow the end of a gesture the app saw is the conversation's")
    func foreignMomentum() {
        var app = App()
        var table = ScrollTaker()
        _ = app.give(.began, dx: -4, room: wide, to: &table)
        _ = app.give(.ended, room: wide, to: &table)
        _ = app.give(.momentumBegan, dx: -3, room: wide, to: &table)
        _ = app.give(.momentumEnded, room: wide, to: &table)
        // A flick that began outside the app coasts over the table.
        #expect(app.give(.momentumBegan, dy: -3, room: wide, to: &table) == .outer)
        #expect(app.give(.momentumChanged, dy: -3, room: wide, to: &table) == .outer)
        #expect(app.give(.momentumEnded, room: wide, to: &table) == .outer)
    }

    @Test("a gesture that begins with no movement is the conversation's")
    func stillBeginning() {
        var app = App()
        var table = ScrollTaker()
        #expect(app.give(.began, room: wide, to: &table) == .outer)
        #expect(app.give(.changed, dx: -5, room: wide, to: &table) == .outer)
    }

    @Test("room is measured from the content's top left along the axes the view scrolls along, less than half a point being none")
    func room() {
        let room = ScrollTaker.Room(content: (width: 800, height: 100), visible: (x: 0, y: 0, width: 500, height: 100.3), vertical: true)
        #expect(room == ScrollTaker.Room(up: false, down: false, left: false, right: true))
        let scrolled = ScrollTaker.Room(content: (width: 800, height: 900), visible: (x: 300, y: 400, width: 500, height: 360), vertical: true)
        #expect(scrolled == ScrollTaker.Room(up: true, down: true, left: true, right: false))
        // A view that only scrolls sideways has no room up or down, even where less of its
        // content is in sight than it holds (a scroller taking room it was not measured with).
        let sideways = ScrollTaker.Room(content: (width: 800, height: 100), visible: (x: 0, y: 0, width: 500, height: 83), vertical: false)
        #expect(sideways == ScrollTaker.Room(up: false, down: false, left: false, right: true))
    }
}
