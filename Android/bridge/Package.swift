// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TaxBridge",
    platforms: [.macOS(.v14)],
    products: [.library(name: "TaxBridge", type: .dynamic, targets: ["TaxBridge", "CJNI"])],
    dependencies: [.package(path: "../../TaxEngine")],
    targets: [
        .target(name: "CJNI", dependencies: ["TaxBridge"]),
        .target(name: "TaxBridge", dependencies: [.product(name: "TaxEngine", package: "TaxEngine"), .product(name: "ReceiptReader", package: "TaxEngine")]),
        .testTarget(name: "TaxBridgeTests", dependencies: ["TaxBridge"]),
    ])
