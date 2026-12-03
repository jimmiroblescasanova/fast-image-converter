// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ConvertidorImagenes",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ImageCompressor", targets: ["ImageCompressor"]),
        .executable(name: "convertir", targets: ["convertir"]),
    ],
    dependencies: [
        // libwebp oficial de Google, empaquetado para Swift Package Manager.
        .package(url: "https://github.com/SDWebImage/libwebp-Xcode.git", from: "1.5.0"),
    ],
    targets: [
        .target(
            name: "ImageCompressor",
            dependencies: [.product(name: "libwebp", package: "libwebp-Xcode")]
        ),
        .executableTarget(
            name: "convertir",
            dependencies: ["ImageCompressor"]
        ),
        .testTarget(
            name: "ImageCompressorTests",
            dependencies: ["ImageCompressor"]
        ),
    ]
)
