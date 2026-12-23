// swift-tools-version:6.2
import PackageDescription

// BoloCore is plain Foundation (text cleanup, vocabulary, tone, Roman Urdu) and builds and
// tests anywhere, including Linux CI. Everything else needs macOS.

var products: [Product] = [
    .library(name: "BoloCore", targets: ["BoloCore"]),
    .executable(name: "bolo-clean", targets: ["bolo-clean"]),
]
var dependencies: [Package.Dependency] = []
var targets: [Target] = [
    // Word lists, under their own licence.
    .target(name: "UrduWords", exclude: ["LICENSE.md"]),
    .target(name: "BoloCore", dependencies: ["UrduWords"]),
    .executableTarget(name: "bolo-clean", dependencies: ["BoloCore"]),
    .testTarget(name: "BoloCoreTests", dependencies: ["BoloCore"]),
]

#if os(macOS)
dependencies += [
    .package(url: "https://github.com/argmaxinc/WhisperKit.git", from: "1.2.0"),
    // No traits: speech recognition only, without its text-to-speech parts or prebuilt binary.
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: []),
]
targets += [
    .target(
        name: "BoloSpeech",
        dependencies: [
            "BoloCore",
            .product(name: "WhisperKit", package: "WhisperKit"),
            .product(name: "FluidAudio", package: "FluidAudio"),
        ]
    ),
    .executableTarget(name: "bolo-bench", dependencies: ["BoloCore", "BoloSpeech"]),
    .executableTarget(
        name: "Bolo",
        dependencies: ["BoloCore", "BoloSpeech"],
        linkerSettings: [
            .linkedFramework("AppKit"),
            .linkedFramework("AVFoundation"),
            .linkedFramework("ApplicationServices"),
            .linkedFramework("CoreAudio"),
            .linkedFramework("ServiceManagement"),
        ]
    ),
]
products.append(.executable(name: "Bolo", targets: ["Bolo"]))
#endif

let package = Package(
    name: "Bolo",
    platforms: [.macOS(.v14)],
    products: products,
    dependencies: dependencies,
    targets: targets,
    swiftLanguageModes: [.v5]
)
