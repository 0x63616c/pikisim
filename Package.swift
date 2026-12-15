// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "piki",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        .executable(name: "piki", targets: ["piki"]),
        .library(name: "PikiProtocol", targets: ["PikiProtocol"]),
        .library(name: "PikiRaster", targets: ["PikiRaster"]),
        .library(name: "PikiRuntime", targets: ["PikiRuntime"]),
        .library(name: "PikiSwiftUI", targets: ["PikiSwiftUI"]),
        .library(name: "PikiUIKit", targets: ["PikiUIKit"]),
        .library(name: "PikiSystemShims", targets: ["PikiSystemShims"]),
        .library(name: "PikiBuild", targets: ["PikiBuild"]),
        .library(name: "PikiViewer", targets: ["PikiViewer"]),
    ],
    targets: [
        // Shared wire types, Unix socket transport, and sim registry
        .target(
            name: "PikiProtocol",
            path: "Sources/PikiProtocol"
        ),

        // Zero-dependency C raster helpers (stb_truetype, stb_image, stb_image_write)
        .target(
            name: "CPikiRaster",
            path: "Sources/CPikiRaster",
            publicHeadersPath: "include"
        ),

        // Pure-Swift DisplayList -> Retina PNG rasterizer
        .target(
            name: "PikiRaster",
            dependencies: ["PikiProtocol", "CPikiRaster"],
            path: "Sources/PikiRaster"
        ),

        // In-process runtime: reconciler, @State store/snapshots, layout, control server
        .target(
            name: "PikiRuntime",
            dependencies: ["PikiProtocol", "PikiRaster"],
            path: "Sources/PikiRuntime"
        ),

        // Clean-room Apple frameworks (compiled with their real module names by PikiBuild for target apps)
        .target(
            name: "PikiCoreGraphics",
            dependencies: ["PikiProtocol"],
            path: "Sources/SDK/CoreGraphics"
        ),
        .target(
            name: "PikiUIKit",
            dependencies: ["PikiProtocol", "PikiRuntime", "PikiCoreGraphics"],
            path: "Sources/SDK/UIKit"
        ),
        .target(
            name: "PikiSwiftUI",
            dependencies: ["PikiProtocol", "PikiRuntime", "PikiCoreGraphics", "PikiUIKit"],
            path: "Sources/SDK/SwiftUI"
        ),
        .target(
            name: "PikiSystemShims",
            dependencies: ["PikiProtocol", "PikiRuntime", "PikiCoreGraphics", "PikiUIKit"],
            path: "Sources/SDK/SystemShims"
        ),

        // Project loader (.xcodeproj / .xcconfig / SPM), incremental compiler driver, compat analyzer
        .target(
            name: "PikiBuild",
            dependencies: ["PikiProtocol"],
            path: "Sources/PikiBuild"
        ),

        // Embedded shadcn-style multi-sim Web UI + HTTP/WebSocket hub
        .target(
            name: "PikiViewer",
            dependencies: ["PikiProtocol", "PikiRaster"],
            path: "Sources/PikiViewer",
            resources: [.copy("Resources")]
        ),

        // CLI executable
        .executableTarget(
            name: "piki",
            dependencies: ["PikiProtocol", "PikiBuild", "PikiRaster", "PikiViewer"],
            path: "Sources/piki"
        ),

        // Tier 1-4 Tests
        .testTarget(
            name: "PikiLayoutTests",
            dependencies: ["PikiProtocol", "PikiRuntime", "PikiSwiftUI"],
            path: "Tests/PikiLayoutTests"
        ),
        .testTarget(
            name: "PikiRuntimeTests",
            dependencies: ["PikiProtocol", "PikiRuntime", "PikiSwiftUI", "PikiUIKit", "PikiSystemShims"],
            path: "Tests/PikiRuntimeTests"
        ),
        .testTarget(
            name: "PikiRasterTests",
            dependencies: ["PikiProtocol", "PikiRaster", "PikiViewer"],
            path: "Tests/PikiRasterTests"
        ),
        .testTarget(
            name: "PikiBuildTests",
            dependencies: ["PikiProtocol", "PikiBuild"],
            path: "Tests/PikiBuildTests"
        ),
        .testTarget(
            name: "PikiE2ETests",
            dependencies: ["PikiProtocol", "PikiBuild", "PikiRaster"],
            path: "Tests/PikiE2ETests"
        ),
    ]
)
