// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "RubberBand",
    platforms: [.iOS(.v13), .macOS(.v11)],
    products: [
        .library(name: "RubberBand", targets: ["RubberBand"])
    ],
    targets: [
        .target(
            name: "RubberBand",
            path: "Sources/RubberBand",
            sources: ["single/RubberBandSingle.cpp"],
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("."),
                .headerSearchPath("include"),
                .define("NDEBUG")
            ],
            linkerSettings: [
                .linkedFramework("Accelerate", .when(platforms: [.iOS, .macOS]))
            ]
        )
    ],
    cxxLanguageStandard: .cxx14
)
