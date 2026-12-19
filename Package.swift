// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacFileExplorer",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "MacFileExplorer",
            targets: ["MacFileExplorer"]
        ),
    ],
    targets: [
        .target(
            name: "MacFileExplorer",
            dependencies: [],
            path: "MacFileExplorer",
            exclude: [
                "Sources/App/AppDelegate.swift",
                "Supporting Files",
                "Resources/Assets.xcassets",
                "Resources/MainMenu.xib",
            ],
            sources: ["Sources"],
            resources: [
                .process("Resources/en.lproj"),
                .copy("Resources/default-terminal.zshrc"),
                .copy("Resources/Help"),
            ]
        ),
        .testTarget(
            name: "MacFileExplorerTests",
            dependencies: ["MacFileExplorer"],
            path: "MacFileExplorerTests",
            exclude: [
                "Info.plist",
                "README.md",
            ]
        ),
    ]
)
