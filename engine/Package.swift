// swift-tools-version: 6.2
import PackageDescription

// Every dependency is pinned exactly: output parity with the Python evaluation depends on it.
let package = Package(
    name: "LocalFlowEngine",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "LocalFlowCore", targets: ["LocalFlowCore"]),
        .library(name: "LocalFlowCleanup", targets: ["LocalFlowCleanup"]),
        .library(name: "LocalFlowSpeech", targets: ["LocalFlowSpeech"]),
        .executable(name: "localflow", targets: ["localflow"]),
    ],
    dependencies: [
        // traits: [] drops the FoundationModels adapter and FluidAudio's TTS/diarization code.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", exact: "3.33.0", traits: []),
        .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.33.1"),
        .package(url: "https://github.com/huggingface/swift-transformers", exact: "1.4.0"),
        .package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.18.6", traits: []),
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift", exact: "1.1.1"),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.7.0"),
    ],
    targets: [
        // Pure logic, no ML dependencies: fast to build and test.
        .target(name: "LocalFlowCore", resources: [.copy("Resources/cleanup_prompt.v1.txt"), .copy("Resources/models.json")]),
        .target(
            name: "LocalFlowCleanup",
            dependencies: [
                "LocalFlowCore",
                .product(name: "MLX", package: "mlx-swift"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "Tokenizers", package: "swift-transformers"),
                .product(name: "Hub", package: "swift-transformers"),
            ]),
        .target(
            name: "LocalFlowSpeech",
            dependencies: [
                "LocalFlowCore",
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
            ]),
        .executableTarget(
            name: "localflow",
            dependencies: [
                "LocalFlowCore", "LocalFlowCleanup", "LocalFlowSpeech",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]),
        .testTarget(name: "LocalFlowCoreTests", dependencies: ["LocalFlowCore"]),
    ]
)
