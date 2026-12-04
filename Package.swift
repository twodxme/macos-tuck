// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "Tuck",
  platforms: [.macOS(.v13)],
  targets: [
    .executableTarget(
      name: "Tuck",
      path: "Sources/Tuck",
      linkerSettings: [.linkedFramework("Carbon")]
    ),
    .testTarget(
      name: "TuckTests",
      dependencies: ["Tuck"],
      path: "Tests/TuckTests"
    ),
  ],
  swiftLanguageModes: [.v6]
)
