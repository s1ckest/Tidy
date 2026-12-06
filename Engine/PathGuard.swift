import Foundation

/// Keeps every file operation inside folders the user explicitly authorized.
enum PathGuard {
    /// Path components of `url` with the symlinks of every existing ancestor resolved.
    /// The last component is never resolved: it may itself be a symlink that we move, never follow.
    static func canonicalComponents(_ url: URL) -> [String] {
        var ancestor = url.standardizedFileURL
        var tail = [ancestor.lastPathComponent]
        ancestor.deleteLastPathComponent()
        while ancestor.path != "/" && !FileManager.default.fileExists(atPath: ancestor.path) {
            tail.insert(ancestor.lastPathComponent, at: 0)
            ancestor.deleteLastPathComponent()
        }
        return ancestor.resolvingSymlinksInPath().pathComponents + tail
    }

    /// True when `url` lies strictly inside one of `roots`, after resolving symlinks.
    /// A symlinked subfolder that points outside the root therefore fails this check.
    static func isInside(_ url: URL, roots: [URL]) -> Bool {
        let path = canonicalComponents(url)
        guard !path.contains("..") else { return false }
        return roots.contains { root in
            let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().pathComponents
            return path.count > rootPath.count && Array(path.prefix(rootPath.count)) == rootPath
        }
    }
}

enum TidyError: LocalizedError, Equatable {
    case outsideAuthorizedFolders(String)
    case missing(String)
    case originalOccupied(String)
    case unknownLocation

    var errorDescription: String? {
        switch self {
        case .outsideAuthorizedFolders(let path): "Refused: \(path) is outside the folders you authorized."
        case .missing(let path): "\(path) is no longer there."
        case .originalOccupied(let path): "Something already exists at \(path); it was left untouched."
        case .unknownLocation: "The file's location after this operation was not recorded."
        }
    }
}
