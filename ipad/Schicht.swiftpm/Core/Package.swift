// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SchichtCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "SliceKit", targets: ["SliceKit"])],
    targets: [
        .target(name: "OrcaCore", cxxSettings: [.headerSearchPath(".")]),
        .target(name: "SliceKit", dependencies: ["OrcaCore"]),
        .executableTarget(name: "SchichtCheck", dependencies: ["SliceKit"]),
        .testTarget(name: "SliceKitTests", dependencies: ["SliceKit"])
    ],
    cxxLanguageStandard: .cxx17
)
