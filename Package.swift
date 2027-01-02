// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "RitalAI",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "RitalAICore",
            targets: ["RitalAICore"]
        ),
        .executable(
            name: "RitalAI",
            targets: ["RitalAI"]
        )
    ],
    targets: [
        // Both are generated from crates/ritalai-core: run scripts/build_macos_core.sh first.
        .binaryTarget(
            name: "ritalai_coreFFI",
            path: "Frameworks/ritalai_coreFFI.xcframework"
        ),
        .target(
            name: "RitalAIRustCore",
            dependencies: ["ritalai_coreFFI"]
        ),
        .target(
            name: "RitalAICore",
            dependencies: ["RitalAIRustCore"],
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("Security")
            ]
        ),
        .executableTarget(
            name: "RitalAI",
            dependencies: ["RitalAICore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Vision"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Security"),
                .linkedFramework("CoreServices"),
                .linkedFramework("AVFoundation")
            ]
        ),
        .testTarget(
            name: "RitalAITests",
            dependencies: ["RitalAICore"]
        )
    ]
)
