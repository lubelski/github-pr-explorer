import AppKit
import PRInspectorCore
import SwiftUI

/// One description image, large: opened by a click on the image, or on its alt text when it is
/// not drawn. A drawn image fits the sheet. One that is not says why, and lists what is known:
/// its address, its asset ID, where images come from, and each step its fetch took. Copy
/// Details puts all of that on the clipboard as plain text, for passing on.
struct DescriptionImagePreview: View {
    let image: MarkdownImage
    let state: DescriptionImage?
    let steps: [String]
    let sourceName: String
    let build: BuildInfo
    var onDone: () -> Void = {}

    @Environment(\.gitHubOpener) private var opener

    static let idealSize = CGSize(width: 960, height: 760)

    var body: some View {
        VStack(spacing: 0) {
            picture
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .underPageBackgroundColor))
            Divider()
            ScrollView {
                details
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: isReady ? 150 : 300)
            Divider()
            HStack {
                Button("Copy Details") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(detailsText, forType: .string)
                }
                if let address = URL(string: image.url), address.scheme == "https" {
                    Button("Open in Browser") { opener.open(address) }
                        .help("Opens the image's address in the browser, where GitHub's sign-in applies")
                }
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(minWidth: 640, idealWidth: Self.idealSize.width, minHeight: 520, idealHeight: Self.idealSize.height)
    }

    private var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    @ViewBuilder private var picture: some View {
        switch state {
        case .ready(let picture, _):
            Image(nsImage: picture)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .padding(16)
                .accessibilityLabel(image.alt.isEmpty ? "Image" : image.alt)
        default:
            VStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.secondary)
                Text(headline)
                    .font(.system(size: 15, weight: .semibold))
                if let reason {
                    Text(reason)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 520)
                        .textSelection(.enabled)
                }
            }
            .padding(24)
        }
    }

    private var symbol: String {
        if case .failed = state { return "exclamationmark.triangle" }
        return "photo"
    }

    private var headline: String {
        switch state {
        case .ready: "Loaded"
        case .pending: "Loading the image…"
        case .failed: "This image could not be loaded"
        case nil: sourceName == "None" ? "Images are not fetched here" : "This image has not been asked for yet"
        }
    }

    private var reason: String? {
        switch state {
        case .failed(let reason): reason
        case nil where sourceName == "None": "Nothing fetches images in this mode, so it shows as its alt text."
        default: nil
        }
    }

    private var stateWords: String {
        switch state {
        case .ready(_, let size): "Loaded, \(Int(size.width)) × \(Int(size.height)) pixels"
        case .pending: "Loading"
        case .failed(let reason): "Failed: \(reason)"
        case nil: "Not asked for"
        }
    }

    /// Each fact as a label and its value, in the order shown and copied.
    private var facts: [(String, String)] {
        [
            ("Alt text", image.alt.isEmpty ? "(none)" : image.alt),
            ("Address", image.url),
            ("Asset ID", image.assetID ?? "(none: not a GitHub upload)"),
            ("Size asked", [image.width.map { "width \($0)" }, image.height.map { "height \($0)" }].compactMap { $0 }.joined(separator: ", ").nonEmpty ?? "(none)"),
            ("State", stateWords),
            ("Images from", sourceName),
            ("App", "PR Inspector \(build.version) (\(build.build)), \(build.commit)"),
        ]
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                ForEach(facts, id: \.0) { label, value in
                    GridRow {
                        Text(label.uppercased())
                            .font(.system(size: 9.5, weight: .semibold))
                            .kerning(0.3)
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.leading)
                        Text(value)
                            .font(.system(size: 12))
                            .textSelection(.enabled)
                            .lineLimit(3)
                            .truncationMode(.middle)
                    }
                }
            }
            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("WHAT HAPPENED")
                        .font(.system(size: 9.5, weight: .semibold))
                        .kerning(0.3)
                        .foregroundStyle(.secondary)
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        Text("\(index + 1). \(step)")
                            .font(.system(size: 12))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// What Copy Details puts on the clipboard. It holds no signed address: the steps name
    /// hosts and statuses only.
    var detailsText: String {
        var lines = ["Description image"]
        lines += facts.map { "\($0.0): \($0.1)" }
        if !steps.isEmpty {
            lines.append("What happened:")
            lines += steps.enumerated().map { "  \($0.offset + 1). \($0.element)" }
        }
        return lines.joined(separator: "\n")
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
