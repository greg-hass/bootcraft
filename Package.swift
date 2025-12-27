// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BootCraft",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "BootCraft", targets: ["BootCraft"])
    ],
    targets: [
        .executableTarget(
            name: "BootCraft",
            path: "BootCraft",
            resources: [
                .copy("Resources")
            ]
        )
    ]
)
