// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MetalVideoEngine",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MetalVideoEngine", targets: ["MetalVideoEngine"]),
        .executable(name: "mve", targets: ["mve"]),
    ],
    targets: [
        .binaryTarget(name: "CLibass", path: "Vendor/CLibass.xcframework"),
        .target(
            name: "MetalVideoEngine",
            dependencies: ["CLibass"],
            linkerSettings: [
                .linkedLibrary("iconv"), .linkedLibrary("z"), .linkedLibrary("bz2"),
                .linkedFramework("CoreText"), .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
        .executableTarget(name: "mve", dependencies: ["MetalVideoEngine"]),
        .target(name: "OmensScene", path: "Samples/Omens/Scene"),
        .executableTarget(
            name: "omens-gpu",
            dependencies: ["MetalVideoEngine", "OmensScene"],
            path: "Samples/Omens/Renderer",
            resources: [.copy("Shaders")]
        ),
        .testTarget(
            name: "MetalVideoEngineTests",
            dependencies: ["MetalVideoEngine"],
            path: "Tests/MetalVideoEngineTests"
        ),
    ],
    cxxLanguageStandard: .cxx20
)
