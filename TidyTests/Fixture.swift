import Foundation

/// A throwaway folder tree under the system temp directory. Tests never touch personal files.
final class Fixture {
    let root: URL
    let journal: Journal

    init() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("TidyTests-\(UUID().uuidString)", isDirectory: true)
        root = base.appendingPathComponent("Root", isDirectory: true)
        journal = Journal(directory: base.appendingPathComponent("Journal", isDirectory: true))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }

    var roots: [URL] { [root] }

    @discardableResult
    func file(_ relativePath: String, _ contents: String = "x", modified: Date? = nil, created: Date? = nil) throws -> URL {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        var attrs: [FileAttributeKey: Any] = [:]
        if let modified { attrs[.modificationDate] = modified }
        if let created { attrs[.creationDate] = created }
        if !attrs.isEmpty { try FileManager.default.setAttributes(attrs, ofItemAtPath: url.path) }
        return url
    }

    func exists(_ relativePath: String) -> Bool {
        ConflictNamer.isOccupied(root.appendingPathComponent(relativePath))
    }

    func read(_ relativePath: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }

    static func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }
}
