// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WeatherWear",
    platforms: [.macOS(.v13), .iOS(.v17), .watchOS(.v10)],
    products: [.library(name: "WeatherWearCore", targets: ["WeatherWearCore"])],
    targets: [
        .target(name: "WeatherWearCore", path: "Shared"),
        .testTarget(name: "WeatherWearCoreTests", dependencies: ["WeatherWearCore"], path: "Tests")
    ]
)
