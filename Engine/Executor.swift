import Foundation

struct ExecutionResult: Sendable {
    struct Failure: Hashable, Sendable {
        let url: URL
        let message: String
    }
    var completed = 0
    var failures: [Failure] = []
}

/// Performs planned operations. Every move is journaled before it happens, checked
/// against the authorized folders, and never overwrites an existing item.
enum Executor {
    static func apply(_ moves: [PlannedMove], kind: BatchKind, root: URL, allowedRoots: [URL], journal: Journal) throws -> ExecutionResult {
        var result = ExecutionResult()
        guard !moves.isEmpty else { return result }
        let writer = try journal.begin(kind: kind, root: root)
        defer { writer.close() }
        let fm = FileManager.default

        for (i, move) in moves.enumerated() {
            do {
                for url in [move.source, move.destination] where !PathGuard.isInside(url, roots: allowedRoots) {
                    throw TidyError.outsideAuthorizedFolders(url.path)
                }
                guard ConflictNamer.isOccupied(move.source) else { throw TidyError.missing(move.source.path) }
                // Something may have appeared since the preview: pick a fresh name rather than overwrite.
                let destination = ConflictNamer.isOccupied(move.destination) && !ConflictNamer.isSameItem(move.destination, move.source)
                    ? ConflictNamer.uniqueURL(for: move.destination, reserved: [], source: move.source)
                    : move.destination
                try createMissingFolders(for: destination, writer: writer)
                try writer.append(JournalEvent(e: .intent, i: i, from: move.source.path, to: destination.path))
                try fm.moveItem(at: move.source, to: destination)  // throws instead of overwriting
                try writer.append(JournalEvent(e: .done, i: i, to: destination.path))
                result.completed += 1
            } catch {
                try? writer.append(JournalEvent(e: .failed, i: i, from: move.source.path, error: error.localizedDescription))
                result.failures.append(.init(url: move.source, message: error.localizedDescription))
            }
        }
        return result
    }

    /// Creates the destination's missing parent folders, journaling each so undo can remove them if empty.
    private static func createMissingFolders(for destination: URL, writer: JournalWriter) throws {
        var missing: [URL] = []
        var dir = destination.deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: dir.path) {
            missing.insert(dir, at: 0)
            dir.deleteLastPathComponent()
        }
        for dir in missing {
            try writer.append(JournalEvent(e: .mkdir, to: dir.path))
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        }
    }

    /// Moves files to the Trash (never deletes). Callers must confirm with the user first.
    static func trash(_ urls: [URL], root: URL, allowedRoots: [URL], journal: Journal) throws -> ExecutionResult {
        var result = ExecutionResult()
        guard !urls.isEmpty else { return result }
        let writer = try journal.begin(kind: .trash, root: root)
        defer { writer.close() }

        for (i, url) in urls.enumerated() {
            do {
                guard PathGuard.isInside(url, roots: allowedRoots) else { throw TidyError.outsideAuthorizedFolders(url.path) }
                guard ConflictNamer.isOccupied(url) else { throw TidyError.missing(url.path) }
                try writer.append(JournalEvent(e: .intent, i: i, from: url.path))
                var trashed: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
                try writer.append(JournalEvent(e: .done, i: i, to: (trashed as URL?)?.path))
                result.completed += 1
            } catch {
                try? writer.append(JournalEvent(e: .failed, i: i, from: url.path, error: error.localizedDescription))
                result.failures.append(.init(url: url, message: error.localizedDescription))
            }
        }
        return result
    }

    /// Reverses the completed entries of a batch, newest first. An entry is skipped
    /// (and reported) if its file has gone or something now occupies its original place.
    static func undo(_ batch: BatchRecord, allowedRoots: [URL]) throws -> ExecutionResult {
        var result = ExecutionResult()
        let writer = try JournalWriter(url: batch.fileURL)
        defer { writer.close() }
        let fm = FileManager.default

        for entry in batch.entries.reversed() where entry.state == .done {
            do {
                guard let current = entry.to else { throw TidyError.unknownLocation }
                guard PathGuard.isInside(entry.from, roots: allowedRoots) else { throw TidyError.outsideAuthorizedFolders(entry.from.path) }
                // Trashed files live in the Trash, outside the authorized folders, by design.
                if batch.kind != .trash, !PathGuard.isInside(current, roots: allowedRoots) {
                    throw TidyError.outsideAuthorizedFolders(current.path)
                }
                guard ConflictNamer.isOccupied(current) else { throw TidyError.missing(current.path) }
                guard !ConflictNamer.isOccupied(entry.from) || ConflictNamer.isSameItem(entry.from, current) else {
                    throw TidyError.originalOccupied(entry.from.path)
                }
                try fm.createDirectory(at: entry.from.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: current, to: entry.from)
                try writer.append(JournalEvent(e: .undone, i: entry.index))
                result.completed += 1
            } catch {
                result.failures.append(.init(url: entry.from, message: error.localizedDescription))
            }
        }

        // Remove folders this batch created, deepest first, but only if nothing but Finder metadata is left.
        for dir in batch.createdDirectories.reversed() {
            guard PathGuard.isInside(dir, roots: allowedRoots),
                  let contents = try? fm.contentsOfDirectory(atPath: dir.path),
                  contents.allSatisfy({ $0 == ".DS_Store" }) else { continue }
            try? fm.removeItem(at: dir)
        }
        return result
    }
}
