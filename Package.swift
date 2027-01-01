// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MarkLeaf",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-cmark.git", .upToNextMinor(from: "0.9.0")),
    ],
    targets: [
        .target(
            name: "MarkdownCore",
            dependencies: [
                .product(name: "cmark-gfm", package: "swift-cmark"),
                .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
            ]
        ),
        .target(
            name: "MarkdownEditor",
            dependencies: ["MarkdownCore"],
            resources: [.copy("Web")]
        ),
        .executableTarget(
            name: "MarkLeaf",
            dependencies: ["MarkdownEditor"]
        ),
        .testTarget(name: "MarkdownCoreTests", dependencies: ["MarkdownCore"]),
        .testTarget(name: "MarkdownEditorTests", dependencies: ["MarkdownCore", "MarkdownEditor"]),
        .testTarget(name: "MarkLeafTests", dependencies: ["MarkdownEditor", "MarkLeaf"]),
    ]
)
