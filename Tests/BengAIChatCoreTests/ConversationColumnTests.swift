import Testing
@testable import BengAIChatCore

@Suite("Where a conversation's rows stand and where it is scrolled to")
struct ConversationColumnTests {
    private let margins = ConversationColumn.Margins(top: 16, bottom: 16, spacing: 14)

    private func column(_ heights: [String: Double], ids: [String], width: Double = 400) -> ConversationColumn {
        var column = ConversationColumn(margins: margins)
        column.set(width: width)
        column.set(ids: ids) { heights[$0] ?? 50 }
        return column
    }

    @Test("places the rows one below another with the margins and the spacing")
    func places() {
        let column = column(["a": 100, "b": 40, "c": 60], ids: ["a", "b", "c"])
        #expect(column.tops == [16, 130, 184])
        #expect(column.contentHeight == 16 + 100 + 14 + 40 + 14 + 60 + 16)
    }

    @Test("an empty conversation is its margins")
    func empty() {
        let column = column([:], ids: [])
        #expect(column.contentHeight == 32)
        #expect(column.indices(from: 0, to: 1000).isEmpty)
    }

    @Test("other margins move the rows and keep the heights measured")
    func otherMargins() {
        var column = column(["a": 100, "b": 40], ids: ["a", "b"])
        column.measure("a", height: 30)
        column.set(margins: .init(top: 4, bottom: 8, spacing: 2))
        #expect(column.tops == [4, 36])
        #expect(column.contentHeight == 4 + 30 + 2 + 40 + 8)
        #expect(column.isMeasured("a"))
    }

    @Test("a measured height takes the place of the estimate and moves the rows below")
    func measures() {
        var column = column(["a": 100, "b": 40], ids: ["a", "b"])
        let first = column.measure("a", height: 30)
        #expect(first)
        #expect(column.tops == [16, 60])
        #expect(column.isMeasured("a"))
        let again = column.measure("a", height: 30.2)
        #expect(!again, "the same height changes nothing")
        let gone = column.measure("gone", height: 10)
        #expect(!gone, "a row that is not there is not measured")
    }

    @Test("a row kept keeps its measured height when the rows change; a new width forgets it")
    func keepsAndForgets() {
        var column = column(["a": 100, "b": 40], ids: ["a", "b"])
        column.measure("b", height: 70)
        column.set(ids: ["z", "a", "b"]) { _ in 50 }
        #expect(column.height(at: 2) == 70)
        #expect(column.height(at: 0) == 50)
        column.set(width: 300)
        #expect(!column.isMeasured("b"))
        #expect(column.height(at: 2) == 50)
    }

    @Test("lists the rows that are partly in a stretch")
    func inStretch() {
        let column = column(["a": 100, "b": 40, "c": 60], ids: ["a", "b", "c"])
        #expect(column.indices(from: 0, to: 20) == 0..<1)
        #expect(column.indices(from: 116, to: 131) == 1..<2, "the gap between two rows belongs to none")
        #expect(column.indices(from: 100, to: 200) == 0..<3)
        #expect(column.indices(from: 300, to: 400).isEmpty)
    }

    @Test("the end stands above what covers the bottom; a short conversation stays at the top")
    func end() {
        let tall = ConversationScroll(contentHeight: 2000, viewportHeight: 800, insetTop: 100, insetBottom: 250)
        #expect(tall.endOffset == 2000 + 250 - 800)
        let short = ConversationScroll(contentHeight: 300, viewportHeight: 800, insetTop: 100, insetBottom: 250)
        #expect(short.endOffset == -100)
        #expect(short.clamped(500) == -100)
    }

    @Test("past the end is less than zero from it, and near the end counts as at it")
    func fromEnd() {
        let scroll = ConversationScroll(contentHeight: 2000, viewportHeight: 800, insetTop: 100, insetBottom: 250)
        #expect(scroll.fromEnd(1450) == 0)
        #expect(scroll.fromEnd(1700) == -250)
        #expect(scroll.clamped(1700) == 1450)
        #expect(scroll.atEnd(1400))
        #expect(scroll.atEnd(1370), "80 from the end is still at it")
        #expect(!scroll.atEnd(1369))
        #expect(!scroll.atEnd(1300))
    }

    // The end is at 1450 in this scroll; within 80 of it counts as at it.
    private let resting = ConversationScroll(contentHeight: 2000, viewportHeight: 800, insetTop: 100, insetBottom: 250)

    @Test("a list let go a little above its end follows it and stays where the user left it")
    func letGoStays() {
        var following = ConversationFollowing()
        following.moved(to: 1410, in: resting, byUser: true, endAsked: false)
        following.letGo(at: 1410, in: resting, endAsked: false)
        #expect(following.follows)
        #expect(following.target(from: 1410, in: resting) == 1410, "letting go moves nothing")
        #expect(following.target(from: 1410, in: resting) == 1410, "nor does a layout that changed nothing")
        var bounced = following
        #expect(bounced.target(from: 1500, in: resting) == 1450, "a list resting past its end comes back to it")
    }

    @Test("a list let go near its end goes there once an item comes, and keeps to it")
    func itemComes() {
        var following = ConversationFollowing()
        following.letGo(at: 1410, in: resting, endAsked: false)
        var grown = resting
        grown.contentHeight += 120
        #expect(following.target(from: 1410, in: grown) == 1570)
        // Going back to the old end later is no resting place: the list keeps to its end.
        #expect(following.target(from: 1500, in: resting) == 1450)
        var covered = resting
        covered.insetBottom += 40
        var keyboard = ConversationFollowing()
        keyboard.letGo(at: 1410, in: resting, endAsked: false)
        #expect(keyboard.target(from: 1410, in: covered) == 1490, "what covers the bottom grew: the end moved too")
    }

    @Test("a message sent goes to the end, also while the user moves the list")
    func sending() {
        var following = ConversationFollowing()
        following.letGo(at: 1410, in: resting, endAsked: false)
        following.followEnd()
        #expect(following.target(from: 1410, in: resting) == 1450)

        var moving = ConversationFollowing()
        moving.moved(to: 900, in: resting, byUser: true, endAsked: false)
        #expect(!moving.follows)
        moving.followEnd()
        moving.moved(to: 800, in: resting, byUser: true, endAsked: true)
        #expect(moving.follows, "the user's moving after a send does not leave the end")
        moving.letGo(at: 800, in: resting, endAsked: true)
        #expect(moving.target(from: 800, in: resting) == 1450)
    }

    @Test("a list let go far from its end does not follow it; one that reaches the end by any road does")
    func farFromEnd() {
        var following = ConversationFollowing()
        following.moved(to: 1300, in: resting, byUser: true, endAsked: false)
        following.letGo(at: 1300, in: resting, endAsked: false)
        #expect(!following.follows)
        #expect(following.target(from: 1300, in: resting) == nil)
        var grown = resting
        grown.contentHeight += 120
        #expect(following.target(from: 1300, in: grown) == nil, "an item that comes moves nothing")
        following.moved(to: 1440, in: resting, byUser: false, endAsked: false)
        #expect(following.follows)
        #expect(following.target(from: 1440, in: resting) == 1450)
    }

    @Test("rows put in place above the rows read decide following by where they left the list")
    func held() {
        var following = ConversationFollowing()
        following.letGo(at: 1410, in: resting, endAsked: false)
        following.held(at: 1000, in: resting)
        #expect(!following.follows)
        following.held(at: 1420, in: resting)
        #expect(following.follows)
        #expect(following.target(from: 1420, in: resting) == 1420, "the row read stays where it was put")
        var grown = resting
        grown.contentHeight += 120
        #expect(following.target(from: 1420, in: grown) == 1570, "until the end moves")
    }

    @Test("the beginning is near while it is within one screen of what is in sight")
    func nearBeginning() {
        // 450 points are in sight between what covers the ends.
        let scroll = ConversationScroll(contentHeight: 3000, viewportHeight: 800, insetTop: 100, insetBottom: 250)
        #expect(scroll.nearBeginning(-100))
        #expect(scroll.nearBeginning(350))
        #expect(!scroll.nearBeginning(351))
        let short = ConversationScroll(contentHeight: 300, viewportHeight: 800, insetTop: 100, insetBottom: 250)
        #expect(short.nearBeginning(short.endOffset))
    }

    @Test("an anchor keeps the row in sight where it was when older rows come in above it")
    func anchorsOverOlderRows() throws {
        var column = column(["a": 100, "b": 40, "c": 60], ids: ["a", "b", "c"])
        // Scrolled so that the top of what is in sight is 10 below the top of "b".
        let anchor = try #require(ConversationAnchor(column: column, offset: 40, insetTop: 100))
        #expect(anchor.marks == [.init(id: "c", below: 44), .init(id: "b", below: -10)], "a row that begins in sight comes before one cut by the top")
        column.set(ids: ["x", "y", "a", "b", "c"]) { _ in 200 }
        let offset = try #require(anchor.offset(in: column, insetTop: 100))
        let c = try #require(column.index(of: "c"))
        #expect(column.tops[c] - (offset + 100) == 44)
    }

    @Test("a row cut by the top that comes out higher moves nothing in sight")
    func cutRowMeasured() throws {
        var column = column(["a": 100, "b": 40, "c": 60], ids: ["a", "b", "c"])
        // The top of what is in sight is 50 into "a".
        let anchor = try #require(ConversationAnchor(column: column, offset: 66, insetTop: 0))
        let before = column.tops[1] - 66
        column.measure("a", height: 360)
        let offset = try #require(anchor.offset(in: column, insetTop: 0))
        #expect(column.tops[1] - offset == before)
    }

    @Test("an anchor keeps its row still while a row above it is measured")
    func anchorsOverMeasuring() throws {
        var column = column(["a": 100, "b": 40], ids: ["a", "b"])
        let anchor = ConversationAnchor(marks: [.init(id: "b", below: 20)])
        column.measure("a", height: 400)
        let offset = try #require(anchor.offset(in: column, insetTop: 0))
        #expect(offset == column.tops[1] - 20)
        let other = self.column(["a": 1], ids: ["a"])
        #expect(anchor.offset(in: other, insetTop: 0) == nil, "a row that is gone keeps nothing")
    }

    @Test("a row that holds nothing in place is passed over for the next one")
    func passesOver() throws {
        let column = column(["older": 20, "a": 100, "b": 40], ids: ["older", "a", "b"])
        let anchor = try #require(ConversationAnchor(column: column, offset: -100, insetTop: 100) { $0 != "older" })
        #expect(anchor.marks == [.init(id: "a", below: 50), .init(id: "b", below: 164)])
    }

    @Test("an anchor whose first row went away keeps the next one where it was")
    func anchorsOnTheNext() throws {
        var column = column(["a1": 100, "e2": 40, "e3": 60], ids: ["a1", "e2", "e3"])
        let anchor = try #require(ConversationAnchor(column: column, offset: 0, insetTop: 0))
        #expect(anchor.marks.map(\.id) == ["a1", "e2", "e3"])
        // Older rows joined the group, which is now named by the first of them.
        column.set(ids: ["e0", "a0", "e2", "e3"]) { $0 == "a0" ? 300 : 50 }
        let offset = try #require(anchor.offset(in: column, insetTop: 0))
        let e2 = try #require(column.index(of: "e2"))
        #expect(column.tops[e2] - offset == 130)
    }

    @Test("an anchor keeps no more rows than it needs, however long the conversation")
    func keepsFew() throws {
        let ids = (0..<5000).map { "r\($0)" }
        let column = column([:], ids: ids)
        let anchor = try #require(ConversationAnchor(column: column, offset: 0, insetTop: 0))
        #expect(anchor.marks.count == ConversationAnchor.kept)
    }

    @Test("tells when rows came in above the rows read, and only then")
    func movedDown() throws {
        let holds: (String) -> Bool = { $0 != "older" }
        let before = column([:], ids: ["older", "e5", "e6", "e7"])
        // e6 begins in sight: the rows read are e6 and e7.
        let reading = try #require(ConversationAnchor(column: before, offset: 100, insetTop: 0, holds: holds))
        #expect(reading.marks.first?.id == "e6")
        #expect(reading.movedDown(from: before, to: column([:], ids: ["older", "e1", "e2", "e5", "e6", "e7"])), "a page of older items")
        #expect(reading.movedDown(from: before, to: column([:], ids: ["older", "e5", "a/1", "a/2", "e6", "e7"])), "a group opened above the row read")
        #expect(!reading.movedDown(from: before, to: column([:], ids: ["older", "e5", "e6", "a/1", "e7"])), "rows that came below the row read")
        #expect(!reading.movedDown(from: before, to: column([:], ids: ["older", "e5", "e6", "e7", "e8"])), "rows that came at the end")
        #expect(!reading.movedDown(from: before, to: column([:], ids: ["e5", "e6", "e7"])), "a row above that went away")
        #expect(reading.movedDown(from: before, to: column([:], ids: ["older", "e0", "e1", "e5", "e7"])), "a first row that is gone leaves the next to tell")
        #expect(!reading.movedDown(from: before, to: column([:], ids: ["x"])))
    }

    @Test("takes no row that begins below what is in sight: rows that come in below a tall row read move nothing")
    func tallRow() throws {
        // All that is in sight is the open group's last row, a tall one.
        let before = column(["a/2": 2000], ids: ["a/1", "a/2", "later-a", "e9"])
        let reading = try #require(ConversationAnchor(column: before, offset: 500, insetTop: 0, height: 800) { !$0.hasPrefix("later-") })
        #expect(reading.marks.map(\.id) == ["a/2"])
        // The group's next page comes in below it, above the next item.
        #expect(!reading.movedDown(from: before, to: column(["a/2": 2000], ids: ["a/1", "a/2", "a/3", "a/4", "later-a", "e9"])))
    }

    @Test("keeps what the user scrolled after the rows read were taken")
    func scrolled() throws {
        let before = column([:], ids: ["e5", "e6", "e7"])
        var reading = try #require(ConversationAnchor(column: before, offset: 100, insetTop: 0))
        let after = column([:], ids: ["e1", "e5", "e6", "e7"])
        let kept = try #require(reading.offset(in: after, insetTop: 0))
        #expect(kept == 164, "e1 and its spacing came in above")
        reading.scrolled(by: 30)
        #expect(reading.offset(in: after, insetTop: 0) == kept + 30)
    }

}
