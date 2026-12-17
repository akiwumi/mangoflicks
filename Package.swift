// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MangoFlicks",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MangoFlicks",
            path: "Sources/MangoFlicks"
        )
    ]
)
