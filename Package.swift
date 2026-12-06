// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WudaXFatigue",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "WudaXFatigue", targets: ["WudaXFatigue"])],
    targets: [
        .target(name: "WudaXFatigue"),
        .testTarget(name: "WudaXFatigueTests", dependencies: ["WudaXFatigue"])
    ]
)
