import CoreServices
import Foundation
import NotchFlowCore

/// Keeps `[sessionId: name]` fresh from `~/.claude/sessions/*.json`, the
/// files Claude Code writes for its live sessions, so a row can show the name
/// the user gave the conversation with `/rename`.
///
/// ⚠️ Those files are an undocumented internal detail of another application
/// (see `ClaudeSessionNameMapper`): every failure here is expected and
/// silent. A missing directory, an unreadable file, malformed JSON or a
/// changed schema all resolve to "no names", which simply leaves the labels
/// as they were before this feature existed.
///
/// **No timer.** Freshness comes from an FSEvents stream on the sessions
/// directory alone — the process sleeps until Claude Code actually writes.
/// That matters: the commits right below this one exist to remove idle CPU
/// burn, and a polling loop would hand it straight back. `refresh()` is also
/// safe to call from an existing tick as a belt-and-braces resync (it also
/// re-arms the watch if the directory only appeared later), but it never
/// schedules a wakeup of its own.
final class ClaudeSessionNameMonitor {
    private let queue = DispatchQueue(label: "app.notchflow.claude-session-names", qos: .utility)
    private var stream: FSEventStreamRef?
    private var onNames: (([String: String]) -> Void)?
    private var published: [String: String] = [:]

    /// A pathological directory must not stall anything: read the most
    /// recently touched files only, and only if they are plausibly small.
    private let fileLimit = 64
    private let byteLimit = 64 * 1_024
    /// FSEvents coalescing window: a `/rename` showing up a second late is
    /// invisible to the user and saves a burst of redundant re-reads.
    private let latency: CFTimeInterval = 1

    // MARK: - Lifecycle

    func start(onNames: @escaping ([String: String]) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            self.onNames = onNames
            self.reload()
            self.startWatching()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopWatching()
            self.onNames = nil
            self.published = [:]
        }
    }

    /// Re-reads the directory out of band. Cheap, off the main thread, and
    /// wakeup-free — callers piggyback on a tick they already had.
    func refresh() {
        queue.async { [weak self] in
            guard let self, self.onNames != nil else { return }
            self.startWatching()
            self.reload()
        }
    }

    // MARK: - Watching

    private var sessionsRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/sessions")
    }

    private func startWatching() {
        guard stream == nil else { return }
        // FSEvents on a path that does not exist yet delivers nothing, so
        // wait for the directory instead of arming a stream that can never
        // fire; `refresh()` retries later.
        guard FileManager.default.fileExists(atPath: sessionsRoot.path) else { return }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        // File-level events so a rewritten file counts, not just a new one.
        let flags = UInt32(
            kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagNoDefer
        )
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            // Runs on `queue` (set below), the same serial queue that owns
            // every mutable field on this object.
            Unmanaged<ClaudeSessionNameMonitor>.fromOpaque(info)
                .takeUnretainedValue()
                .reload()
        }
        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            [sessionsRoot.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency,
            flags
        ) else { return }
        FSEventStreamSetDispatchQueue(created, queue)
        FSEventStreamStart(created)
        stream = created
    }

    private func stopWatching() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    // MARK: - Reading

    private func reload() {
        let names = ClaudeSessionNameMapper.names(fromFiles: sessionFiles())
        // Republishing an identical map would churn the UI for nothing.
        guard names != published else { return }
        published = names
        onNames?(names)
    }

    /// The newest files first, capped. Everything here is best-effort: any
    /// unreadable entry is skipped without comment.
    private func sessionFiles() -> [Data] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: sessionsRoot,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
        )) ?? []
        let candidates = contents
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> (url: URL, modified: Date, size: Int)? in
                guard let values = try? url.resourceValues(
                    forKeys: [.contentModificationDateKey, .fileSizeKey]
                ), let modified = values.contentModificationDate,
                   let size = values.fileSize, size > 0, size <= byteLimit else { return nil }
                return (url, modified, size)
            }
            .sorted { $0.modified > $1.modified }
            .prefix(fileLimit)
        return candidates.compactMap { try? Data(contentsOf: $0.url) }
    }
}
