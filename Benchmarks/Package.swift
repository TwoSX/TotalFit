// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TotalFitBenchmarks",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "..")],
    targets: [
        .executableTarget(
            name: "TotalFitBenchmarks",
            dependencies: [
                .product(name: "TotalFit", package: "TotalFit"),
                .product(name: "TotalFitUI", package: "TotalFit"),
            ],
            path: "Sources",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
