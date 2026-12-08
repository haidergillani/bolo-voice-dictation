// swift-tools-version:5.10
import PackageDescription

// MurmurCore is plain Foundation (text cleanup, vocabulary, tone) and builds and
// tests anywhere, including Linux CI. The Murmur app itself needs macOS.

var products: [Product] = [
    .library(name: "MurmurCore", targets: ["MurmurCore"]),
    .executable(name: "murmur-clean", targets: ["murmur-clean"]),
]
var dependencies: [Package.Dependency] = []
var targets: [Target] = [
    .target(name: "MurmurCore"),
    .executableTarget(name: "murmur-clean", dependencies: ["MurmurCore"]),
    .testTarget(name: "MurmurCoreTests", dependencies: ["MurmurCore"]),
]

#if os(macOS)
dependencies.append(
    .package(url: "https://github.com/argmaxinc/WhisperKit.git", from: "1.1.0")
)
targets.append(
    .executableTarget(
        name: "Murmur",
        dependencies: [
            "MurmurCore",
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
products.append(.executable(name: "Murmur", targets: ["Murmur"]))
#endif

let package = Package(
    name: "Murmur",
    platforms: [.macOS(.v14)],
    products: products,
    dependencies: dependencies,
    targets: targets
)
