// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KansoApp",
    platforms: [.iOS(.v18), .macOS(.v15)],
    targets: [
        .executableTarget(
            name: "KansoApp",
            path: "Sources"
        ),
    ]
)
