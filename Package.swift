// swift-tools-version: 6.2
import CompilerPluginSupport
import PackageDescription

// Gauge — a minimal, Claude-only macOS menu bar app.
//
// This package carries ONLY what Gauge needs to run: the Gauge app target and
// the `CodexBarCore` library it links (plus that library's macro + external
// dependencies). None of the original CodexBar app/CLI/widget/watchdog targets
// or their UI dependencies (Sparkle/Commander/KeyboardShortcuts/Vortex) are here.
let package = Package(
    name: "Gauge",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "Gauge", targets: ["Gauge"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"),
        .package(url: "https://github.com/apple/swift-log", from: "1.12.0"),
        .package(url: "https://github.com/apple/swift-syntax", from: "600.0.1"),
        .package(url: "https://github.com/steipete/SweetCookieKit", from: "0.4.1"),
    ],
    targets: [
        .macro(
            name: "CodexBarMacros",
            dependencies: [
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
            ]),
        .target(
            name: "CodexBarMacroSupport",
            dependencies: [
                "CodexBarMacros",
            ]),
        .target(
            name: "CodexBarCore",
            dependencies: [
                "CodexBarMacroSupport",
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "SweetCookieKit", package: "SweetCookieKit"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency"),
            ]),
        .executableTarget(
            name: "Gauge",
            dependencies: ["CodexBarCore", "CodexBarMacroSupport"],
            path: "Sources/Gauge",
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency"),
            ]),
        .testTarget(
            name: "GaugeTests",
            dependencies: ["Gauge", "CodexBarCore"],
            path: "Tests/GaugeTests",
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency"),
                .enableExperimentalFeature("SwiftTesting"),
            ]),
    ])
