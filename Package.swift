// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MaxDock",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "MaxDock",
            path: "Sources/MaxDock",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("IOKit"),
                .linkedFramework("Vision"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
            ]
        )
    ]
)
