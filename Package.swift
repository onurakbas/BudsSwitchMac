// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BudsSwitchMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BudsSwitchMac", targets: ["BudsSwitchMac"]),
    ],
    targets: [
        // Pure Swift: frames, CRC, SMEP messages, property parsing and the connection logic.
        // No IOBluetooth here, so everything in it runs under `swift test`.
        .target(name: "BudsProtocol", path: "Sources/Protocol"),
        // IOBluetooth (Bluetooth/) and the menu bar app (App/).
        .executableTarget(
            name: "BudsSwitchMac",
            dependencies: ["BudsProtocol"],
            path: "Sources/BudsSwitchMac",
            linkerSettings: [.linkedFramework("IOBluetooth"), .linkedFramework("ServiceManagement")]
        ),
        .testTarget(name: "ProtocolTests", dependencies: ["BudsProtocol"], path: "Tests/ProtocolTests"),
    ]
)
