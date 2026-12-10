// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Beacon",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "beacon", targets: ["Beacon"]),
    ],
    dependencies: [
        // Runs the Parakeet speech model on the Neural Engine. No traits: only speech to text is needed.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.6", traits: []),
    ],
    targets: [
        .target(name: "BeaconCore"),
        .executableTarget(name: "Beacon", dependencies: [
            "BeaconCore",
            .product(name: "FluidAudio", package: "FluidAudio"),
        ]),
        .testTarget(name: "BeaconCoreTests", dependencies: ["BeaconCore"]),
    ],
    swiftLanguageModes: [.v5]
)
