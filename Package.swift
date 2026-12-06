// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WudaXFatigue",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "WudaXFatigue", targets: ["WudaXFatigue"])],
    targets: [
        .target(name: "WudaXFatigue", resources: [.copy("Resources/descent_demo_right.csv")]),
        .testTarget(name: "WudaXFatigueTests", dependencies: ["WudaXFatigue"])
    ]
)
