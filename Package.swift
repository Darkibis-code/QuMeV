// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "QuMeV",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "QuMeV",
            path: "Sources/QuMeV",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "QuMeVTests",
            dependencies: ["QuMeV"],
            path: "Tests/QuMeVTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
