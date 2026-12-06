import Foundation

struct RenameOptions: Equatable, Sendable {
    var prefix = ""
    var suffix = ""
    var find = ""
    var replace = ""
    var caseSensitive = false
    var numbering = false
    var start = 1
    var padding = 3

    var isEmpty: Bool { prefix.isEmpty && suffix.isEmpty && find.isEmpty && !numbering }
}

/// Batch rename: new name = prefix + (stem with find→replace) + suffix + number + original extension.
enum Renamer {
    static func newName(for name: String, index: Int, options o: RenameOptions) -> String {
        let ext = (name as NSString).pathExtension
        var stem = (name as NSString).deletingPathExtension
        if !o.find.isEmpty {
            stem = stem.replacingOccurrences(of: o.find, with: o.replace, options: o.caseSensitive ? [] : .caseInsensitive)
        }
        var number = ""
        if o.numbering {
            let n = String(o.start + index)
            number = String(repeating: "0", count: max(0, o.padding - n.count)) + n
        }
        stem = (o.prefix + stem + o.suffix + number)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        // An empty name is invalid and a leading "." would hide the file: keep the original.
        if stem.trimmingCharacters(in: .whitespaces).isEmpty || stem.hasPrefix(".") { return name }
        return ext.isEmpty ? stem : "\(stem).\(ext)"
    }

    /// Proposes renames in place. Numbering follows the order of `files`.
    /// shortcut: a target name held by another file in the same batch counts as taken (gets " 2"),
    /// even if that file is renamed away first; swapping names needs two passes.
    static func plan(files: [URL], options: RenameOptions) -> [PlannedMove] {
        var reserved = Set<String>()
        var moves: [PlannedMove] = []
        for (i, url) in files.enumerated() {
            let name = newName(for: url.lastPathComponent, index: i, options: options)
            guard name != url.lastPathComponent else { continue }
            let desired = url.deletingLastPathComponent().appendingPathComponent(name)
            let destination = ConflictNamer.uniqueURL(for: desired, reserved: reserved, source: url)
            guard destination.path != url.path else { continue }
            reserved.insert(ConflictNamer.key(destination))
            moves.append(PlannedMove(source: url, destination: destination))
        }
        return moves
    }
}
