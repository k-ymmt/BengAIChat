// Code, or any text kept as it was written, on a raised ground: it scrolls sideways, and up
// and down past `maxHeight`, and hands a scroll it cannot take on to what it stands in
// (`NestedScroll`).
import SwiftUI

public struct CodeBlock: View {
    private let text: String
    private let maxHeight: CGFloat
    private let font: Font

    @Environment(\.chatStyle) private var style

    public init(text: String, maxHeight: CGFloat = 220, font: Font = .callout.monospaced()) {
        self.text = text
        self.maxHeight = maxHeight
        self.font = font
    }

    public var body: some View {
        NestedScroll(maxHeight: maxHeight) {
            Text(text)
                .font(font)
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(style.raised, in: RoundedRectangle(cornerRadius: 8))
    }
}
