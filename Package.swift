// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ShortcutApp",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ShortcutCore", targets: ["ShortcutCore"]),
        .library(name: "ShortcutConversion", targets: ["ShortcutConversion"]),
        .executable(name: "ShortcutApp", targets: ["ShortcutApp"]),
        .executable(name: "ShortcutCoreChecks", targets: ["ShortcutCoreChecks"]),
        .executable(name: "ShortcutConversionChecks", targets: ["ShortcutConversionChecks"])
    ],
    targets: [
        .target(name: "ShortcutCore"),
        .target(name: "ShortcutConversion", dependencies: ["ShortcutCore"]),
        .executableTarget(name: "ShortcutApp", dependencies: ["ShortcutCore", "ShortcutConversion"]),
        .executableTarget(name: "ShortcutCoreChecks", dependencies: ["ShortcutCore"]),
        .executableTarget(name: "ShortcutConversionChecks", dependencies: ["ShortcutConversion"]),
        .executableTarget(
            name: "LocalizationChecks",
            dependencies: ["ShortcutCore"],
            path: "Tests/LocalizationChecks"
        )
    ]
)
