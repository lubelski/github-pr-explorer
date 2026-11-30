import AppKit
import PRInspectorCore

// `--render-previews <folder> [state ...]` draws the window's states to PNG files and quits,
// without starting the app: no window on screen, no menu bar, no focus.
let arguments = CommandLine.arguments
if arguments.contains(PreviewRenderer.argument) {
    let status = MainActor.assumeIsolated { PreviewRenderer.run(arguments: arguments) }
    exit(status)
}

// The app itself: the one place, with pr-inspector-ctl's main, that opts in to the real
// ~/Library/Application Support. Renders above never do, nor does any test. See `SupportFolder`.
SupportFolder.useTheRealFolder()
PRInspectorApp.main()
