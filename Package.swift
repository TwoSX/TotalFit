// swift-tools-version: 6.2
import PackageDescription

let sharedSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "TotalFit",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(name: "TotalFit", targets: ["TotalFit"]),
        .library(name: "TotalFitUI", targets: ["TotalFitUI"]),
    ],
    targets:
        makeTargets(name: "TotalFit")
        + makeTargets(name: "TotalFitUI", dependencies: ["TotalFit"])
)

func makeTargets(
    name: String,
    dependencies: [Target.Dependency] = []
) -> [Target] {
    [
        .target(
            name: name,
            dependencies: dependencies,
            path: "\(name)/Sources",
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "\(name)Tests",
            dependencies: [.byName(name: name)],
            path: "\(name)/Tests",
            swiftSettings: sharedSwiftSettings
        ),
    ]
}
