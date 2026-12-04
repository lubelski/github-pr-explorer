import AppKit
import ImageIO
import Observation
import PRInspectorCore

/// One image in a description, as the description draws it. No entry at all means nothing
/// has been asked for yet, and the image draws as its alt text, as `pending` does.
enum DescriptionImage: Equatable {
    /// Asked for and not here yet.
    case pending
    /// Could not be had. The text says why, for the image's help.
    case failed(String)
    /// Here, with its size in pixels, which sets the room it takes before it is drawn.
    case ready(NSImage, pixelSize: CGSize)
}

/// The images descriptions draw, by `MarkdownImage.key`, and the one way a description asks
/// for more.
///
/// A description that shows images asks for the ones with no entry, with `want`. That is a
/// request, never a fetch: whatever the source is decides what to do, and sets each image's
/// entry as it goes. In mock mode the source draws placeholders. With no source, as in renders
/// and before images are fetched from GitHub, nothing is asked and images draw as their alt
/// text.
@MainActor
@Observable
final class DescriptionImageLibrary {
    private(set) var images: [String: DescriptionImage] = [:]
    /// What happened to each image, step by step, for the preview's details.
    private(set) var steps: [String: [String]] = [:]
    /// Where images come from now, in words: "GitHub", "Mock placeholders" or "None".
    private(set) var sourceName = "None"
    /// Told which images a pull request's description wants that have no entry.
    @ObservationIgnored private var source: ((PullRequest.ID, [MarkdownImage]) -> Void)?

    init(images: [String: DescriptionImage] = [:]) {
        self.images = images
    }

    /// Asks for the images in `wanted` that have no entry. Each is marked pending first, so a
    /// second ask while one is in flight asks for nothing.
    func want(_ wanted: [MarkdownImage], for id: PullRequest.ID) {
        guard let source else { return }
        let missing = wanted.filter { images[$0.key] == nil }
        guard !missing.isEmpty else { return }
        let time = Date().formatted(date: .omitted, time: .standard)
        for image in missing {
            images[image.key] = .pending
            steps[image.key] = ["Asked for by the description at \(time), from \(sourceName)."]
        }
        source(id, missing)
    }

    func set(_ image: DescriptionImage?, for key: String, steps more: [String] = []) {
        images[key] = image
        steps[key, default: []].append(contentsOf: more)
    }

    /// Changes where images come from, and forgets every image the last source gave.
    func use(_ source: ((PullRequest.ID, [MarkdownImage]) -> Void)?, named name: String) {
        self.source = source
        sourceName = source == nil ? "None" : name
        images = [:]
        steps = [:]
    }

    /// The mock world's images: a drawn placeholder for each, at once.
    func useMockPlaceholders() {
        use({ [weak self] _, wanted in
            for image in wanted {
                self?.set(MockDescriptionImages.placeholder(for: image), for: image.key, steps: ["Drew a placeholder: mock data has no image files."])
            }
        }, named: "Mock placeholders")
    }
}

/// Placeholder pictures for the mock world's images, which have no file behind them. Each is a
/// plain drawing of a window, in a color chosen from its address, so two images differ and the
/// same image looks the same on every run.
@MainActor
enum MockDescriptionImages {
    /// The size in pixels when the `<img>` tag gives none: a wide screenshot.
    static let standardPixelSize = CGSize(width: 1200, height: 675)

    static func placeholder(for image: MarkdownImage) -> DescriptionImage {
        let size = pixelSize(for: image)
        guard let picture = draw(size: size, seed: seed(image.url)) else { return .failed("The placeholder could not be drawn.") }
        return .ready(picture, pixelSize: size)
    }

    /// The `<img>` tag's size where it gives one, keeping the standard shape for a side it
    /// leaves out.
    static func pixelSize(for image: MarkdownImage) -> CGSize {
        let ratio = standardPixelSize.height / standardPixelSize.width
        switch (image.width, image.height) {
        case let (width?, height?): return CGSize(width: width, height: height)
        case let (width?, nil): return CGSize(width: CGFloat(width), height: (CGFloat(width) * ratio).rounded())
        case let (nil, height?): return CGSize(width: (CGFloat(height) / ratio).rounded(), height: CGFloat(height))
        case (nil, nil): return standardPixelSize
        }
    }

    /// A number from the address that is the same on every run, unlike `hashValue`.
    private static func seed(_ text: String) -> Int {
        text.utf8.reduce(5381) { ($0 &* 33 &+ Int($1)) & 0x7fff_ffff }
    }

    private static let tints: [NSColor] = [
        NSColor(srgbRed: 0.36, green: 0.52, blue: 0.86, alpha: 1),
        NSColor(srgbRed: 0.30, green: 0.66, blue: 0.56, alpha: 1),
        NSColor(srgbRed: 0.85, green: 0.55, blue: 0.30, alpha: 1),
        NSColor(srgbRed: 0.62, green: 0.45, blue: 0.82, alpha: 1),
    ]

    private static func draw(size: CGSize, seed: Int) -> NSImage? {
        let width = max(Int(size.width), 1), height = max(Int(size.height), 1)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { return nil }
        let tint = tints[seed % tints.count]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let w = CGFloat(width), h = CGFloat(height)
        let unit = max(min(w, h) / 40, 2)
        NSColor(white: 0.97, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        // A title bar, a sidebar, and rows of content, so it reads as a screenshot.
        tint.withAlphaComponent(0.85).setFill()
        NSRect(x: 0, y: h - unit * 3, width: w, height: unit * 3).fill()
        tint.withAlphaComponent(0.18).setFill()
        NSRect(x: 0, y: 0, width: w * 0.22, height: h - unit * 3).fill()
        var y = h - unit * 6
        var row = 0
        while y > unit * 2 {
            let length = (0.35 + 0.4 * CGFloat((seed / (row + 1)) % 7) / 7) * (w * 0.7)
            NSColor(white: 0.80, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: w * 0.26, y: y, width: length, height: unit), xRadius: unit / 2, yRadius: unit / 2).fill()
            y -= unit * 2.5
            row += 1
        }
        NSColor(white: 0.85, alpha: 1).setStroke()
        NSBezierPath(rect: NSRect(x: 0.5, y: 0.5, width: w - 1, height: h - 1)).stroke()
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: w, height: h))
        image.addRepresentation(bitmap)
        return image
    }
}

/// Reads a stored image for drawing, off the main thread. A large file is read at most
/// `maxPixels` on its longer side, which is more than a description's column needs on a Retina
/// display, so a very large screenshot does not hold its full size in memory.
enum DescriptionImageLoading {
    static let maxPixels = 3000

    static func load(_ file: URL) async -> NSImage? {
        await Task.detached(priority: .userInitiated) { () -> NSImage? in
            guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                  ] as CFDictionary)
            else { return nil }
            return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        }.value
    }
}
