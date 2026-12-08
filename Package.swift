// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VolnaCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "VolnaCore", targets: ["VolnaCore"])],
    targets: [
        .target(name: "VolnaCore", path: "ios/VolnaCore"),
        .testTarget(name: "VolnaCoreTests", dependencies: ["VolnaCore"], path: "tests/CoreTests")
    ]
)
