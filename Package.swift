// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MaxDock",
    platforms: [.macOS(.v13)],
    targets: [
        // tinyasr C API (statik kutubxona build.sh orqali Vendor/tinyasr/lib ga yig'iladi)
        .target(
            name: "CTinyASR",
            path: "Sources/CTinyASR",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "MaxDock",
            dependencies: ["CTinyASR"],
            path: "Sources/MaxDock",
            linkerSettings: [
                .unsafeFlags(["-LVendor/tinyasr/lib"]),
                .linkedLibrary("tinyasr"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("IOKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("QuickLookUI"),
            ]
        )
    ]
)
