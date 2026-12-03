// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "UlanziMate",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "UlanziTransport"),
        .target(name: "UlanziProtocol"),
        .target(name: "UlanziDevices", dependencies: ["UlanziProtocol", "UlanziTransport"]),
        .target(name: "UlanziActions"),
        .target(name: "UlanziTestSupport"),
        .executableTarget(
            name: "UlanziMate",
            dependencies: ["UlanziTransport", "UlanziProtocol", "UlanziDevices", "UlanziActions"]
        ),
        .executableTarget(
            name: "ulanzi-probe",
            dependencies: ["UlanziTransport", "UlanziProtocol", "UlanziDevices"]
        ),
        .testTarget(name: "UlanziTestSupportTests", dependencies: ["UlanziTestSupport"]),
        .testTarget(name: "UlanziProtocolTests", dependencies: ["UlanziProtocol"]),
        .testTarget(name: "UlanziDevicesTests", dependencies: ["UlanziDevices", "UlanziProtocol", "UlanziTransport", "UlanziTestSupport"]),
        .testTarget(name: "UlanziTransportTests", dependencies: ["UlanziTransport"]),
        .testTarget(name: "UlanziActionsTests", dependencies: ["UlanziActions", "UlanziTestSupport"]),
        .testTarget(
            name: "UlanziMateTests",
            dependencies: ["UlanziMate", "UlanziActions", "UlanziDevices", "UlanziProtocol", "UlanziTransport", "UlanziTestSupport"]
        )
    ],
    swiftLanguageModes: [.v6]
)
