// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CPUCoresSpeedCore",
    platforms: [.macOS(.v13)],
    products: [],
    targets: [
        .target(
            name: "CPUCoresSpeedCore",
            path: "CPUCoresSpeed",
            sources: [
                "PerformanceStateClassifier.swift",
                "TelemetryFormatting.swift",
                "SystemPolicyParser.swift",
                "UISnapshotLogic.swift",
            ]
        ),
        .testTarget(
            name: "CPUCoresSpeedTests",
            dependencies: ["CPUCoresSpeedCore"],
            path: "Tests",
            exclude: [
                "helper_peer_test.c",
                "Info.plist",
            ],
            sources: [
                "PerformanceStateClassifierTests.swift",
                "TelemetryFormattingTests.swift",
                "SystemPolicyParserTests.swift",
                "HelperSecurityTests.swift",
                "UISmokeTests.swift",
            ]
        ),
    ]
)