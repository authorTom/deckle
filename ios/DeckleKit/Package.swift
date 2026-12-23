// swift-tools-version: 5.9
import PackageDescription

// Everything in the iOS app that isn't a screen: the server client, the offline
// store and its sync, and the file formats Deckle shares with the web app.
// Foundation only, so it builds and tests on Linux as well as in Xcode.
let package = Package(
    name: "DeckleKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "DeckleKit", targets: ["DeckleKit"])],
    targets: [
        .target(name: "DeckleKit"),
        .testTarget(name: "DeckleKitTests", dependencies: ["DeckleKit"], resources: [.copy("Fixtures")]),
    ]
)
