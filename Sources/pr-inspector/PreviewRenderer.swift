import AppKit
import PRInspectorCore
import SwiftUI

/// `--render-previews <folder> [state ...]`: draws named states of the window to PNG files
/// and quits, without ever putting a window on screen. No Dock icon, no menu bar, no focus,
/// and no Screen Recording permission, so an agent can run it without asking the owner.
/// `scripts/render-previews.sh` runs it.
///
/// Each state is the real window, built the way the app builds it, with the mock world's index
/// and a model set to that state. Every state is drawn in light and in dark. The states are in
/// `ListAndDetailsPreviews`, `PullRequestWindowPreviews`, the Settings previews, and
/// `HardCasePreviews`, which draws both windows against the hard set.
@MainActor
enum PreviewRenderer {
    static let argument = SupportFolder.renderPreviewsArgument

    static func run(arguments: [String]) -> Int32 {
        guard let index = arguments.firstIndex(of: argument) else { return 2 }
        if arguments.contains("--list") {
            for state in drawables() { print(state.name) }
            return 0
        }
        guard index + 1 < arguments.count else {
            FileHandle.standardError.write(Data("\(argument) needs an output folder.\n".utf8))
            return 2
        }
        let folder = URL(filePath: (arguments[index + 1] as NSString).expandingTildeInPath, directoryHint: .isDirectory)
        var appearances: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
        if let flag = arguments.firstIndex(of: "--appearances"), flag + 1 < arguments.count {
            let wanted = arguments[flag + 1].split(separator: ",").map(String.init)
            appearances = appearances.filter { wanted.contains($0.0) }
        }
        let named = Set(arguments.dropFirst(index + 2).filter { !$0.hasPrefix("--") && !$0.contains(",") && $0 != "light" && $0 != "dark" })
        let chosen = drawables().filter { state in named.isEmpty || named.contains { Self.name(state.name, matches: $0) } }
        // The Settings states fill temporary configuration folders, removed when done.
        defer { SettingsPreviews.removeFolders() }
        let unknown = named.filter { wanted in !chosen.contains { Self.name($0.name, matches: wanted) } }
        if !unknown.isEmpty {
            FileHandle.standardError.write(Data("Unknown states: \(unknown.sorted().joined(separator: ", ")). --list lists them.\n".utf8))
            return 2
        }

        NSApplication.shared.setActivationPolicy(.prohibited)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            FileHandle.standardError.write(Data("Could not create \(folder.path): \(error.localizedDescription)\n".utf8))
            return 1
        }
        var failed = false
        for state in chosen {
            for (look, appearance) in appearances {
                let url = folder.appending(path: "\(state.name)-\(look).png")
                let started = Date()
                guard let image = draw(state.view(), size: state.size, measuresLeastSize: state.measuresLeastSize, appearance: appearance),
                      let png = image.representation(using: .png, properties: [:])
                else {
                    FileHandle.standardError.write(Data("Could not render \(state.name) in \(look)\n".utf8))
                    failed = true
                    continue
                }
                do {
                    try png.write(to: url)
                    print("rendered \(url.path) in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
                } catch {
                    FileHandle.standardError.write(Data("Could not write \(url.path): \(error.localizedDescription)\n".utf8))
                    failed = true
                }
            }
        }
        return failed ? 1 : 0
    }

    /// True when `wanted` is the state's name, or a pattern that matches it, where `*` stands
    /// for any run of characters, such as `hard-*-main-least`.
    static func name(_ name: String, matches wanted: String) -> Bool {
        guard wanted.contains("*") else { return name == wanted }
        return fnmatch(wanted, name, 0) == 0
    }

    /// Draws a view in a titled window that is never ordered in, title bar included.
    private static func draw(_ view: some View, size: CGSize, measuresLeastSize: Bool = false,
                             appearance: NSAppearance.Name) -> NSBitmapImageRep? {
        let root = view
            .environment(\.isRenderingPreview, true)
            .frame(width: measuresLeastSize ? nil : size.width, height: measuresLeastSize ? nil : size.height)
            .frame(maxWidth: measuresLeastSize ? .infinity : nil, maxHeight: measuresLeastSize ? .infinity : nil)
        let hosting = NSHostingView(rootView: root)
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        // Give SwiftUI a moment to lay out, apply the title bar, and fill the lazy stacks.
        for _ in 0..<6 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        }
        if measuresLeastSize {
            // What the app's window does when it works out its minimum size: the content is
            // asked for its size with nothing proposed, so it is laid out at its least width.
            _ = hosting.fittingSize
            for _ in 0..<3 {
                hosting.layoutSubtreeIfNeeded()
                RunLoop.current.run(until: Date().addingTimeInterval(0.08))
            }
        }
        // The frame view holds the title bar and the content, so the image is the whole window.
        guard let frame = hosting.superview else { return nil }
        frame.layoutSubtreeIfNeeded()
        frame.displayIfNeeded()
        let bounds = frame.bounds
        guard bounds.width > 0, let rep = frame.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        frame.cacheDisplay(in: bounds, to: rep)
        window.contentView = nil
        return rep
    }

    /// Every state the renderer can draw: the main window's, the pull request window's,
    /// Settings', the lists', the columns', then the hard set's.
    static func drawables() -> [SettingsPreviews.State] {
        ListAndDetailsPreviews.states() + PullRequestWindowPreviews.states()
            + SettingsPreviews.states() + SavedFilterPreviews.states() + ListColumnsPreviews.states()
            + HardCasePreviews.states()
    }
}
