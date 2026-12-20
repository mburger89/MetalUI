// swift-tools-version: 6.1
import PackageDescription

// iOSDemo: the iOS test host and demo app (ruling UK-A). Every iOS-only test lives in
// `iOSBackendTests`, run by `scripts/ios-ci.sh` on a simulator; the macOS root package
// compiles none of the UIKit backend. The manifest follows Jotter's: the checkout is a path
// dependency, as a user's app would have it (docs/packaging.md). `build-app.sh` assembles
// the `.app` by hand, so no project generator is needed.
let package = Package(
    name: "iOSDemo",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .executable(name: "iOSDemo", targets: ["iOSDemo"])
    ],
    dependencies: [
        .package(name: "MetalUI", path: "../..")
    ],
    targets: [
        // Runs `MetalUIDemoContent`'s default demo. On macOS the target builds to a stub
        // so `swift build` of this package still works there.
        .executableTarget(
            name: "iOSDemo",
            dependencies: [
                .product(name: "MetalUI", package: "MetalUI"),
                .product(name: "MetalUIDemoContent", package: "MetalUI"),
                .product(name: "MetalUITerminal", package: "MetalUI"),
                .product(name: "MetalUITerminalUI", package: "MetalUI")
            ]
        ),
        .testTarget(
            name: "iOSBackendTests",
            dependencies: [
                .product(name: "MetalUI", package: "MetalUI"),
                .product(name: "MetalUIDemoContent", package: "MetalUI"),
                .product(name: "MetalUITerminal", package: "MetalUI"),
                .product(name: "MetalUITerminalUI", package: "MetalUI"),
                .product(name: "MetalUITesting", package: "MetalUI"),
                .product(name: "MetalUIUIKit", package: "MetalUI", condition: .when(platforms: [.iOS]))
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
