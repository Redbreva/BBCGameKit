import Foundation

/// Any persisted high-score entry that carries a numeric `score`.
public protocol BBCHighScoreRecord: Codable, Equatable, Sendable {
    var score: Int { get }
}

/// Standard high-score entry usable directly by games that store name, score, and optional level/stage.
public struct BBCHighScoreEntry: BBCHighScoreRecord {
    public let name: String
    public let score: Int
    public let level: Int?

    public init(name: String, score: Int, level: Int? = nil) {
        self.name = name
        self.score = score
        self.level = level
    }
}

/// Generic JSON-backed high-score store shared across BBCGameKit games.
///
/// Loads from `fileURL` if present and non-empty; otherwise seeds with `seed`.
/// Always keeps entries sorted by `sort` and capped at `maxEntries`.
public final class BBCHighScoreStore<Entry: BBCHighScoreRecord> {
    public private(set) var entries: [Entry]
    public let maxEntries: Int
    public let fileURL: URL?

    private let defaultHighest: Int
    private let seedEntries: [Entry]
    private let prettyPrint: Bool
    private let sortPredicate: (Entry, Entry) -> Bool

    public var highest: Int { entries.first?.score ?? defaultHighest }

    /// Standard Application Support location (`~/Library/Application Support/<appFolder>/<filename>`).
    public static func defaultURL(appFolder: String, filename: String = "highscores.json") -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(appFolder, isDirectory: true).appendingPathComponent(filename)
    }

    public init(
        fileURL: URL? = nil,
        maxEntries: Int = 10,
        defaultHighest: Int = 0,
        seed: [Entry] = [],
        prettyPrint: Bool = false,
        sort: @escaping (Entry, Entry) -> Bool = { $0.score > $1.score }
    ) {
        self.fileURL = fileURL
        self.maxEntries = max(1, maxEntries)
        self.defaultHighest = defaultHighest
        self.seedEntries = seed
        self.prettyPrint = prettyPrint
        self.sortPredicate = sort
        self.entries = Array(seed.sorted(by: sort).prefix(self.maxEntries))
        reload()
    }

    /// Reloads entries from `fileURL` if present and non-empty; otherwise resets to `seed`.
    public func reload() {
        if let fileURL,
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([Entry].self, from: data),
           !decoded.isEmpty {
            self.entries = Array(decoded.sorted(by: sortPredicate).prefix(self.maxEntries))
        } else {
            self.entries = Array(seedEntries.sorted(by: sortPredicate).prefix(self.maxEntries))
        }
    }

    /// Returns `true` if `score` is positive and beats the lowest retained entry (or table is not yet full).
    public func qualifies(_ score: Int) -> Bool {
        guard score > 0 else { return false }
        if entries.count < maxEntries { return true }
        return score > (entries.last?.score ?? 0)
    }

    /// Inserts `entry`, re-sorts, caps to `maxEntries`, persists atomically to JSON,
    /// and returns the resulting index (or `nil` if the entry fell below the cap).
    @discardableResult
    public func insert(_ entry: Entry) -> Int? {
        var next = entries
        next.append(entry)
        next.sort(by: sortPredicate)
        if next.count > maxEntries {
            next = Array(next.prefix(maxEntries))
        }
        entries = next
        save()
        return entries.firstIndex(of: entry)
    }

    /// Cleans player initials/names for storage and display.
    public static func sanitizeName(
        _ raw: String,
        maxLength: Int = 12,
        fallback: String = "AAA",
        uppercase: Bool = false,
        padToLength: Int? = nil
    ) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = fallback }
        if uppercase { s = s.uppercased() }
        s = String(s.prefix(max(1, maxLength)))
        if let pad = padToLength, s.count < pad {
            s = s.padding(toLength: pad, withPad: " ", startingAt: 0)
        }
        return s
    }

    public func save() {
        guard let fileURL else { return }
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        if prettyPrint {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        }
        if let data = try? encoder.encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
