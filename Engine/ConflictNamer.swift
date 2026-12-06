import Foundation

/// Picks destination names that never overwrite anything.
enum ConflictNamer {
    /// Whether anything, including a dangling symlink, occupies `url` (lstat semantics).
    static func isOccupied(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    /// Same inode on the same volume: e.g. "a.txt" vs "A.txt" on a case-insensitive disk.
    static func isSameItem(_ a: URL, _ b: URL) -> Bool {
        let fm = FileManager.default
        guard let x = try? fm.attributesOfItem(atPath: a.path),
              let y = try? fm.attributesOfItem(atPath: b.path) else { return false }
        return (x[.systemNumber] as? Int) == (y[.systemNumber] as? Int)
            && (x[.systemFileNumber] as? Int) == (y[.systemFileNumber] as? Int)
    }

    static func key(_ url: URL) -> String { url.standardizedFileURL.path.lowercased() }

    /// Finder-style unique name: "report.pdf" → "report 2.pdf" → "report 3.pdf".
    /// `reserved` holds `key(_:)`s already claimed by other operations in the same batch.
    /// `source` is the file being moved, so it never conflicts with itself.
    static func uniqueURL(for desired: URL, reserved: Set<String>, source: URL? = nil) -> URL {
        let dir = desired.deletingLastPathComponent()
        let ext = desired.pathExtension
        let stem = desired.deletingPathExtension().lastPathComponent
        func taken(_ url: URL) -> Bool {
            if reserved.contains(key(url)) { return true }
            guard isOccupied(url) else { return false }
            if let source { return !isSameItem(url, source) }
            return true
        }
        var candidate = desired
        var n = 2
        while taken(candidate) {
            candidate = dir.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            n += 1
        }
        return candidate
    }
}

/// One proposed move or rename, shown to the user before anything changes.
struct PlannedMove: Identifiable, Hashable, Sendable {
    var id: URL { source }
    let source: URL
    let destination: URL

    /// True when the destination name had to change to avoid an existing file.
    var wasRenamedForConflict: Bool { source.lastPathComponent != destination.lastPathComponent }
}
