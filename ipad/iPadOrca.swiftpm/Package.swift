// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "iPad Orca",
    platforms: [.iOS("17.0")],
    products: [
        .iOSApplication(name: "iPad Orca", targets: ["AppModule"],
            bundleIdentifier: "org.example.ipadorca",
            displayVersion: "0.0.3", bundleVersion: "3",
            appIcon: .placeholder(icon: .star),
            accentColor: .presetColor(.blue),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [.portrait, .portraitUpsideDown, .landscapeLeft, .landscapeRight])
    ],
    targets: [
        .target(name: "OrcaCore", path: "Core/Sources/OrcaCore", cxxSettings: [.headerSearchPath(".")]),
        .target(name: "SliceKit", dependencies: ["OrcaCore"], path: "Core/Sources/SliceKit"),
        .executableTarget(name: "AppModule", dependencies: ["SliceKit"], path: "App")
    ],
    cxxLanguageStandard: .cxx17
)
