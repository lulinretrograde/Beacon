// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Beacon",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "beacon", targets: ["Beacon"]),
    ],
    targets: [
        .target(name: "BeaconCore"),
        .executableTarget(name: "Beacon", dependencies: ["BeaconCore"]),
        .testTarget(name: "BeaconCoreTests", dependencies: ["BeaconCore"]),
    ]
)
