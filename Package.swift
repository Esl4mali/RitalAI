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
        .target(
            name: "RitalAICore",
            dependencies: [],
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
                .linkedFramework("Translation"),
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
