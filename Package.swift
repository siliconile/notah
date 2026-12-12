// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Notah",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "Notah", targets: ["Notah"])],
    targets: [
        .executableTarget(name: "Notah"),
        .testTarget(name: "NotahTests", dependencies: ["Notah"])
    ]
)
