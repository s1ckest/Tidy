import Foundation

enum BatchKind: String, Codable, Sendable {
    case organize, autoOrganize, rename, trash

    var title: String {
        switch self {
        case .organize: "Organize"
        case .autoOrganize: "Auto-organize"
        case .rename: "Rename"
        case .trash: "Move to Trash"
        }
    }
    var symbol: String {
        switch self {
        case .organize: "folder.badge.gearshape"
        case .autoOrganize: "eye"
        case .rename: "character.cursor.ibeam"
        case .trash: "trash"
        }
    }
}

/// One line of a write-ahead journal file (JSON Lines). An `intent` is written and
/// flushed before each file operation and a `done` after it, so an interrupted batch
/// can be reconstructed and undone.
struct JournalEvent: Codable, Sendable {
    enum Kind: String, Codable, Sendable { case header, intent, done, failed, undone, mkdir }
    var e: Kind
    var i: Int?
    var from: String?
    var to: String?
    var error: String?
    var kind: BatchKind?
    var root: String?
    var date: Date?

    init(e: Kind, i: Int? = nil, from: String? = nil, to: String? = nil, error: String? = nil,
         kind: BatchKind? = nil, root: String? = nil, date: Date? = nil) {
        self.e = e; self.i = i; self.from = from; self.to = to; self.error = error
        self.kind = kind; self.root = root; self.date = date
    }
}

/// Appends events to one batch's journal file, syncing each line to disk.
final class JournalWriter {
    private let handle: FileHandle
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    init(url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) {
            guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
            }
        }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    func append(_ event: JournalEvent) throws {
        var line = try encoder.encode(event)
        line.append(0x0A)
        try handle.write(contentsOf: line)
        try handle.synchronize()
    }

    func close() { try? handle.close() }
}

/// A batch reconstructed from its journal file.
struct BatchRecord: Identifiable, Hashable, Sendable {
    enum State: Hashable, Sendable {
        case done, failed(String), undone
        /// Intent recorded but the outcome never was, and the file did not move.
        case interrupted
    }

    struct Entry: Identifiable, Hashable, Sendable {
        var id: Int { index }
        let index: Int
        var from: URL
        var to: URL?
        var state: State
    }

    var id: String { fileURL.lastPathComponent }
    let fileURL: URL
    let kind: BatchKind
    let root: URL
    let date: Date
    var entries: [Entry]
    var createdDirectories: [URL]

    func count(_ state: State) -> Int { entries.filter { $0.state == state }.count }
    var canUndo: Bool { count(.done) > 0 }
    var wasInterrupted: Bool { count(.interrupted) > 0 }
}

/// The on-disk history: one JSON Lines file per batch.
struct Journal: Sendable {
    let directory: URL

    func begin(kind: BatchKind, root: URL, date: Date = Date()) throws -> JournalWriter {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(Int(date.timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(8)).jsonl"
        let writer = try JournalWriter(url: directory.appendingPathComponent(name))
        try writer.append(JournalEvent(e: .header, kind: kind, root: root.path, date: date))
        return writer
    }

    /// All batches, newest first. Unparseable files are skipped.
    func load() -> [BatchRecord] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "jsonl" }
            .compactMap(Journal.read)
            .sorted { $0.date > $1.date }
    }

    static func read(_ url: URL) -> BatchRecord? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // A torn last line (crash mid-write) fails to decode and is ignored.
        let events = text.split(separator: "\n").compactMap { try? decoder.decode(JournalEvent.self, from: Data($0.utf8)) }
        guard let header = events.first, header.e == .header,
              let kind = header.kind, let root = header.root, let date = header.date else { return nil }

        var entries: [Int: BatchRecord.Entry] = [:]
        var pending = Set<Int>()
        var dirs: [URL] = []
        for ev in events.dropFirst() {
            if ev.e == .mkdir, let p = ev.to { dirs.append(URL(fileURLWithPath: p)); continue }
            guard let i = ev.i else { continue }
            switch ev.e {
            case .intent:
                guard let from = ev.from else { continue }
                entries[i] = .init(index: i, from: URL(fileURLWithPath: from), to: ev.to.map { URL(fileURLWithPath: $0) }, state: .interrupted)
                pending.insert(i)
            case .done:
                if let to = ev.to { entries[i]?.to = URL(fileURLWithPath: to) }
                entries[i]?.state = .done
                pending.remove(i)
            case .failed:
                let from = entries[i]?.from ?? URL(fileURLWithPath: ev.from ?? "?")
                entries[i] = .init(index: i, from: from, to: entries[i]?.to, state: .failed(ev.error ?? "Failed"))
                pending.remove(i)
            case .undone:
                entries[i]?.state = .undone
            case .header, .mkdir:
                break
            }
        }
        // Recover from interruptions by looking at what is actually on disk.
        for i in entries.keys {
            guard var entry = entries[i], let to = entry.to else { continue }
            let atDestination = ConflictNamer.isOccupied(to), atOrigin = ConflictNamer.isOccupied(entry.from)
            if pending.contains(i), atDestination, !atOrigin { entry.state = .done }       // moved; "done" line lost
            else if entry.state == .done, !atDestination, atOrigin { entry.state = .undone } // undone; "undone" line lost
            entries[i] = entry
        }
        return BatchRecord(fileURL: url, kind: kind, root: URL(fileURLWithPath: root, isDirectory: true), date: date,
                           entries: entries.values.sorted { $0.index < $1.index }, createdDirectories: dirs)
    }
}
