// swift-tools-version: 6.1
import PackageDescription

// A different package identity ensures 'package' and internal declarations
// cannot accidentally satisfy any of these integration examples.
let package = Package(
    name: "ConsumerSmoke",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "ConsumerSmoke", targets: ["ConsumerSmoke"])],
    dependencies: [.package(name: "MelismaKit", path: "../..")],
    targets: [
        .target(name: "KitOnly", dependencies: [
            .product(name: "MelismaKit", package: "MelismaKit")
        ]),
        .target(name: "ConsumerSmoke", dependencies: [
            "KitOnly",
            .product(name: "MelismaKit", package: "MelismaKit"),
            .product(name: "MelismaModel", package: "MelismaKit"),
            .product(name: "MelismaFormats", package: "MelismaKit"),
            .product(name: "MelismaControls", package: "MelismaKit"),
            .product(name: "MelismaStage", package: "MelismaKit"),
            .product(name: "MelismaBackground", package: "MelismaKit")
        ]),
        .testTarget(name: "ConsumerSmokeTests", dependencies: [
            "KitOnly",
            .product(name: "MelismaKit", package: "MelismaKit"),
            .product(name: "MelismaModel", package: "MelismaKit")
        ])
    ]
)
