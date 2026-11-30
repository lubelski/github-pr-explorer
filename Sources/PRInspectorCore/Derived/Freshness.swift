import Foundation

// MARK: Freshness

/// How old what the window shows is, from each section's provenance.
public struct Freshness: Sendable, Hashable {
    public struct Section: Sendable, Hashable {
        public var section: PullRequestSection
        public var source: DataSource
        public var age: TimeInterval
        /// False for a section the sync has not fetched yet. Its age means nothing then.
        public var isFetched = true
    }

    /// Oldest first, with sections not fetched yet first of all.
    public var sections: [Section]

    public init(provenance: Provenance, now: Date) {
        sections = PullRequestSection.allCases
            .map { Section(section: $0, source: provenance[$0].source, age: max(0, now.timeIntervalSince(provenance[$0].fetchedAt)),
                           isFetched: provenance[$0].isFetched) }
            .sorted { $0.age == $1.age ? $0.section.rawValue < $1.section.rawValue : $0.age > $1.age }
    }

    /// The oldest fetched section's age: everything fetched is at least this fresh.
    public var oldestAge: TimeInterval { sections.first(where: \.isFetched)?.age ?? 0 }

    /// The sections not fetched yet.
    public var unfetched: [PullRequestSection] { sections.filter { !$0.isFetched }.map(\.section) }

    /// "Synced 3 min ago", by the oldest section, so it never claims more than is true. When
    /// some sections are not fetched yet it says so instead.
    public var summary: String {
        if sections.allSatisfy({ !$0.isFetched }) { return "Not fetched yet" }
        if !unfetched.isEmpty { return "Details not fetched yet" }
        return "Synced \(RelativeAge.ago(oldestAge))"
    }

    /// One line per section, oldest first, such as "files: 3 min ago, local clone".
    public var details: [String] {
        sections.map { $0.isFetched ? "\($0.section.rawValue): \(RelativeAge.ago($0.age)), \($0.source.displayName)" : "\($0.section.rawValue): not fetched yet" }
    }
}

// MARK: Time

/// Short ages and durations.
public enum RelativeAge {
    /// "4 s ago", "12 min ago", "2 h ago", "3 d ago".
    public static func ago(_ seconds: TimeInterval) -> String {
        "\(short(seconds)) ago"
    }

    /// The age of `date` seen from `now`.
    public static func ago(_ date: Date, now: Date) -> String {
        ago(max(0, now.timeIntervalSince(date)))
    }

    /// "4 s", "12 min", "2 h", "3 d".
    public static func short(_ seconds: TimeInterval) -> String {
        let seconds = max(0, Int(seconds))
        if seconds < 60 { return "\(seconds) s" }
        if seconds < 3600 { return "\(seconds / 60) min" }
        if seconds < 86_400 { return "\(seconds / 3600) h" }
        return "\(seconds / 86_400) d"
    }

    /// "47 s", "6 min 12 s", "1 h 5 min".
    public static func duration(_ seconds: TimeInterval) -> String {
        let seconds = max(0, Int(seconds))
        if seconds < 60 { return "\(seconds) s" }
        if seconds < 3600 {
            let rest = seconds % 60
            return rest == 0 ? "\(seconds / 60) min" : "\(seconds / 60) min \(rest) s"
        }
        let rest = (seconds % 3600) / 60
        return rest == 0 ? "\(seconds / 3600) h" : "\(seconds / 3600) h \(rest) min"
    }
}
