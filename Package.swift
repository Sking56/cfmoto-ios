// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenCFMotoCore",
    platforms: [.macOS(.v13), .iOS("27.0")],
    products: [
        .library(name: "PlannerState", targets: ["PlannerState"]),
        .library(name: "NavPlanning", targets: ["NavPlanning"]),
        .library(name: "OpenCFMotoCore", targets: ["OpenCFMotoCore"]),
        .library(name: "OpenCFMotoVideo", targets: ["OpenCFMotoVideo"]),
        .library(name: "Nav0Kit", targets: ["Nav0Kit"]),
        .library(name: "CapturedVideo", targets: ["CapturedVideo"]),
        .library(name: "EasyConnectTransport", targets: ["EasyConnectTransport"]),
        .executable(name: "ProtocolProbe", targets: ["ProtocolProbe"])
    ],
    targets: [
        .target(name: "PlannerState", dependencies: ["NavPlanning"], path: "NavigationExperiment/PlannerState"),
        .testTarget(name: "PlannerStateTests", dependencies: ["PlannerState", "NavPlanning"], path: "Tests/PlannerStateTests"),
        .target(name: "NavPlanning", path: "NavigationExperiment/Planning"),
        .testTarget(name: "NavPlanningTests", dependencies: ["NavPlanning"], path: "Tests/NavPlanningTests"),
        .target(name: "Nav0Kit", dependencies: ["CapturedVideo", "OpenCFMotoVideo", "EasyConnectTransport"],
                path: "NavigationExperiment/Shared"),
        .executableTarget(name: "Nav0Probe", dependencies: ["Nav0Kit", "CapturedVideo", "OpenCFMotoVideo", "EasyConnectTransport"],
                          path: "Tools/Nav0Probe"),
        .testTarget(name: "Nav0KitTests", dependencies: ["Nav0Kit", "CapturedVideo", "OpenCFMotoVideo", "VideoInspector"],
                    path: "Tests/Nav0KitTests"),
        .target(
            name: "OpenCFMotoCore",
            path: "OpenCFMoto",
            exclude: ["App", "Network", "Capture", "Video", "Identity", "Diagnostics", "Pairing/README.md", "EasyConnect/README.md"],
            sources: ["Pairing", "EasyConnect"]
        ),
        .target(name: "OpenCFMotoVideo", path: "OpenCFMoto/Video", exclude: ["README.md"]),
        .target(name: "OpenCFMotoIdentity", dependencies: ["OpenCFMotoCore"], path: "OpenCFMoto/Identity"),
        .target(name: "CaptureReceiver", path: "OpenCFMoto/Network", exclude: ["README.md", "EasyConnectSession.swift", "WiFiConnectionModel.swift", "AppleWiFiConnection.swift"]),
        .target(name: "EasyConnectTransport", dependencies: ["OpenCFMotoCore", "OpenCFMotoVideo", "OpenCFMotoIdentity", "CapturedVideo"],
                path: "OpenCFMoto/Network", exclude: ["README.md", "CaptureReceiver.swift", "WiFiConnectionModel.swift", "AppleWiFiConnection.swift"], sources: ["EasyConnectSession.swift"]),
        .target(name: "WiFiConnection", dependencies: ["OpenCFMotoCore", "EasyConnectTransport", "CapturedVideo"], path: "OpenCFMoto/Network",
                exclude: ["README.md", "CaptureReceiver.swift", "EasyConnectSession.swift"],
                sources: ["WiFiConnectionModel.swift", "AppleWiFiConnection.swift"]),
        .target(name: "CapturedVideo", dependencies: ["OpenCFMotoVideo", "CaptureReceiver"], path: "OpenCFMoto/Capture",
                exclude: ["README.md", "ScreenCaptureProbe.swift", "CaptureState.swift", "CaptureMetrics.swift"], sources: ["CapturedVideoSession.swift"]),
        .target(name: "OpenCFMotoCaptureState", path: "OpenCFMoto/Capture", exclude: ["README.md", "ScreenCaptureProbe.swift", "CapturedVideoSession.swift"],
                sources: ["CaptureState.swift", "CaptureMetrics.swift"]),
        .target(name: "ProtocolHarness", dependencies: ["OpenCFMotoCore", "OpenCFMotoVideo"], path: "Tools/ProtocolHarness"),
        .executableTarget(name: "ProtocolProbe", dependencies: ["ProtocolHarness"], path: "Tools/ProtocolProbe"),
        .executableTarget(name: "EasyConnectProbe", dependencies: ["EasyConnectTransport", "CapturedVideo", "OpenCFMotoVideo"], path: "Tools/EasyConnectProbe"),
        .executableTarget(name: "IdentityProbe", dependencies: ["OpenCFMotoIdentity", "OpenCFMotoCore"], path: "Tools/IdentityProbe"),
        .executableTarget(name: "VideoInspector", path: "Tools/VideoInspector"),
        .executableTarget(name: "CaptureProbe", dependencies: ["CapturedVideo", "CaptureReceiver", "OpenCFMotoVideo"], path: "Tools/CaptureProbe"),
        .testTarget(name: "OpenCFMotoCoreTests", dependencies: ["OpenCFMotoCore"], path: "OpenCFMotoTests", exclude: ["README.md"]),
        .testTarget(name: "ProtocolHarnessTests", dependencies: ["ProtocolHarness", "OpenCFMotoCore"], path: "Tests/ProtocolHarnessTests"),
        .testTarget(name: "EasyConnectTransportTests", dependencies: ["EasyConnectTransport", "OpenCFMotoCore"], path: "Tests/EasyConnectTransportTests"),
        .testTarget(name: "IdentityTests", dependencies: ["OpenCFMotoIdentity", "OpenCFMotoCore"], path: "Tests/IdentityTests"),
        .testTarget(name: "WiFiConnectionTests", dependencies: ["WiFiConnection", "OpenCFMotoCore", "EasyConnectTransport", "CapturedVideo", "OpenCFMotoVideo"], path: "Tests/WiFiConnectionTests"),
        .testTarget(name: "OpenCFMotoVideoTests", dependencies: ["OpenCFMotoVideo", "VideoInspector"], path: "Tests/VideoTests"),
        .testTarget(name: "CaptureStateTests", dependencies: ["OpenCFMotoCaptureState"], path: "Tests/CaptureStateTests"),
        .testTarget(name: "CaptureVideoTests", dependencies: ["CapturedVideo", "CaptureReceiver", "OpenCFMotoVideo", "VideoInspector"], path: "Tests/CaptureVideoTests"),
        .testTarget(name: "VideoInspectorTests", dependencies: ["VideoInspector"], path: "Tests/VideoInspectorTests")
    ]
)
