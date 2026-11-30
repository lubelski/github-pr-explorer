import AppKit
import PRInspectorCore

/// Whether PR Inspector is running on this Mac, for `sync run` and MCP's `sync_run`, which leave
/// the syncing to the app when it is running with GitHub as its source. It asks the system for
/// running apps with the app's bundle identifier. It reads nothing from disk and writes nothing.
enum RunningApp {
    static func isRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: CommandLineTool.appBundleIdentifier).isEmpty
    }
}
