// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Clonck",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Clonck", targets: ["Clonck"])
    ],
    targets: [
        .target(
            name: "ClonckAudioDSP",
            path: "Sources/ClonckAudioDSP",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "Clonck",
            dependencies: ["ClonckAudioDSP"],
            path: "Sources/Clonck",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "ClonckTests",
            dependencies: ["Clonck", "ClonckAudioDSP"],
            path: "Tests/ClonckTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
