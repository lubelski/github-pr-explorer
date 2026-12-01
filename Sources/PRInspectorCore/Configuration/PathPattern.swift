import Foundation

/// A pattern for the paths of a repository's files, as a kind of file in `file-kinds.json`
/// writes them. It reads as `.gitignore` and CODEOWNERS patterns do:
///
/// - `*` is any run of characters inside one folder or name, `?` is one character.
/// - `**` as a whole part of the path is any number of folders: `**/tests/**` is every file in
///   a folder named `tests`, at any depth. At the end, `docs/**` is everything inside `docs`.
/// - `{a,b}` is either: `*.{md,mdx}`.
/// - A pattern with no `/` is matched against the file's name, in any folder: `*.md`. A pattern
///   with a `/` is matched against the whole path from the top of the repository: `docs/**`.
/// - Letters match whatever their case, unless the pattern has a capital letter: then case
///   counts, so `*Tests.swift` does not match `Contests.swift` (as `ripgrep --smart-case` does).
public struct PathPattern: Sendable, Hashable, CustomStringConvertible {
    /// The pattern as written.
    public let text: String
    /// True when the pattern has no `/`, so it is matched against the file's name alone.
    let matchesName: Bool
    /// True when the pattern has no capital letter.
    let ignoresCase: Bool
    /// One sequence for each alternative its braces spell out.
    let alternatives: [Alternative]

    /// The most alternatives one pattern's braces may spell out.
    public static let mostAlternatives = 4096

    enum Token: Sendable, Hashable {
        case literal([Unicode.Scalar])
        /// `*`: any run of characters, none of them `/`.
        case star
        /// `?`: one character, not `/`.
        case one
        /// `**/`: nothing, or any folders, each with its `/`.
        case anyFolders
        /// `**` at the end: one or more characters, `/` among them.
        case everything
    }

    struct Alternative: Sendable, Hashable {
        var tokens: [Token]
        /// What a match must end with, when the pattern ends in plain text, checked first.
        var suffix: [Unicode.Scalar]
    }

    public var description: String { text }

    public init(_ text: String) throws(PathPatternError) {
        self.text = text
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { throw PathPatternError("is empty") }
        guard text.trimmingCharacters(in: .whitespaces) == text else {
            throw PathPatternError("starts or ends with a space. Take it out")
        }
        ignoresCase = !text.contains { $0.isUppercase }
        var body = ignoresCase ? text.lowercased() : text
        // A leading `/` says the path is from the top, which a `/` anywhere says already.
        let anchored = body.hasPrefix("/")
        if anchored { body.removeFirst() }
        // `docs/` is everything inside `docs`.
        if body.hasSuffix("/") { body += "**" }
        guard !body.isEmpty else { throw PathPatternError("names no file") }
        let isName = !anchored && !body.contains("/")
        matchesName = isName
        guard !body.contains("//") else { throw PathPatternError("has an empty folder name, //") }
        let spelled = try Self.expand(body)
        alternatives = spelled.map { Self.alternative(from: $0, isPath: !isName) }
    }

    /// Whether the file at `path`, such as `app/checkout/Form.test.tsx`, matches.
    public func matches(_ path: String) -> Bool {
        let subject = matchesName ? String(path.split(separator: "/").last ?? Substring(path)) : path
        return matches(prepared: Array((ignoresCase ? subject.lowercased() : subject).unicodeScalars))
    }

    /// `subject` already cut to the name when the pattern matches names, and lowercased when
    /// it ignores case.
    func matches(prepared subject: [Unicode.Scalar]) -> Bool {
        for alternative in alternatives {
            if !alternative.suffix.isEmpty, !subject.ends(with: alternative.suffix) { continue }
            if Self.match(alternative.tokens, 0, subject, 0) { return true }
        }
        return false
    }

    // MARK: Reading a pattern

    /// The pattern with its braces spelled out: `*.{md,mdx}` is `*.md` and `*.mdx`.
    static func expand(_ text: String) throws(PathPatternError) -> [String] {
        let characters = Array(text)
        var position = 0
        let results = try expandSequence(characters, &position, insideBraces: false)
        if position < characters.count { throw PathPatternError("has a } with no { before it") }
        return results
    }

    /// Reads up to the end, or inside braces up to a `,` or `}`, which it leaves unread.
    private static func expandSequence(_ characters: [Character], _ position: inout Int, insideBraces: Bool) throws(PathPatternError) -> [String] {
        var results = [""]
        while position < characters.count {
            let character = characters[position]
            if insideBraces && (character == "," || character == "}") { break }
            if character == "}" { throw PathPatternError("has a } with no { before it") }
            if character == "{" {
                position += 1
                var choices: [String] = []
                while true {
                    choices += try expandSequence(characters, &position, insideBraces: true)
                    guard position < characters.count else { throw PathPatternError("has a { with no } after it") }
                    if characters[position] == "}" { position += 1; break }
                    position += 1   // a comma
                }
                guard results.count * choices.count <= mostAlternatives else {
                    throw PathPatternError("spells out more than \(mostAlternatives) alternatives. Split it into several patterns")
                }
                results = results.flatMap { start in choices.map { start + $0 } }
            } else {
                results = results.map { $0 + String(character) }
                position += 1
            }
        }
        return results
    }

    static func alternative(from text: String, isPath: Bool) -> Alternative {
        var tokens: [Token] = []
        func append(_ token: Token) {
            if case .literal(let next) = token, case .literal(let last)? = tokens.last {
                tokens[tokens.count - 1] = .literal(last + next)
            } else {
                tokens.append(token)
            }
        }
        func appendPart(_ part: Substring) {
            for scalar in part.unicodeScalars {
                switch scalar {
                // `**` inside a name is two stars, which is one.
                case "*": if tokens.last != .star { append(.star) }
                case "?": append(.one)
                default: append(.literal([scalar]))
                }
            }
        }
        if isPath {
            let parts = text.split(separator: "/", omittingEmptySubsequences: false)
            for (index, part) in parts.enumerated() {
                let isLast = index == parts.count - 1
                if part == "**" {
                    append(isLast ? .everything : .anyFolders)
                } else {
                    appendPart(part)
                    if !isLast { append(.literal(["/"])) }
                }
            }
        } else {
            appendPart(Substring(text))
        }
        var suffix: [Unicode.Scalar] = []
        if case .literal(let last)? = tokens.last { suffix = last }
        return Alternative(tokens: tokens, suffix: suffix)
    }

    // MARK: Matching

    private static func match(_ tokens: [Token], _ t: Int, _ text: [Unicode.Scalar], _ i: Int) -> Bool {
        guard t < tokens.count else { return i == text.count }
        switch tokens[t] {
        case .literal(let literal):
            guard text.count - i >= literal.count else { return false }
            for offset in 0..<literal.count where text[i + offset] != literal[offset] { return false }
            return match(tokens, t + 1, text, i + literal.count)
        case .one:
            guard i < text.count, text[i] != "/" else { return false }
            return match(tokens, t + 1, text, i + 1)
        case .star:
            var end = i
            while true {
                if match(tokens, t + 1, text, end) { return true }
                guard end < text.count, text[end] != "/" else { return false }
                end += 1
            }
        case .anyFolders:
            if match(tokens, t + 1, text, i) { return true }
            var position = i
            while position < text.count {
                if text[position] == "/", match(tokens, t + 1, text, position + 1) { return true }
                position += 1
            }
            return false
        case .everything:
            guard i < text.count else { return false }
            if t + 1 == tokens.count { return true }
            for end in (i + 1)...text.count where match(tokens, t + 1, text, end) { return true }
            return false
        }
    }
}

/// Why a path pattern cannot be read, as the end of a sentence that names it.
public struct PathPatternError: Error, Sendable, Hashable {
    public var problem: String
    public init(_ problem: String) { self.problem = problem }
}

extension Array where Element == Unicode.Scalar {
    func ends(with suffix: [Unicode.Scalar]) -> Bool {
        guard count >= suffix.count else { return false }
        return self[(count - suffix.count)...].elementsEqual(suffix)
    }
}
