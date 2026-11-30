import Foundation

/// The version, build number and commit, as `scripts/bundle.sh` stamps them into `Info.plist`:
/// `CFBundleShortVersionString`, `CFBundleVersion` and `PRInspectorGitCommit`.
///
/// The app reads its own `Info.plist`. `pr-inspector-ctl` ships inside the app, in
/// `Contents/Helpers/`, and reads the same `Info.plist`, so the two always report the same.
public struct BuildInfo: Sendable, Hashable {
    public var version: String
    public var build: String
    public var commit: String

    public init(version: String, build: String, commit: String) {
        self.version = version
        self.build = build
        self.commit = commit
    }

    /// Reads the three keys from an `Info.plist`'s contents. A missing key takes the value a
    /// binary built outside a bundle reports: version `dev`, build `0`, commit `unbundled`.
    public init(infoDictionary info: [String: Any]) {
        self.init(
            version: info["CFBundleShortVersionString"] as? String ?? "dev",
            build: info["CFBundleVersion"] as? String ?? "0",
            commit: info["PRInspectorGitCommit"] as? String ?? "unbundled")
    }

    /// The running app's, read from its bundle. A binary run outside a bundle, such as a debug
    /// build from `swift run`, has no `Info.plist` and says so.
    public static var current: BuildInfo {
        BuildInfo(infoDictionary: Bundle.main.infoDictionary ?? [:])
    }

    /// The app's that holds this executable, for a tool that ships inside it, in a folder
    /// directly under `Contents`, such as `Contents/Helpers/pr-inspector-ctl`. A symbolic link
    /// to the tool, such as one on the PATH, is followed first. It reads only the app's
    /// `Info.plist`. Outside an app it reports what `current` does outside a bundle.
    public static func enclosingApp(ofExecutable executable: URL) -> BuildInfo {
        let contents = executable.resolvingSymlinksInPath()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        guard contents.lastPathComponent == "Contents",
              let data = try? Data(contentsOf: contents.appending(path: "Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return BuildInfo(infoDictionary: [:]) }
        return BuildInfo(infoDictionary: info)
    }

    /// A fixed value for renders, so a render reads the same at every commit.
    public static let preview = BuildInfo(version: "0.1", build: "0", commit: "preview")

    /// "0.1 (4) · b41c422"
    public var summary: String { "\(version) (\(build)) · \(commit)" }

    /// "Version 0.1, build 4, commit b41c422"
    public var details: String { "Version \(version), build \(build), commit \(commit)" }
}
