//
//  AgentActivityFeed.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Model and parser for the local activity feed: a user-chosen folder where
//  small optional "modules" (Claude Code hooks, Codex `notify`, a limits or
//  GitHub poller, ...) drop one JSON file each. The app knows nothing about
//  any particular company or service; it only renders these records. Only
//  state is shown — tool, project folder, status, percentages — never
//  prompts, output or file contents.
//
//  Record kinds (one file per record, `<id>.json`, at most 4 KB):
//
//    activity  {"v":1,"kind":"activity","source":"claude-code",
//               "project":"my-app","state":"waiting","updatedAt":"…"}
//               state: running | waiting | done | error
//               optional "aliveAt": last sign of life while running
//               optional "origin": {"apps":["/Applications/X.app","id"],
//               "tab":"tty:ttys003","folder":"/…/my-app"}, to go back to it
//    quota     {"v":1,"kind":"quota","source":"codex","label":"Weekly",
//               "usedPercent":72,"resetsAt":"…","updatedAt":"…"}
//    balance   {"v":1,"kind":"balance","source":"openrouter","label":"Credits",
//               "remaining":12.4,"unit":"USD","updatedAt":"…"}
//               for services that count credits or money instead of a share
//    approval  {"v":1,"kind":"approval","source":"claude-code",
//               "project":"my-app","summary":"Bash: npm test",
//               "expiresAt":"…","updatedAt":"…"}
//
//  `kind` defaults to "activity". Dates are ISO 8601 or epoch seconds.
//  An approval is answered by the app writing `<id>.decision` next to it
//  (see AgentActivityFeedMonitor); the module waiting on it reads that.
//
//  Foundation only, so it can be unit-tested without the app.
//

import Foundation

enum AgentActivityState: String, Codable, Sendable, CaseIterable {
    case running
    case waiting
    case done
    case error
}

struct AgentActivity: Identifiable, Equatable, Sendable {
    /// File name without extension; one activity per file.
    let id: String
    let source: String
    let project: String
    let state: AgentActivityState
    /// When this state began.
    let updatedAt: Date
    /// Last sign of life of an agent that keeps working, if its module sends any.
    var aliveAt: Date?
    /// Where it runs, if its module says so.
    var origin: AgentOrigin?

    var lastSignOfLife: Date { max(updatedAt, aliveAt ?? .distantPast) }

    /// Short human label for the source, e.g. "Claude" or "Codex".
    var sourceDisplayName: String { Self.displayName(for: source) }

    static func displayName(for source: String) -> String {
        AgentProviderCatalog.name(for: source)
    }
}

/// Usage of a plan limit, e.g. "Weekly 72 %".
struct QuotaReading: Identifiable, Equatable, Sendable {
    let id: String
    let source: String
    let label: String
    let usedPercent: Double
    let resetsAt: Date?
    let updatedAt: Date
}

/// What is left on an account that has no percentage, e.g. "12.40 USD".
struct BalanceReading: Identifiable, Equatable, Sendable {
    let id: String
    let source: String
    let label: String
    let remaining: Double
    /// A currency code, or a word such as "credits". May be empty.
    let unit: String
    let updatedAt: Date
}

/// A module asking the user to allow or deny something (e.g. a tool call).
struct ApprovalRequest: Identifiable, Equatable, Sendable {
    let id: String
    let source: String
    let project: String
    let summary: String
    let expiresAt: Date
    let updatedAt: Date
}

enum ApprovalDecision: String, Sendable {
    case allow
    case deny
}

enum FeedItem: Equatable, Sendable {
    case activity(AgentActivity)
    case quota(QuotaReading)
    case balance(BalanceReading)
    case approval(ApprovalRequest)
}

enum AgentActivityFeed {
    static let schemaVersion = 1
    static let maximumFileSize = 4 * 1024
    static let maximumSourceLength = 24
    static let maximumProjectLength = 40
    static let maximumLabelLength = 24
    static let maximumSummaryLength = 80
    static let maximumUnitLength = 12

    /// How long each state stays relevant after its last update. `running`
    /// is never surfaced in the closed notch (it would be on all the time).
    static func lifetime(of state: AgentActivityState) -> TimeInterval {
        switch state {
        case .waiting: return 30 * 60
        case .done, .error: return 90
        case .running: return 6 * 60 * 60
        }
    }

    /// Activities worth interrupting the closed notch for.
    static func isAttentionState(_ state: AgentActivityState) -> Bool {
        state == .waiting || state == .done || state == .error
    }

    // MARK: - Parsing

    private struct Origin: Decodable {
        let apps: [String]?
        let tab: String?
        let folder: String?
    }

    private struct Record: Decodable {
        let v: Int?
        let kind: String?
        let source: String
        let project: String?
        let state: String?
        let label: String?
        let usedPercent: Double?
        let resetsAt: Date?
        let remaining: Double?
        let unit: String?
        let summary: String?
        let expiresAt: Date?
        let aliveAt: Date?
        let origin: Origin?
        let updatedAt: Date?
    }

    /// Parses one feed file as an activity. Returns nil for anything
    /// malformed, oversized, from a future schema version, of another kind,
    /// or in an unknown state.
    static func parse(_ data: Data, id: String) -> AgentActivity? {
        guard case .activity(let activity)? = parseItem(data, id: id) else { return nil }
        return activity
    }

    /// Parses one feed file of any supported kind.
    static func parseItem(_ data: Data, id: String) -> FeedItem? {
        guard data.count <= maximumFileSize else { return nil }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let seconds = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: seconds)
            }
            let string = try container.decode(String.self)
            if let date = iso8601WithFraction.date(from: string) ?? iso8601.date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date")
        }

        guard let record = try? decoder.decode(Record.self, from: data),
              (record.v ?? schemaVersion) <= schemaVersion,
              let updatedAt = record.updatedAt else {
            return nil
        }

        let source = sanitize(record.source, maximumLength: maximumSourceLength)
        guard !source.isEmpty else { return nil }
        let project = record.project.map { sanitize($0, maximumLength: maximumProjectLength) } ?? ""

        switch record.kind ?? "activity" {
        case "activity":
            guard !project.isEmpty,
                  let rawState = record.state,
                  let state = AgentActivityState(rawValue: rawState) else { return nil }
            return .activity(AgentActivity(
                id: id, source: source, project: project, state: state, updatedAt: updatedAt, aliveAt: record.aliveAt,
                origin: record.origin.map { AgentOrigin(apps: $0.apps ?? [], tab: $0.tab.flatMap(AgentOrigin.Tab.init), folder: $0.folder) }
            ))

        case "quota":
            guard let label = record.label.map({ sanitize($0, maximumLength: maximumLabelLength) }),
                  !label.isEmpty,
                  let used = record.usedPercent, used.isFinite else { return nil }
            return .quota(QuotaReading(
                id: id, source: source, label: label,
                usedPercent: min(max(used, 0), 100),
                resetsAt: record.resetsAt, updatedAt: updatedAt
            ))

        case "balance":
            guard let label = record.label.map({ sanitize($0, maximumLength: maximumLabelLength) }),
                  !label.isEmpty,
                  let remaining = record.remaining, remaining.isFinite else { return nil }
            return .balance(BalanceReading(
                id: id, source: source, label: label, remaining: remaining,
                unit: record.unit.map { sanitize($0, maximumLength: maximumUnitLength) } ?? "",
                updatedAt: updatedAt
            ))

        case "approval":
            guard !project.isEmpty,
                  let summary = record.summary.map({ sanitize($0, maximumLength: maximumSummaryLength) }),
                  !summary.isEmpty,
                  let expiresAt = record.expiresAt,
                  isSafeIdentifier(id) else { return nil }
            return .approval(ApprovalRequest(
                id: id, source: source, project: project, summary: summary,
                expiresAt: expiresAt, updatedAt: updatedAt
            ))

        default:
            return nil
        }
    }

    /// Identifiers used to build a `.decision` file name: no path tricks.
    static func isSafeIdentifier(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 128
            && id.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "-_.".unicodeScalars.contains($0) }
            && !id.hasPrefix(".")
    }

    /// Keeps only printable characters on one line, trimmed and capped.
    static func sanitize(_ value: String, maximumLength: Int) -> String {
        let scalars = value.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar)
                && !CharacterSet.newlines.contains(scalar)
                && !CharacterSet.illegalCharacters.contains(scalar)
        }
        let cleaned = String(String.UnicodeScalarView(scalars))
            .trimmingCharacters(in: .whitespaces)
        return String(cleaned.prefix(maximumLength))
    }

    // MARK: - Selection

    /// Fresh activities that need attention, most recent first.
    static func attentionActivities(from activities: [AgentActivity], now: Date) -> [AgentActivity] {
        activities
            .filter { activity in
                guard isAttentionState(activity.state) else { return false }
                let age = now.timeIntervalSince(activity.updatedAt)
                // Allow a little clock skew for files written "in the future".
                return age >= -60 && age <= lifetime(of: activity.state)
            }
            .sorted { lhs, rhs in
                // Waiting for you beats a finished run; then newest first.
                if (lhs.state == .waiting) != (rhs.state == .waiting) {
                    return lhs.state == .waiting
                }
                return lhs.updatedAt > rhs.updatedAt
            }
    }

    /// How long the open notch keeps listing an activity. Longer than in the
    /// closed one: the list is looked at on purpose and interrupts nobody.
    static func boardLifetime(of state: AgentActivityState) -> TimeInterval {
        switch state {
        case .waiting, .running: return lifetime(of: .running)
        case .done, .error: return 60 * 60
        }
    }

    /// Everything worth listing in the open notch, also the agents at work:
    /// the ones waiting for you first, then the latest change first.
    static func boardActivities(from activities: [AgentActivity], now: Date) -> [AgentActivity] {
        activities
            .filter { activity in
                let age = now.timeIntervalSince(activity.updatedAt)
                return age >= -60 && age <= boardLifetime(of: activity.state)
            }
            .sorted { lhs, rhs in
                if (lhs.state == .waiting) != (rhs.state == .waiting) {
                    return lhs.state == .waiting
                }
                if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
                return lhs.id < rhs.id
            }
    }

    /// Activities among `readItems(in:)`.
    static func readActivities(in folder: URL, fileManager: FileManager = .default) -> [AgentActivity] {
        readItems(in: folder, fileManager: fileManager).compactMap {
            if case .activity(let activity) = $0 { return activity }
            return nil
        }
    }

    /// Reads every `*.json` file directly inside `folder`. Unreadable or
    /// invalid files are skipped; subfolders and symlinks are ignored.
    static func readItems(in folder: URL, fileManager: FileManager = .default) -> [FeedItem] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let entries = try? fileManager.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return entries.compactMap { url in
            guard url.pathExtension.lowercased() == "json",
                  let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  (values.fileSize ?? Int.max) <= maximumFileSize,
                  let data = try? Data(contentsOf: url) else {
                return nil
            }
            return parseItem(data, id: url.deletingPathExtension().lastPathComponent)
        }
    }

    /// Fresh quota readings, highest usage first.
    static func currentQuotas(from items: [FeedItem], now: Date) -> [QuotaReading] {
        items.compactMap { item -> QuotaReading? in
            guard case .quota(let quota) = item else { return nil }
            // A reading older than a day is no longer trustworthy.
            guard now.timeIntervalSince(quota.updatedAt) <= 24 * 60 * 60 else { return nil }
            return quota
        }
        .sorted { $0.usedPercent > $1.usedPercent }
    }

    /// Limits and balances keep being listed for a while, marked as old.
    static let listedLimitAge: TimeInterval = 7 * 24 * 60 * 60
    /// CodexBar refreshes every few minutes; much older than that is worth saying.
    static let freshLimitAge: TimeInterval = 2 * 60 * 60

    static func isStale(_ quota: QuotaReading, now: Date) -> Bool {
        now.timeIntervalSince(quota.updatedAt) > freshLimitAge || (quota.resetsAt.map { $0 <= now } ?? false)
    }

    static func isStale(_ balance: BalanceReading, now: Date) -> Bool {
        now.timeIntervalSince(balance.updatedAt) > freshLimitAge
    }

    /// Everything the Agents tab lists: highest usage first, then by name so
    /// that equal ones do not swap places.
    static func listedQuotas(from items: [FeedItem], now: Date) -> [QuotaReading] {
        items.compactMap { item -> QuotaReading? in
            guard case .quota(let quota) = item, now.timeIntervalSince(quota.updatedAt) <= listedLimitAge else { return nil }
            return quota
        }
        .sorted { ($1.usedPercent, $0.id) < ($0.usedPercent, $1.id) }
    }

    static func listedBalances(from items: [FeedItem], now: Date) -> [BalanceReading] {
        items.compactMap { item -> BalanceReading? in
            guard case .balance(let balance) = item, now.timeIntervalSince(balance.updatedAt) <= listedLimitAge else { return nil }
            return balance
        }
        .sorted { ($0.source, $0.id) < ($1.source, $1.id) }
    }

    /// Approval requests that have not expired yet, oldest first (answer in order).
    static func pendingApprovals(from items: [FeedItem], now: Date) -> [ApprovalRequest] {
        items.compactMap { item -> ApprovalRequest? in
            guard case .approval(let request) = item, request.expiresAt > now else { return nil }
            return request
        }
        .sorted { $0.updatedAt < $1.updatedAt }
    }

    // Only read (never reconfigured) after creation, so sharing is safe.
    nonisolated(unsafe) private static let iso8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    // Only read (never reconfigured) after creation, so sharing is safe.
    nonisolated(unsafe) private static let iso8601WithFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}
