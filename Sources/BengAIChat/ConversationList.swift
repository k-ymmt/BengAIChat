// A conversation as a list of rows that UIKit (iOS, `ConversationCollection.swift`) or AppKit
// (macOS, `ConversationDocument.swift`) lays out and scrolls, each row drawn by SwiftUI.
//
// SwiftUI's `ScrollView` with a `LazyVStack` puts a conversation opened with its rows already
// there at an end worked out from the estimated heights of rows not yet drawn; those heights,
// and the height of what floats over its end, come in over several layouts, and the
// conversation can be left standing past its end, with nothing in sight until the user moves
// it. The lists here keep to the end themselves after every layout of theirs, from heights
// they measured (`ConversationColumn` in BengAIChatCore), so no layout leaves the conversation
// anywhere else.
import BengAIChatCore
import SwiftUI

/// One row of a conversation as the list draws it: a message, a mark between messages, a
/// part of something that opens. What a row is and how it looks is the app's; the list needs
/// only this of it. A row whose value changed is drawn again and measured again.
///
/// A row is a value: the list keeps the rows it was given and compares the next ones with
/// them, so a type whose instances change in place (a class) would always be found the same.
/// What a row draws beyond its value (a model it reads) must tell SwiftUI of its changes
/// itself, as an observable object does: on iOS a row is asked for again only when its value
/// or the style changed.
public protocol ConversationRowValue: Equatable, Identifiable, SendableMetatype where ID == String {
    /// Whether the row, while in sight, keeps the conversation still around it: rows that come
    /// in above it leave it where it is. A message does. What stands above the messages (the
    /// sign that older ones are being read) does not: kept in place, it would bring the page of
    /// older messages into sight in the place of the message the user was reading. Nor does
    /// what marks the end of a part still to be read: the next part comes in above it.
    var keepsPlace: Bool { get }

    /// What the list tells the app once this row comes within one screen of sight
    /// (`ConversationList.onNear`), once for each change of the rows: the mark at the end of
    /// what was read of something longer, which reads the next part. Nil for a row that marks
    /// nothing.
    var nearMark: String? { get }

    /// What the row is taken to take before it is drawn, at a width.
    func estimatedHeight(width: Double) -> Double
}

extension ConversationRowValue {
    public var keepsPlace: Bool { true }
    public var nearMark: String? { nil }

    /// About fifteen points to a character and 27 points to a line, for a row that is `characters` of text.
    public static func estimatedHeight(characters: Int, width: Double) -> Double {
        let perLine = max(10, width / 15)
        return (Double(characters) / perLine).rounded(.up) * 27 + 8
    }
}

/// A conversation's rows in the platform's list, under what floats over it: the list takes
/// the whole place, and is told what covers its ends (the bars above, the field and whatever
/// else stands below, the keyboard) by the safe area, so that the conversation scrolls
/// beneath them. Put what floats over it into the safe area (`safeAreaInset`, `safeAreaBar`).
///
/// It opens at its end and keeps to it as the conversation grows, until the user scrolls away
/// from the end; from then on it keeps the row the user was reading where it is, whatever
/// comes in above or is measured anew.
///
/// A row is drawn outside this view's own hierarchy: of the environment it is handed the
/// chat's style alone. Hand a row whatever else it reads of the environment in `row`.
public struct ConversationList<Row: ConversationRowValue, RowView: View>: View {
    private let rows: [Row]
    private let sends: Int
    private let onNearBeginning: (() -> Void)?
    private let onNear: (String) -> Void
    private let row: (Row) -> RowView

    @Environment(\.chatStyle) private var style

    /// - Parameters:
    ///   - rows: The rows, top to bottom, each with an id of its own.
    ///   - sends: Counts the messages sent from here. Each one brings the conversation back to its end.
    ///   - onNearBeginning: The beginning of the conversation is within one screen of sight:
    ///     the time to read older messages. Nil while there are none to read, they are being
    ///     read, or the failure to read them is shown.
    ///   - onNear: A row with a `nearMark` is within one screen of sight.
    ///   - row: What a row draws.
    public init(
        rows: [Row],
        sends: Int = 0,
        onNearBeginning: (() -> Void)? = nil,
        onNear: @escaping (String) -> Void = { _ in },
        @ViewBuilder row: @escaping (Row) -> RowView
    ) {
        self.rows = rows
        self.sends = sends
        self.onNearBeginning = onNearBeginning
        self.onNear = onNear
        self.row = row
    }

    public var body: some View {
        GeometryReader { proxy in
            Platform(rows: rows.map(ListedRow.init), insets: proxy.safeAreaInsets, style: style, sends: sends, onNearBeginning: onNearBeginning, onNear: onNear) { listed in
                // `.id` keeps a row's own state (what it opened inside) from going to another
                // row that comes to be drawn in the same place.
                AnyView(
                    self.row(listed.value as! Row)
                        .id(listed.id)
                        .environment(\.chatStyle, style)
                )
            }
            // The reader stands inside what covers the ends, and so knows it; the list
            // itself goes on under it.
            .ignoresSafeArea()
        }
    }

    #if os(iOS)
    private typealias Platform = ConversationCollection
    #else
    private typealias Platform = ConversationDocument
    #endif
}

/// A row as the platform's lists hold it, whatever the app's own type of row is: the lists
/// are classes of UIKit and AppKit, and know no type of an app's.
struct ListedRow: Equatable, Identifiable {
    let id: String
    let keepsPlace: Bool
    let nearMark: String?
    let value: any ConversationRowValue

    init(_ value: some ConversationRowValue) {
        id = value.id
        keepsPlace = value.keepsPlace
        nearMark = value.nearMark
        self.value = value
    }

    func estimatedHeight(width: Double) -> Double {
        value.estimatedHeight(width: width)
    }

    static func == (lhs: ListedRow, rhs: ListedRow) -> Bool {
        lhs.value.same(as: rhs.value)
    }
}

extension ConversationRowValue {
    fileprivate func same(as other: any ConversationRowValue) -> Bool {
        (other as? Self) == self
    }
}

extension ConversationMetrics {
    var margins: ConversationColumn.Margins {
        .init(top: Double(top), bottom: Double(bottom), spacing: Double(spacing))
    }
}
