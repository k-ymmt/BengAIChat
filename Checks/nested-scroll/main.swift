// Checks on this Mac that a scroll over a conversation's code blocks and tables reaches the
// conversation: `NestedScroll` is placed as the conversation's list on macOS places a row, an
// `NSHostingView` in the document of an AppKit `NSScrollView`, and as it stands elsewhere, in
// a SwiftUI `ScrollView`; scroll events made from `CGEvent`s are given to the window at a
// point over each, and what moved is measured. A message's tables are drawn by `MarkdownText`,
// and what they draw is checked to stand inside what `NestedScroll` measured for them. Run by
// `Checks/nested-scroll.sh`; it opens a window for a few seconds. Not a test of the suite: it
// needs the window server.
#if os(macOS)
import AppKit
import BengAIChat
import SwiftUI

var failures = 0

@MainActor func check(_ what: String, _ ok: Bool, _ detail: String) {
    print("\(ok ? "ok  " : "FAIL") \(what): \(detail)")
    if !ok { failures += 1 }
}

let longLine = String(repeating: "let value = compute(first, second) // ", count: 8)
let tallCode = (1...60).map { "line \($0)" }.joined(separator: "\n")
let filler = String(repeating: "A paragraph of the agent's message. ", count: 40)
/// Wide code a few points lower than its limit: where the Mac's scroll bars show always, the
/// horizontal one stands below it and takes none of its room.
let underLimitText = (1...8).map { "line \($0) " + String(repeating: "x", count: 120) }.joined(separator: "\n")
let underLimit: CGFloat = {
    let host = NSHostingView(rootView: Text(underLimitText).font(.system(size: 14, design: .monospaced)).padding(10))
    return host.fittingSize.height.rounded(.up) + 4
}()

struct TableContent: View {
    let columns: Int
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(0..<4, id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { column in
                        Text("cell \(row), \(column) words").padding(.horizontal, 10).padding(.vertical, 5)
                    }
                }
            }
        }
    }
}

/// Tables as an agent writes them: a small one, one with a cell long enough to wrap at the
/// limit of a cell's width, which a `Grid` laid out at another width than its ideal one wraps
/// otherwise (tables cut at the top and the bottom), and one wider than the message.
let markdownSmallTable = "| 名前 | 値 |\n|---|---|\n| a | 1 |"
let markdownTable = """
| 名前 | 値 | 説明 |
|---|---:|---|
| a | 1 | 短い |
| b | 22 | 少し長めの説明の文で、幅いっぱいまで書いてみるとどうなるかを見るための行です |
| c | 333 | **太字** と `code` |
"""
let markdownWideTable = "| " + (1...9).map { "列 \($0)" }.joined(separator: " | ") + " |\n|" + String(repeating: "---|", count: 9) + "\n| "
    + (1...9).map { "セル \($0) の少し長い中身、折り返すかどうか" }.joined(separator: " | ") + " |"

/// A style as an app gives one: a message's text larger than the body's, in taller lines.
let appStyle = ChatStyle(messageFont: .system(size: 15), messageTextSize: 15, messageLineHeight: 1.6, messageCodeFont: .system(size: 14, design: .monospaced))

/// The rows of the check, each an id and the view; the scrolling ones in `NestedScroll` as an app uses it.
let rows: [(String, AnyView)] = [
    ("paragraph", AnyView(Text(filler).fixedSize(horizontal: false, vertical: true))),
    ("code short", AnyView(NestedScroll(maxHeight: 360) { Text("let a = 1\nlet b = 2").font(.system(size: 14, design: .monospaced)).padding(10) })),
    ("code wide", AnyView(NestedScroll(maxHeight: 360) { Text(longLine).font(.system(size: 14, design: .monospaced)).padding(10) })),
    ("code tall", AnyView(NestedScroll(maxHeight: 200) { Text(tallCode).font(.system(size: 14, design: .monospaced)).padding(10) })),
    ("code under its limit", AnyView(NestedScroll(maxHeight: underLimit) { Text(underLimitText).font(.system(size: 14, design: .monospaced)).padding(10) })),
    ("table narrow", AnyView(NestedScroll { TableContent(columns: 2) })),
    ("table wide", AnyView(NestedScroll { TableContent(columns: 9) })),
    ("font", AnyView(NestedScroll { Text("environment") }.font(.system(size: 40)))),
    ("markdown table small", AnyView(MarkdownText(text: markdownSmallTable).chatStyle(appStyle))),
    ("markdown table", AnyView(MarkdownText(text: markdownTable).chatStyle(appStyle))),
    ("markdown table wide", AnyView(MarkdownText(text: markdownWideTable).chatStyle(appStyle))),
    ("markdown table, the system's style", AnyView(MarkdownText(text: markdownTable))),
    ("after", AnyView(Text(filler + filler).fixedSize(horizontal: false, vertical: true))),
]

final class Flipped: NSView { override var isFlipped: Bool { true } }

/// The outer list: it overrides `scrollWheel` as the conversation's list does, which also
/// keeps AppKit from tracking a gesture's events itself (responsive scrolling), which events
/// given with `sendEvent` would never reach.
final class Outer: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        super.scrollWheel(with: event)
    }
}

@MainActor func wheel(at point: NSPoint, dx: Int32 = 0, dy: Int32, phase: CGScrollPhase? = nil) -> NSEvent {
    let screenHeight = NSScreen.screens[0].frame.height
    let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0)!
    // CG's coordinates start at the top left of the main screen; the window stands at its bottom left.
    event.location = CGPoint(x: point.x, y: screenHeight - point.y)
    event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    if let phase { event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue)) }
    return NSEvent(cgEvent: event)!
}

/// Gives an event to the window as `NSApplication` gives a real one: its monitors first, of
/// which the nested scroll view's counts the app's gestures. An event made from a `CGEvent` is for
/// no window: `NSApplication.sendEvent` runs the monitors and drops it, and the window is
/// given it here.
@MainActor func deliver(_ event: NSEvent, to window: NSWindow) {
    NSApp.sendEvent(event)
    window.sendEvent(event)
}

@MainActor func settle() {
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
}

/// Whether the view is the scroll view `NestedScroll` draws with on macOS, which is no part of
/// what the library shows: told by its name.
@MainActor func isNested(_ view: NSView) -> Bool {
    view is NSScrollView && String(describing: type(of: view)) == "NestedScrollView"
}

/// Every nested scroll view under `view`.
@MainActor func nested(in view: NSView) -> [NSScrollView] {
    if isNested(view), let scroll = view as? NSScrollView { return [scroll] }
    return view.subviews.flatMap { nested(in: $0) }
}

/// The views a document holds (with the text selection on, each text of the content is one),
/// in the document's own coordinates.
@MainActor func drawn(in document: NSView) -> [NSRect] {
    var frames: [NSRect] = []
    var stack = document.subviews
    while let view = stack.popLast() {
        frames.append(view.convert(view.bounds, to: document))
        stack += view.subviews
    }
    return frames
}

@MainActor func inner(at point: NSPoint, in window: NSWindow) -> NSScrollView? {
    var view = window.contentView?.hitTest(point)
    while let current = view {
        if isNested(current) { return current as? NSScrollView }
        view = current.superview
    }
    return nil
}

/// Scrolls with `events` over the middle of the row's first line and says how far the outer list and the inner view moved.
@MainActor func scroll(_ events: [(dx: Int32, dy: Int32, phase: CGScrollPhase?)], over frame: NSRect, of document: NSView, outer: () -> CGFloat, window: NSWindow) -> (outer: CGFloat, inner: CGPoint, hit: Bool) {
    let point = document.convert(NSPoint(x: frame.minX + 60, y: frame.minY + 12), to: nil)
    let innerView = inner(at: point, in: window)
    let outerBefore = outer()
    let innerBefore = innerView?.contentView.bounds.origin ?? .zero
    for event in events {
        deliver(wheel(at: point, dx: event.dx, dy: event.dy, phase: event.phase), to: window)
        settle()
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    let innerAfter = innerView?.contentView.bounds.origin ?? .zero
    return (outer() - outerBefore, CGPoint(x: innerAfter.x - innerBefore.x, y: innerAfter.y - innerBefore.y), innerView != nil)
}

let down: [(dx: Int32, dy: Int32, phase: CGScrollPhase?)] = Array(repeating: (0, -10, nil), count: 5)
let gestureDown: [(dx: Int32, dy: Int32, phase: CGScrollPhase?)] = [(0, -10, .began)] + Array(repeating: (0, -10, .changed), count: 4) + [(0, 0, .ended)]
let gestureLeft: [(dx: Int32, dy: Int32, phase: CGScrollPhase?)] = [(-10, 0, .began)] + Array(repeating: (-10, 0, .changed), count: 4) + [(0, 0, .ended)]

@MainActor func run() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let frame = NSRect(x: 0, y: 0, width: 600, height: 500)
    let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.setFrameOrigin(.zero)

    // 1. As the conversation on macOS: an AppKit NSScrollView whose document holds a hosting view for each row.
    let outer = Outer(frame: frame)
    outer.hasVerticalScroller = true
    let document = Flipped()
    outer.documentView = document
    window.contentView = outer
    var y: CGFloat = 0
    var placed: [String: NSRect] = [:]
    for (id, view) in rows {
        let host = NSHostingView(rootView: AnyView(view.frame(width: 560, alignment: .leading).fixedSize(horizontal: false, vertical: true)))
        host.sizingOptions = [.intrinsicContentSize]
        let height = host.fittingSize.height
        host.frame = NSRect(x: 20, y: y, width: 560, height: height)
        document.addSubview(host)
        placed[id] = host.frame
        y += height + 20
    }
    document.frame = NSRect(x: 0, y: 0, width: 600, height: y)
    window.orderFrontRegardless()
    window.layoutIfNeeded()
    window.displayIfNeeded()

    func show(_ id: String) {
        let row = placed[id]!
        outer.contentView.scroll(to: NSPoint(x: 0, y: max(0, row.minY - 100)))
        outer.reflectScrolledClipView(outer.contentView)
        window.layoutIfNeeded()
        window.displayIfNeeded()
    }
    let offset = { outer.contentView.bounds.origin.y }

    show("paragraph")
    let baseline = scroll(gestureDown, over: placed["paragraph"]!, of: document, outer: offset, window: window)
    check("paragraph, trackpad down", baseline.outer > 20, "conversation moved \(baseline.outer)")
    print("     scroll bars: \(NSScroller.preferredScrollerStyle == .legacy ? "always shown" : "overlay")")
    for id in ["code short", "code wide", "code under its limit", "table narrow", "table wide", "markdown table", "markdown table wide"] {
        show(id)
        let wheelMoved = scroll(down, over: placed[id]!, of: document, outer: offset, window: window)
        check("\(id), wheel down", wheelMoved.hit && wheelMoved.outer > 20 && wheelMoved.inner == .zero, "conversation moved \(wheelMoved.outer), inner moved \(wheelMoved.inner), over the inner view: \(wheelMoved.hit)")
        show(id)
        let gestureMoved = scroll(gestureDown, over: placed[id]!, of: document, outer: offset, window: window)
        check("\(id), trackpad down", gestureMoved.outer > 20 && gestureMoved.inner == .zero, "conversation moved \(gestureMoved.outer), inner moved \(gestureMoved.inner)")
    }
    for id in ["code wide", "table wide", "markdown table wide"] {
        show(id)
        let moved = scroll(gestureLeft, over: placed[id]!, of: document, outer: offset, window: window)
        check("\(id), trackpad sideways", moved.outer == 0 && moved.inner.x > 20, "conversation moved \(moved.outer), inner moved \(moved.inner)")
    }
    for id in ["table narrow"] {
        show(id)
        let moved = scroll(gestureLeft, over: placed[id]!, of: document, outer: offset, window: window)
        check("\(id), trackpad sideways with no room", moved.inner == .zero, "conversation moved \(moved.outer), inner moved \(moved.inner)")
    }
    // A gesture the table took ends over something else (a Magic Mouse moves the pointer); a
    // later gesture that begins elsewhere and comes over the table is the conversation's.
    show("table wide")
    let tablePoint = document.convert(NSPoint(x: placed["table wide"]!.minX + 60, y: placed["table wide"]!.minY + 12), to: nil)
    let otherPoint = document.convert(NSPoint(x: placed["font"]!.minX + 60, y: placed["font"]!.minY + 12), to: nil)
    let table = inner(at: tablePoint, in: window)
    let other = inner(at: otherPoint, in: window)
    check("table wide and the row below, both in sight", table != nil && other != nil && other !== table, "")
    deliver(wheel(at: tablePoint, dx: -10, dy: 0, phase: .began), to: window); settle()
    deliver(wheel(at: tablePoint, dx: -10, dy: 0, phase: .changed), to: window); settle()
    deliver(wheel(at: otherPoint, dx: -10, dy: 0, phase: .changed), to: window); settle()
    deliver(wheel(at: otherPoint, dx: 0, dy: 0, phase: .ended), to: window); settle()
    let tableBefore = table?.contentView.bounds.origin ?? .zero
    let conversationBefore = offset()
    deliver(wheel(at: otherPoint, dx: 0, dy: -10, phase: .began), to: window); settle()
    for _ in 0..<4 { deliver(wheel(at: tablePoint, dx: -10, dy: -10, phase: .changed), to: window); settle() }
    deliver(wheel(at: tablePoint, dx: 0, dy: 0, phase: .ended), to: window); settle()
    let tableMoved = (table?.contentView.bounds.origin.x ?? 0) - tableBefore.x
    check("table wide, a later gesture after its end went elsewhere", offset() - conversationBefore > 20 && tableMoved == 0, "conversation moved \(offset() - conversationBefore), table moved \(tableMoved)")

    // A tall code block scrolls down to its end with the wheel, then the conversation does.
    show("code tall")
    let first = scroll(down, over: placed["code tall"]!, of: document, outer: offset, window: window)
    check("code tall, wheel down", first.outer == 0 && first.inner.y > 20, "conversation moved \(first.outer), inner moved \(first.inner)")
    let through = scroll(Array(repeating: (0, -100, nil), count: 30), over: placed["code tall"]!, of: document, outer: offset, window: window)
    check("code tall, wheel down past its end", through.outer > 20, "conversation moved \(through.outer), inner moved \(through.inner)")
    // What a table draws stands inside what was measured for it: nothing is cut at its edges.
    for id in ["markdown table small", "markdown table", "markdown table wide", "markdown table, the system's style"] {
        show(id)
        let row = placed[id]!
        let views = nested(in: document).filter { $0.convert($0.bounds, to: document).intersects(row) }
        guard let view = views.first, views.count == 1, let content = view.documentView else {
            check("\(id), drawn inside", false, "\(views.count) scroll views in the row")
            continue
        }
        let frames = drawn(in: content)
        let outside = frames.filter { !content.bounds.insetBy(dx: -0.5, dy: -0.5).contains($0) }
        check("\(id), drawn inside", !frames.isEmpty && outside.isEmpty, "\(frames.count) texts in \(content.bounds.size), outside: \(outside)")
        // As high as the table, not as high as a table laid out at another width.
        // And all of the document is in sight: a horizontal scroller that took room of its own
        // would cut the last row as surely.
        let visible = view.contentView.documentVisibleRect
        check("\(id), all in sight", visible.height >= content.bounds.height - 0.5, "\(visible.height) of \(content.bounds.height) in sight")
        check("\(id), as high as drawn", abs((frames.map(\.maxY).max() ?? 0) - content.bounds.height) < 16, "texts end at \(frames.map(\.maxY).max() ?? 0) of \(content.bounds.height)")
    }
    check("markdown table wide, wider than the message", (nested(in: document).first { $0.convert($0.bounds, to: document).intersects(placed["markdown table wide"]!) }?.documentView?.frame.width ?? 0) > 560, "")

    // The content takes the environment it stands in.
    let fontRow = placed["font"]!
    check("font, environment", fontRow.height > 40, "row height \(fontRow.height) for a 40pt text")
    check("code tall, limited", placed["code tall"]!.height <= 201, "row height \(placed["code tall"]!.height) for a limit of 200")
    check("code short, as high as its content", placed["code short"]!.height < 80, "row height \(placed["code short"]!.height)")

    // A code block whose text grows, as one in a message being written: the row is measured again at once.
    let growing = NSHostingView(rootView: AnyView(NestedScroll(maxHeight: 360) { Text("one line").padding(10) }.frame(width: 560)))
    growing.sizingOptions = [.intrinsicContentSize]
    let shortHeight = growing.fittingSize.height
    growing.rootView = AnyView(NestedScroll(maxHeight: 360) { Text((1...12).map { "line \($0)" }.joined(separator: "\n")).padding(10) }.frame(width: 560))
    let grownHeight = growing.fittingSize.height
    check("code growing, measured again", grownHeight > shortHeight + 100, "row height \(shortHeight) then \(grownHeight)")

    // 2. As it stands outside a conversation: inside a SwiftUI ScrollView.
    final class Offset { var y: CGFloat = 0 }
    let seen = Offset()
    let swiftUI = NSHostingView(rootView: AnyView(
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(filler)
                NestedScroll(maxHeight: 360) { Text(longLine).font(.system(size: 14, design: .monospaced)).padding(10) }
                NestedScroll { TableContent(columns: 9) }
                Text(filler + filler + filler)
            }
            .padding(20)
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in seen.y = y }
    ))
    swiftUI.frame = frame
    window.contentView = swiftUI
    window.layoutIfNeeded()
    window.displayIfNeeded()
    settle()
    // The code block stands below the first paragraph: find it by hit-testing down the window.
    var point: NSPoint?
    for row in stride(from: 480, to: 0, by: -4) {
        let candidate = NSPoint(x: 80, y: CGFloat(row))
        if inner(at: candidate, in: window) != nil { point = candidate; break }
    }
    if let point {
        let before = seen.y
        for _ in 0..<5 {
            deliver(wheel(at: point, dy: -10), to: window)
            settle()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        check("in a SwiftUI ScrollView, wheel down", seen.y - before > 20, "scroll view moved \(seen.y - before)")
    } else {
        check("in a SwiftUI ScrollView", false, "no nested scroll view found in sight")
    }

    print(failures == 0 ? "all passed" : "\(failures) failed")
    exit(failures == 0 ? 0 : 1)
}

MainActor.assumeIsolated { run() }
#else
print("The check of NestedScroll runs on macOS only.")
#endif
