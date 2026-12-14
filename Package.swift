// swift-tools-version:5.10
import PackageDescription

// BoloCore is plain Foundation (text cleanup, vocabulary, tone) and builds and
// tests anywhere, including Linux CI. The Bolo app itself needs macOS.

var products: [Product] = [
    .library(name: "BoloCore", targets: ["BoloCore"]),
    .executable(name: "bolo-clean", targets: ["bolo-clean"]),
]
var dependencies: [Package.Dependency] = []
var targets: [Target] = [
    .target(name: "BoloCore"),
    .executableTarget(name: "bolo-clean", dependencies: ["BoloCore"]),
    .testTarget(name: "BoloCoreTests", dependencies: ["BoloCore"]),
]

#if os(macOS)
dependencies.append(
    .package(url: "https://github.com/argmaxinc/WhisperKit.git", from: "1.1.0")
)
targets.append(
    .executableTarget(
        name: "Bolo",
        dependencies: [
            "BoloCore",
            .product(name: "WhisperKit", package: "WhisperKit"),
        ],
        linkerSettings: [
            .linkedFramework("AppKit"),
            .linkedFramework("AVFoundation"),
            .linkedFramework("ApplicationServices"),
            .linkedFramework("ServiceManagement"),
        ]
    )
)
products.append(.executable(name: "Bolo", targets: ["Bolo"]))
#endif

let package = Package(
    name: "Bolo",
    platforms: [.macOS(.v14)],
    products: products,
    dependencies: dependencies,
    targets: targets
)
