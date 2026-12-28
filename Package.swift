// swift-tools-version:6.2
import PackageDescription

// PadCore has no Apple frameworks and knows nothing about the Mac: only the config, the grid and the fingers.
var targets: [Target] = [
    .target(name: "PadCore"),
    .testTarget(name: "PadCoreTests", dependencies: ["PadCore"]),
]

#if os(macOS)
targets += [
    .target(name: "CTrackpad"),
    .target(name: "PadbarKit", dependencies: ["PadCore", "CTrackpad"]),
    .executableTarget(name: "Padbar", dependencies: ["PadbarKit"]),
    .testTarget(name: "PadbarKitTests", dependencies: ["PadbarKit"]),
]
#endif

let package = Package(name: "Padbar", platforms: [.macOS(.v26)], targets: targets, swiftLanguageModes: [.v5])
