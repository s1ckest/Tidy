import CryptoKit
import Foundation

struct DuplicateFile: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let size: Int64
    let modified: Date
}

/// Files with identical content (same size and SHA-256), oldest first.
struct DuplicateGroup: Identifiable, Hashable, Sendable {
    let id: String  // SHA-256 hex
    let size: Int64
    var files: [DuplicateFile]

    /// Bytes freed by keeping just one copy.
    var wastedBytes: Int64 { size * Int64(max(files.count - 1, 0)) }

    /// A trash selection is only safe if it leaves at least one copy.
    func keepsACopy(whenTrashing selection: Set<URL>) -> Bool {
        files.contains { !selection.contains($0.url) }
    }
}

struct DuplicateScan: Sendable {
    var root: URL?
    var groups: [DuplicateGroup] = []
    var filesScanned = 0
    var unreadable: [URL] = []
    var wastedBytes: Int64 { groups.reduce(0) { $0 + $1.wastedBytes } }

    /// Drops files that are gone (e.g. trashed) and groups left with a single copy.
    mutating func remove(_ urls: Set<URL>) {
        groups = groups.compactMap { group in
            var g = group
            g.files.removeAll { urls.contains($0.url) }
            return g.files.count > 1 ? g : nil
        }
    }
}

enum DuplicateFinder {
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private final class ErrorList: @unchecked Sendable {  // only touched synchronously by the enumerator
        var urls: [URL] = []
    }

    /// Recursively finds exact duplicates under `root`. Files are grouped by size first,
    /// so only same-size candidates are hashed. Symlinks, hidden files, package contents
    /// and empty files are skipped; unreadable files are reported, not fatal.
    static func scan(root: URL,
                     progress: (_ hashed: Int, _ total: Int) -> Void = { _, _ in },
                     isCancelled: () -> Bool = { false }) -> DuplicateScan {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        let errors = ErrorList()
        let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { url, _ in errors.urls.append(url); return true })

        var scan = DuplicateScan(root: root)
        var bySize: [Int64: [DuplicateFile]] = [:]
        while let url = enumerator?.nextObject() as? URL {
            if isCancelled() { return scan }
            guard let v = try? url.resourceValues(forKeys: Set(keys)),
                  v.isSymbolicLink != true, v.isRegularFile == true,
                  let size = v.fileSize, size > 0 else { continue }
            bySize[Int64(size), default: []].append(
                DuplicateFile(url: url, size: Int64(size), modified: v.contentModificationDate ?? .distantPast))
            scan.filesScanned += 1
        }

        let candidates = bySize.values.filter { $0.count > 1 }
        let total = candidates.reduce(0) { $0 + $1.count }
        var hashed = 0
        for files in candidates {
            var byHash: [String: [DuplicateFile]] = [:]
            for file in files {
                if isCancelled() { return scan }
                do { byHash[try sha256(of: file.url), default: []].append(file) } catch { errors.urls.append(file.url) }
                hashed += 1
                progress(hashed, total)
            }
            for (hash, same) in byHash where same.count > 1 {
                scan.groups.append(DuplicateGroup(id: hash, size: same[0].size, files: same.sorted { $0.modified < $1.modified }))
            }
        }
        scan.groups.sort { $0.wastedBytes > $1.wastedBytes }
        scan.unreadable = errors.urls
        return scan
    }
}
