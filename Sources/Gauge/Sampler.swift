import Foundation

/// Day-one usage sampler for Gauge.
///
/// Appends one JSON line per refresh to
/// `~/Library/Application Support/Gauge/usage-history.jsonl`, capturing the key
/// usage percentages and reset timestamps from a freshly built ``GaugeCard``.
/// The intent is to accumulate a longitudinal record from day one so the
/// deferred "Subscription Utilization" chart has historical data to draw on
/// later. There is no UI; this is purely a write-behind log.
///
/// Every operation is best-effort: any I/O failure is silently ignored so the
/// sampler can never disrupt a refresh. Writes are serialized through a shared
/// actor instance, and old lines (older than ``retentionDays``) are pruned on
/// each write to keep the file bounded.
actor GaugeHistorySampler {
    /// Lines older than this many days are dropped on every write.
    static let retentionDays = 60

    /// Shared serialized writer. All ``record(card:now:)`` calls funnel through
    /// this single actor so concurrent refreshes can never interleave a write.
    private static let shared = GaugeHistorySampler()

    private let fileManager = FileManager.default

    /// One captured sample, serialized as a single JSON line.
    ///
    /// Optional usage fields are omitted from the encoded line when absent so a
    /// missing bar is distinguishable from a present-but-zero bar.
    private struct Sample: Encodable {
        let accountID: String
        let capturedAt: Date
        let session: Double?
        let weekly: Double?
        let sonnet: Double?
        let sessionResetsAt: Date?
        let weeklyResetsAt: Date?
        let sonnetResetsAt: Date?
    }

    /// Records a sample derived from `card` captured at `now`.
    ///
    /// Fire-and-forget: returns immediately and performs the append on the
    /// shared sampler actor. Cards carrying an error are skipped, since their
    /// bars do not represent a real usage reading.
    ///
    /// - Parameters:
    ///   - card: The freshly built card to sample.
    ///   - now: The capture timestamp (injectable for testing).
    static func record(card: GaugeCard, now: Date = Date()) {
        guard card.error == nil else { return }
        let sample = self.sample(from: card, now: now)
        Task { await Self.shared.append(sample) }
    }

    /// Builds a ``Sample`` from a card by pulling the session/weekly/sonnet bars
    /// out by their stable contract identifiers.
    private static func sample(from card: GaugeCard, now: Date) -> Sample {
        let session = card.bars.first { $0.id == "session" }
        let weekly = card.bars.first { $0.id == "weekly" }
        let sonnet = card.bars.first { $0.id == "sonnet" }
        return Sample(
            accountID: card.accountID,
            capturedAt: now,
            session: session?.usedPercent,
            weekly: weekly?.usedPercent,
            sonnet: sonnet?.usedPercent,
            sessionResetsAt: session?.resetsAt,
            weeklyResetsAt: weekly?.resetsAt,
            sonnetResetsAt: sonnet?.resetsAt)
    }

    /// Appends one encoded sample line to the history file, creating the
    /// directory if needed and pruning expired lines first. All failures are
    /// swallowed.
    private func append(_ sample: Sample) {
        guard let url = Self.historyFileURL() else { return }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let lineData = try? encoder.encode(sample),
              let line = String(data: lineData, encoding: .utf8)
        else { return }

        let directory = url.deletingLastPathComponent()
        try? self.fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let retained = self.retainedLines(at: url, now: sample.capturedAt)
        var contents = retained.joined(separator: "\n")
        if !contents.isEmpty {
            contents += "\n"
        }
        contents += line + "\n"

        try? contents.data(using: .utf8)?.write(to: url, options: [.atomic])
    }

    /// Reads existing lines and returns only those captured within the retention
    /// window. Lines that cannot be parsed for a timestamp are kept so a single
    /// malformed entry never silently discards history.
    private func retainedLines(at url: URL, now: Date) -> [String] {
        guard let existing = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let cutoff = now.addingTimeInterval(-Double(Self.retentionDays) * 86400)

        let parser = JSONDecoder()
        parser.dateDecodingStrategy = .iso8601

        return existing
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { rawLine in
                guard let capturedAt = Self.capturedAt(of: rawLine, using: parser) else {
                    // Unparseable timestamp: keep the line rather than lose data.
                    return true
                }
                return capturedAt >= cutoff
            }
    }

    /// Extracts the `capturedAt` timestamp from a stored JSON line, if present.
    private static func capturedAt(of rawLine: String, using decoder: JSONDecoder) -> Date? {
        struct TimestampOnly: Decodable {
            let capturedAt: Date
        }
        guard let data = rawLine.data(using: .utf8),
              let parsed = try? decoder.decode(TimestampOnly.self, from: data)
        else { return nil }
        return parsed.capturedAt
    }

    /// Resolves `~/Library/Application Support/Gauge/usage-history.jsonl`.
    private static func historyFileURL() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return base
            .appendingPathComponent("Gauge", isDirectory: true)
            .appendingPathComponent("usage-history.jsonl", isDirectory: false)
    }
}
