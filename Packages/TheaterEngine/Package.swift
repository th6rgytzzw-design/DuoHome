// swift-tools-version: 6.1
import PackageDescription

// The movie and show player with Dolby Atmos, TrueHD and Dolby Vision: a thin layer over AetherEngine
// (LGPL-3.0, https://github.com/superuser404notfound/AetherEngine).
//
// It's a dynamic framework on purpose. VLCKit carries its own FFmpeg and exports the same function
// names, so linking AetherEngine straight into the app could make it call VLC's copy. In its own
// framework, AetherEngine is tied to its own FFmpeg.
let package = Package(
    name: "TheaterEngine",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "TheaterEngine", type: .dynamic, targets: ["TheaterEngine"]),
    ],
    dependencies: [
        // TrueHDObjectAudio: TrueHD Atmos keeps its height channels. AetherEngine leaves it off by
        // default because it may need a patent licence; this is a personal build.
        .package(url: "https://github.com/superuser404notfound/AetherEngine", exact: "7.85.0",
                 traits: ["TrueHDObjectAudio"]),
    ],
    targets: [
        .target(name: "TheaterEngine",
                dependencies: [.product(name: "AetherEngine", package: "AetherEngine")]),
    ],
    swiftLanguageModes: [.v5]
)
