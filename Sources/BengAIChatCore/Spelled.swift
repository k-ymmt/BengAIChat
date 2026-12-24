// A text as a key, for what is kept by the text it was made from (a message read as Markdown).

/// A text as a key: the same as another only byte for byte. A `String` as a key takes any
/// other spelling of its letters for itself (one code point, or a base and a combining mark),
/// so what was kept for one text would be handed out for another: a message read as Markdown,
/// with the links of the other spelling.
public struct Spelled: Hashable, Sendable {
    public let text: String

    public init(_ text: String) {
        self.text = text
    }

    public static func == (a: Spelled, b: Spelled) -> Bool {
        a.text.utf8.elementsEqual(b.text.utf8)
    }

    public func hash(into hasher: inout Hasher) {
        let hashed: Void? = text.utf8.withContiguousStorageIfAvailable { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
        if hashed == nil { for byte in text.utf8 { hasher.combine(byte) } }
    }
}
