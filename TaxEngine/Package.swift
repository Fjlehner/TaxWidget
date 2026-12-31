// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TaxEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "TaxEngine", targets: ["TaxEngine"]),
        .library(name: "ReceiptReader", targets: ["ReceiptReader"]),
    ],
    targets: [
        .target(name: "TaxEngine", resources: [.copy("Resources/colorado.json"), .copy("Resources/statewide.json")]),
        .target(name: "ReceiptReader", dependencies: ["TaxEngine"]),
        .testTarget(name: "ReceiptReaderTests", dependencies: ["ReceiptReader"]),
        .testTarget(name: "TaxEngineTests", dependencies: ["TaxEngine"],
                    resources: [.copy("Resources/receipts.json")]),
    ]
)
