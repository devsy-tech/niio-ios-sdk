// swift-tools-version:5.9
// The Niio chat SDK for iOS. Apps add it with Swift Package Manager:
// https://github.com/devsy-tech/niio-ios-sdk, from the version tag.
import PackageDescription

let package = Package(
    name: "NiioChat",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "NiioChat", targets: ["NiioChat"]),
    ],
    targets: [
        .target(name: "NiioChat", path: "Sources/NiioChat"),
        .testTarget(name: "NiioChatTests", dependencies: ["NiioChat"], path: "Tests/NiioChatTests"),
    ]
)
