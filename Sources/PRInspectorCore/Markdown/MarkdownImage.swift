import Foundation

/// One image in a pull request body, from `![alt](url)` or an HTML `<img>` tag.
///
/// `width` and `height` are what an `<img>` tag asks for, in points, when it gives a number.
/// GitHub's uploader writes `<img width="…" alt="…" src="…">`, so a body often has a width
/// and no height.
public struct MarkdownImage: Sendable, Hashable {
    public var alt: String
    public var url: String
    public var width: Int?
    public var height: Int?

    public init(alt: String, url: String, width: Int? = nil, height: Int? = nil) {
        self.alt = alt
        self.url = url
        self.width = width
        self.height = height
    }

    /// What the image is known by in the image cache: GitHub's asset ID when the address has
    /// one, so the same upload is one entry whichever address names it, and the address
    /// otherwise.
    public var key: String { assetID ?? url }

    /// The UUID GitHub gives an uploaded file, read from any of the addresses it uses for it:
    /// `github.com/user-attachments/assets/<uuid>`, and
    /// `private-user-images.githubusercontent.com/<user>/<number>-<uuid>.<ext>?jwt=…`, which is
    /// what GitHub's rendered HTML gives for the same file. Nil for any other address.
    public var assetID: String? { Self.assetID(in: url) }

    public static func assetID(in address: String) -> String? {
        guard let url = URL(string: address), let host = url.host()?.lowercased() else { return nil }
        let parts = url.path().split(separator: "/").map(String.init)
        switch host {
        case "github.com":
            guard parts.count == 3, parts[0] == "user-attachments", parts[1] == "assets" else { return nil }
            return uuid(parts[2])
        case "private-user-images.githubusercontent.com", "user-images.githubusercontent.com":
            guard let last = parts.last else { return nil }
            let name = last.split(separator: ".").first.map(String.init) ?? last
            // `<number>-<uuid>`: the UUID is the last 36 characters.
            guard name.count >= 36 else { return nil }
            return uuid(String(name.suffix(36)))
        default:
            return nil
        }
    }

    private static func uuid(_ text: String) -> String? {
        UUID(uuidString: text) == nil ? nil : text.lowercased()
    }
}

extension MarkdownImage {
    /// Every image in a line made only of images and the HTML around them: `![a](x) ![b](y)`,
    /// or `<p align="center"><img src="x"><img src="y"></p>`. Nil when the line has anything
    /// else in it, such as words, so it is read as text.
    static func onlyImages(in line: String) -> [MarkdownImage]? {
        var rest = Substring(line)
        var images: [MarkdownImage] = []
        while true {
            rest = rest.drop { $0.isWhitespace }
            if rest.isEmpty { break }
            if rest.hasPrefix("![") {
                guard let (image, after) = markdownImage(rest) else { return nil }
                images.append(image)
                rest = after
            } else if rest.hasPrefix("<") {
                guard let close = rest.firstIndex(of: ">") else { return nil }
                let tag = rest[rest.startIndex...close]
                if let image = htmlImage(tag) {
                    images.append(image)
                } else if !isWrapper(tag) {
                    return nil
                }
                rest = rest[rest.index(after: close)...]
            } else {
                return nil
            }
        }
        return images.isEmpty ? nil : images
    }

    /// `![alt](url)` or `![alt](url "title")` at the start of `text`, and what follows it.
    private static func markdownImage(_ text: Substring) -> (MarkdownImage, Substring)? {
        guard let altEnd = text.range(of: "](") else { return nil }
        let alt = text[text.index(text.startIndex, offsetBy: 2)..<altEnd.lowerBound]
        guard !alt.contains("]"), let close = text[altEnd.upperBound...].firstIndex(of: ")") else { return nil }
        var target = text[altEnd.upperBound..<close].trimmingCharacters(in: .whitespaces)
        if let space = target.firstIndex(of: " ") { target = String(target[..<space]) }
        if target.hasPrefix("<"), target.hasSuffix(">") { target = String(target.dropFirst().dropLast()) }
        guard !target.isEmpty else { return nil }
        return (MarkdownImage(alt: String(alt), url: target), text[text.index(after: close)...])
    }

    /// An `<img …>` tag, read for its `src`, `alt`, `width` and `height`.
    static func htmlImage(_ tag: Substring) -> MarkdownImage? {
        guard tag.lowercased().hasPrefix("<img") else { return nil }
        let attributes = attributes(of: tag)
        guard let source = attributes["src"], !source.isEmpty else { return nil }
        return MarkdownImage(alt: attributes["alt"] ?? "", url: source,
                             width: attributes["width"].flatMap { Int($0) },
                             height: attributes["height"].flatMap { Int($0) })
    }

    /// One attribute of an HTML tag, such as `data-canonical-src`, or nil.
    static func attribute(_ name: String, of tag: Substring) -> String? {
        attributes(of: tag)[name.lowercased()]
    }

    /// Tags that may stand around images on a line without making it text.
    private static func isWrapper(_ tag: Substring) -> Bool {
        let name = tag.dropFirst().drop { $0 == "/" }.prefix { $0.isLetter }.lowercased()
        return ["p", "a", "div", "span", "br", "picture", "source", "center"].contains(name)
    }

    /// The attributes of an HTML tag, names in lower case, values with the common entities
    /// decoded. Quoted with double or single quotes, or not quoted.
    private static func attributes(of tag: Substring) -> [String: String] {
        var result: [String: String] = [:]
        var rest = tag.dropFirst().drop { $0.isLetter }
        while true {
            rest = rest.drop { $0.isWhitespace || $0 == "/" }
            let name = rest.prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
            guard !name.isEmpty else { break }
            rest = rest.dropFirst(name.count).drop { $0.isWhitespace }
            guard rest.first == "=" else {
                result[name.lowercased()] = ""
                continue
            }
            rest = rest.dropFirst().drop { $0.isWhitespace }
            let value: Substring
            if let quote = rest.first, quote == "\"" || quote == "'" {
                let body = rest.dropFirst()
                let end = body.firstIndex(of: quote) ?? body.endIndex
                value = body[..<end]
                rest = end < body.endIndex ? body[body.index(after: end)...] : body[end...]
            } else {
                value = rest.prefix { !$0.isWhitespace && $0 != ">" }
                rest = rest.dropFirst(value.count)
            }
            result[name.lowercased()] = decodeEntities(String(value))
        }
        return result
    }

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
