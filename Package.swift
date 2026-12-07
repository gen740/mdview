// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "mdview",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-cmark.git",
                 revision: "437611671145d47e6d9679761b8a5987766f4ae5"),
    ],
    targets: [
        .executableTarget(name: "mdview", dependencies: [
            .product(name: "cmark-gfm", package: "swift-cmark"),
            .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
        ]),
        .testTarget(name: "MDViewTests", dependencies: ["mdview"]),
    ]
)
