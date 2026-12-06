// swift-tools-version: 6.1
import PackageDescription
let package = Package(
    name: "IOSSpike",
    platforms: [.iOS(.v18), .macOS(.v14)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(name: "IOSSpike", dependencies: [.product(name: "MetalUI", package: "mobile")]),
    ]
)
