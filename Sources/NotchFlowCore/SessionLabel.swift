import Foundation

/// The one-line label every session row shows: `project · headline · name`.
/// Pure so it can be tested without a `View`, and shared so the three row
/// styles cannot drift apart.
public enum SessionLabel {
    /// - Parameter name: the conversation's `/rename` name, if one resolved.
    ///   Nil (the common case) simply omits the segment.
    public static func titleLine(session: AgentSession, name: String? = nil) -> String {
        let project = session.cwd.map { URL(fileURLWithPath: $0).lastPathComponent }
            ?? session.agent.displayName
        let headline = session.prompt?
            .split(separator: "\n").first.map(String.init)
            .flatMap { $0.isEmpty ? nil : $0 }
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return [project, headline, trimmedName?.isEmpty == true ? nil : trimmedName]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}
