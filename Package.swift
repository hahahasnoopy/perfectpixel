// swift-tools-version: 5.8

import PackageDescription

let package = Package(
  name: "PerfectPixelFloating",
  platforms: [
    .macOS(.v12),
  ],
  products: [
    .executable(
      name: "perfectpixel-floating",
      targets: ["PerfectPixelFloating"]
    ),
  ],
  targets: [
    .executableTarget(
      name: "PerfectPixelFloating"
    ),
    .testTarget(
      name: "PerfectPixelFloatingTests",
      dependencies: ["PerfectPixelFloating"]
    ),
  ]
)
