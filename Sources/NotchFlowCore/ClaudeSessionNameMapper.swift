import Foundation

/// Recovers the name the user gave a conversation with Claude Code's
/// `/rename`, so a session row can say `project · headline · name` and two
/// sessions in the same repo stop looking identical.
///
/// Claude Code writes one small JSON file per live session under
/// `~/.claude/sessions/<pid>.json`, carrying (among other things) the
/// `sessionId` NotchFlow already knows from the hook payload and the `name`:
///
///     {"pid":45473,"sessionId":"a7a5…","name":"notchflow",
///      "startedAt":1785148267465,"updatedAt":1785148872723, …}
///
/// ⚠️ That file is an **undocumented internal file of another application**
/// (observed on Claude Code 2.1.220), not a public API. It can move, change
/// shape or disappear in any release, so every single failure mode here —
/// directory missing, file unreadable, JSON malformed, `name` absent or
/// blank, fields of an unexpected type — must degrade silently to "no name"
/// and leave the label exactly as it was. Nothing about this mapper is
/// allowed to throw, log or block: a cosmetic third segment is never worth
/// a crash or a stall.
public enum ClaudeSessionNameMapper {
    /// The expanded panel is only 560pt wide and the name is the *third*
    /// segment of the label, so an unbounded name would push the status
    /// badges off-screen. Same idea as `HookNormalizer.bounded(_:length:)`,
    /// with an ellipsis so a cut is visibly a cut.
    public static let maxNameLength = 60

    // MARK: - Mapping

    /// Maps raw session files (undecoded bytes) to `[sessionId: name]`.
    /// Unparseable files are skipped, never fatal.
    public static func names(fromFiles files: [Data]) -> [String: String] {
        let entries = files.compactMap { data -> [String: Any]? in
            guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
            return object as? [String: Any]
        }
        return names(fromEntries: entries)
    }

    /// Maps already-decoded session payloads to `[sessionId: name]`.
    ///
    /// A dead `claude` process can leave its file behind, so two files may
    /// claim the same `sessionId` — the stale one and the live one. We keep
    /// the entry with the greater `updatedAt` (falling back to `startedAt`,
    /// then to "keep what we already had"), because that is the one Claude
    /// Code touched most recently and therefore the one whose `name` matches
    /// what the user currently sees in their terminal.
    public static func names(fromEntries entries: [[String: Any]]) -> [String: String] {
        var names: [String: String] = [:]
        var freshness: [String: Double] = [:]
        for entry in entries {
            guard let sessionId = nonEmptyString(entry["sessionId"]),
                  let name = sanitized(nonEmptyString(entry["name"])) else { continue }
            let stamp = milliseconds(entry["updatedAt"]) ?? milliseconds(entry["startedAt"]) ?? 0
            if let known = freshness[sessionId], known >= stamp { continue }
            names[sessionId] = name
            freshness[sessionId] = stamp
        }
        return names
    }

    // MARK: - Sanitising

    /// Strips control characters (a name is one line by definition), trims,
    /// and bounds the length. Returns nil for anything that ends up empty —
    /// a whitespace-only name must not add a dangling ` · ` to the label.
    public static func sanitized(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let scalars = raw.unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar) ? " " : Character(scalar)
        }
        let trimmed = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count > maxNameLength else { return trimmed }
        return String(trimmed.prefix(maxNameLength - 1)) + "…"
    }

    // MARK: - Lenient field reads

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        return text
    }

    /// `startedAt` / `updatedAt` are epoch milliseconds, but the schema is
    /// not ours: accept a number or a numeric string, reject anything else.
    private static func milliseconds(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) }
        return nil
    }
}
