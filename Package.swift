// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AuraAI",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "AuraAICore",
            targets: ["AuraAICore"]
        ),
        .executable(
            name: "AuraAI",
            targets: ["AuraAI"]
        )
    ],
    targets: [
        .target(
            name: "AuraAICore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("Security")
            ]
        ),
        .executableTarget(
            name: "AuraAI",
            dependencies: ["AuraAICore"],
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
            name: "AuraAITests",
            dependencies: ["AuraAICore"]
        )
    ]
)
