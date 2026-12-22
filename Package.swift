// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Theia",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Theia", path: "Sources/Theia")
    ]
)
