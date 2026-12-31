// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "MelismaKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "MelismaModel", targets: ["MelismaModel"]),
        .library(name: "MelismaKit", targets: ["MelismaKit"]),
        .library(name: "MelismaFormats", targets: ["MelismaFormats"]),
        .library(name: "MelismaBackground", targets: ["MelismaBackground"]),
        .library(name: "MelismaControls", targets: ["MelismaControls"]),
        .library(name: "MelismaStage", targets: ["MelismaStage"]),
    ],
    targets: [
        .target(name: "MelismaModel", resources: [.copy("PrivacyInfo.xcprivacy")]),
        .target(name: "MelismaTTML", dependencies: ["MelismaModel"]),
        .target(name: "MelismaKit", dependencies: ["MelismaModel", "MelismaTTML"], resources: [.copy("Shaders"), .copy("PrivacyInfo.xcprivacy")]),
        .target(name: "MelismaStage", dependencies: ["MelismaKit", "MelismaBackground"], resources: [.copy("PrivacyInfo.xcprivacy")]),
        .target(name: "MelismaFormats", dependencies: ["MelismaModel", "MelismaTTML"], resources: [.copy("PrivacyInfo.xcprivacy")]),
        .target(name: "MelismaBackground", resources: [.copy("Shaders"), .copy("PrivacyInfo.xcprivacy")]),
        .target(name: "MelismaControls", resources: [.copy("PrivacyInfo.xcprivacy")]),
        .executableTarget(name: "MelismaKitDemo", dependencies: ["MelismaKit", "MelismaBackground"], resources: [.copy("Resources")]),
        .target(name: "MelismaKitBenchCore", dependencies: ["MelismaKit"]),
        .executableTarget(name: "MelismaKitProbe", dependencies: ["MelismaKit", "MelismaKitBenchCore"]),
        .executableTarget(name: "MelismaKitBench", dependencies: ["MelismaKit", "MelismaKitBenchCore", "MelismaStage", "MelismaBackground"]),
        .executableTarget(name: "MelismaKitParity", dependencies: ["MelismaKit", "MelismaKitBenchCore"]),
        .testTarget(name: "MelismaModelTests", dependencies: ["MelismaModel"]),
        .testTarget(name: "MelismaTTMLTests", dependencies: ["MelismaModel", "MelismaTTML"]),
        .testTarget(name: "MelismaKitTests", dependencies: ["MelismaKit", "MelismaKitBenchCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "MelismaFormatsTests", dependencies: ["MelismaFormats", "MelismaModel"]),
        .testTarget(name: "PlaygroundFormatsTests", dependencies: ["MelismaFormats"], path: "Examples/MelismaPlayground/FormatCatalogue"),
        .testTarget(name: "MelismaBackgroundTests", dependencies: ["MelismaBackground"]),
        .testTarget(name: "MelismaStageTests", dependencies: ["MelismaStage", "MelismaKit", "MelismaBackground"]),
        .testTarget(name: "MelismaControlsTests", dependencies: ["MelismaControls"]),
    ],
    swiftLanguageModes: [.v5]
)
