// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "ChargeManager",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CSMC", linkerSettings: [.linkedFramework("IOKit")]),
        .target(name: "ChargeCore", dependencies: ["CSMC"],
                linkerSettings: [.linkedFramework("IOKit")]),
        .executableTarget(name: "chargectl", dependencies: ["ChargeCore"]),
        .executableTarget(name: "chargemanagerd", dependencies: ["ChargeCore"]),
        .executableTarget(name: "ChargeManagerApp", dependencies: ["ChargeCore"]),
        .testTarget(name: "ChargeCoreTests", dependencies: ["ChargeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
