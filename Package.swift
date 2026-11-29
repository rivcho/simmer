// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Simmer",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CSMC", linkerSettings: [.linkedFramework("IOKit")]),
        .target(name: "SimmerCore", dependencies: ["CSMC"],
                linkerSettings: [.linkedFramework("IOKit")]),
        .executableTarget(name: "simmerctl", dependencies: ["SimmerCore"]),
        .executableTarget(name: "simmerd", dependencies: ["SimmerCore"]),
        .executableTarget(name: "SimmerApp", dependencies: ["SimmerCore"]),
        .testTarget(name: "SimmerCoreTests", dependencies: ["SimmerCore"]),
    ],
    swiftLanguageModes: [.v5]
)
