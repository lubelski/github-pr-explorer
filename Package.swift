// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "pr-inspector",
    platforms: [.macOS(.v27)],
    dependencies: [
        // The updater. Only the app links it, and only `AppUpdater.swift` imports it.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
    ],
    targets: [
        // Models, derived logic, the index protocol, and the mock world. Foundation only.
        .target(
            name: "PRInspectorCore"
        ),
        // The command line tool over the index: the mock world or the synced one, and one sync.
        .executableTarget(
            name: "pr-inspector-ctl",
            dependencies: ["PRInspectorCore"]
        ),
        // The app: the main window, a list of pull requests and their details, and a window for
        // each pull request opened from it. It also
        // draws its views to PNG files with `--render-previews`, for pull request evidence.
        .executableTarget(
            name: "pr-inspector",
            dependencies: ["PRInspectorCore", .product(name: "Sparkle", package: "Sparkle")]
        ),
        .testTarget(
            name: "PRInspectorCoreTests",
            dependencies: ["PRInspectorCore", "pr-inspector-ctl"],
            // Hand-written GitHub answers, read from the source folder by `FakeGitHub`.
            exclude: ["Fixtures"]
        ),
    ]
)
