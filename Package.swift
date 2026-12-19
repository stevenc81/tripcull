// swift-tools-version:6.0
import Foundation
import PackageDescription

// The Swift 6.4.2 Command Line Tools (no Xcode) lose the Swift Testing macro plugin in some
// incremental builds: "plugin for module 'TestingMacros' not found". This path fixes it.
// A Mac without that folder uses another toolchain, and gets no flag.
let testingPlugins = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
let testSettings: [SwiftSetting] =
    FileManager.default.fileExists(atPath: testingPlugins) ? [.unsafeFlags(["-plugin-path", testingPlugins])] : []

let package = Package(
    name: "tripcull",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "tripcull"),
        .testTarget(name: "tripcullTests", dependencies: ["tripcull"], swiftSettings: testSettings),
    ],
    swiftLanguageModes: [.v5]
)
