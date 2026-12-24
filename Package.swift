// swift-tools-version: 6.2
import PackageDescription

// The parts of an AI chat's screen that know nothing of what they talk to: the conversation's
// list, an agent's message drawn as Markdown, the field a message is written in, and the
// candidates offered for a name typed after a slash.
//
// - BengAIChatCore: what knows no view (Foundation only): Markdown read into blocks, where a
//   conversation's rows stand and where it is scrolled to, who takes a scroll, the name being
//   typed after a slash. For the layer of an app that holds state, and tested on its own.
// - BengAIChat:     the views (SwiftUI over UIKit and AppKit), and the style an app gives them.
let package = Package(
    name: "BengAIChat",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "BengAIChat", targets: ["BengAIChat"]),
        .library(name: "BengAIChatCore", targets: ["BengAIChatCore"]),
    ],
    targets: [
        .target(name: "BengAIChatCore"),
        .target(name: "BengAIChat", dependencies: ["BengAIChatCore"]),
        .testTarget(name: "BengAIChatCoreTests", dependencies: ["BengAIChatCore"]),
        .testTarget(name: "BengAIChatTests", dependencies: ["BengAIChat", "BengAIChatCore"]),
        // The check of `NestedScroll` in a real window on a Mac (`Checks/nested-scroll.sh`). No
        // product: an app that uses the package builds none of it.
        .executableTarget(name: "nested-scroll-check", dependencies: ["BengAIChat"], path: "Checks/nested-scroll"),
    ],
    swiftLanguageModes: [.v6]
)
