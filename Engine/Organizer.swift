import Foundation

enum OrganizeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case category, fileExtension, creationDate, modificationDate, filename, rules

    var id: String { rawValue }
    var title: String {
        switch self {
        case .category: "File Type"
        case .fileExtension: "Extension"
        case .creationDate: "Date Created"
        case .modificationDate: "Date Modified"
        case .filename: "Name (A–Z)"
        case .rules: "Custom Rules"
        }
    }
}

/// A user-editable sorting category: files with these extensions go to a folder named `name`.
struct SortCategory: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var extensions: [String]

    static let defaults: [SortCategory] = [
        .init(name: "Images", extensions: ["jpg", "jpeg", "png", "gif", "heic", "heif", "tif", "tiff", "bmp", "webp", "svg", "raw", "dng"]),
        .init(name: "Documents", extensions: ["pdf", "doc", "docx", "txt", "rtf", "md", "pages", "odt", "epub"]),
        .init(name: "Spreadsheets", extensions: ["xls", "xlsx", "csv", "numbers", "ods"]),
        .init(name: "Presentations", extensions: ["ppt", "pptx", "key", "odp"]),
        .init(name: "Audio", extensions: ["mp3", "wav", "aac", "m4a", "flac", "aiff", "ogg"]),
        .init(name: "Video", extensions: ["mp4", "mov", "avi", "mkv", "m4v", "webm"]),
        .init(name: "Archives", extensions: ["zip", "rar", "7z", "tar", "gz", "bz2", "xz"]),
        .init(name: "Installers", extensions: ["dmg", "pkg", "iso"]),
        .init(name: "Code", extensions: ["swift", "py", "js", "ts", "html", "css", "json", "xml", "yml", "yaml", "c", "h", "cpp", "java", "rb", "go", "rs", "sh"]),
    ]
}

/// The facts about a file that organizing and rules can use.
struct FileFacts: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let ext: String
    let size: Int64
    let created: Date
    let modified: Date

    static let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]

    /// nil for anything that is not a plain regular file (folders, packages, symlinks).
    init?(url: URL) {
        guard let v = try? url.resourceValues(forKeys: Set(Self.keys)),
              v.isSymbolicLink != true, v.isRegularFile == true else { return nil }
        self.url = url
        name = url.lastPathComponent
        ext = url.pathExtension.lowercased()
        size = Int64(v.fileSize ?? 0)
        created = v.creationDate ?? .distantPast
        modified = v.contentModificationDate ?? .distantPast
    }
}

/// A custom rule: "if <field> <comparison> <value>, move to <destination>". First match wins.
struct SortRule: Codable, Hashable, Identifiable, Sendable {
    enum Field: String, Codable, CaseIterable, Identifiable, Sendable {
        case name, fileExtension, sizeKB, ageDays
        var id: String { rawValue }
        var title: String {
            switch self {
            case .name: "Name"
            case .fileExtension: "Extension"
            case .sizeKB: "Size (KB)"
            case .ageDays: "Days since modified"
            }
        }
        var isNumeric: Bool { self == .sizeKB || self == .ageDays }
    }

    enum Comparison: String, Codable, CaseIterable, Identifiable, Sendable {
        case contains, beginsWith, endsWith, equals, matchesRegex, greaterThan, lessThan
        var id: String { rawValue }
        var title: String {
            switch self {
            case .contains: "contains"
            case .beginsWith: "begins with"
            case .endsWith: "ends with"
            case .equals: "is"
            case .matchesRegex: "matches regex"
            case .greaterThan: "is greater than"
            case .lessThan: "is less than"
            }
        }
    }

    var id = UUID()
    var isEnabled = true
    var field: Field = .name
    var comparison: Comparison = .contains
    var value = ""
    var destination = ""

    func matches(_ file: FileFacts, now: Date) -> Bool {
        guard isEnabled, !value.isEmpty else { return false }
        if field.isNumeric {
            guard let limit = Double(value) else { return false }
            let x = field == .sizeKB ? Double(file.size) / 1024 : now.timeIntervalSince(file.modified) / 86_400
            switch comparison {
            case .greaterThan: return x > limit
            case .lessThan: return x < limit
            case .equals: return x.rounded() == limit
            default: return false
            }
        }
        let text = field == .name ? file.name : file.ext
        switch comparison {
        case .contains: return text.localizedCaseInsensitiveContains(value)
        case .beginsWith: return text.lowercased().hasPrefix(value.lowercased())
        case .endsWith: return text.lowercased().hasSuffix(value.lowercased())
        case .equals: return text.caseInsensitiveCompare(value) == .orderedSame
        case .matchesRegex:
            guard let regex = try? Regex(value).ignoresCase() else { return false }
            return text.firstMatch(of: regex) != nil
        case .greaterThan, .lessThan: return false
        }
    }
}

enum Organizer {
    /// Files still being downloaded or written are never moved.
    static let inProgressExtensions: Set<String> = ["download", "crdownload", "part", "partial", "tmp"]

    /// Regular, visible, non-symlink files directly inside `root`, sorted like Finder.
    static func topLevelFiles(in root: URL) throws -> [FileFacts] {
        try FileManager.default
            .contentsOfDirectory(at: root, includingPropertiesForKeys: FileFacts.keys, options: [.skipsHiddenFiles])
            .compactMap(FileFacts.init(url:))
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Relative destination folder for a file, or nil to leave it where it is.
    static func folder(for file: FileFacts, mode: OrganizeMode, categories: [SortCategory], rules: [SortRule], now: Date) -> String? {
        switch mode {
        case .category:
            return categories.first { $0.extensions.contains(file.ext) }?.name ?? "Other"
        case .fileExtension:
            return file.ext.isEmpty ? "No Extension" : file.ext.uppercased()
        case .creationDate:
            return monthFolder(file.created)
        case .modificationDate:
            return monthFolder(file.modified)
        case .filename:
            guard let c = file.name.first else { return nil }
            return c.isLetter ? String(c).uppercased() : c.isNumber ? "0-9" : "#"
        case .rules:
            return rules.first { $0.matches(file, now: now) }?.destination
        }
    }

    static func monthFolder(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f.string(from: date)
    }

    /// Splits a user-supplied relative folder path; nil if empty or if it tries to escape ("..", absolute).
    static func sanitizedComponents(_ path: String) -> [String]? {
        guard !path.hasPrefix("/"), !path.hasPrefix("~") else { return nil }
        let parts = path.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        return parts.map { $0.replacingOccurrences(of: ":", with: "-") }
    }

    /// Proposes moves for the top-level files of `root`. Changes nothing on disk.
    static func plan(root: URL, mode: OrganizeMode, categories: [SortCategory], rules: [SortRule], now: Date = Date()) throws -> [PlannedMove] {
        var reserved = Set<String>()
        var moves: [PlannedMove] = []
        for file in try topLevelFiles(in: root) where !inProgressExtensions.contains(file.ext) {
            guard let raw = folder(for: file, mode: mode, categories: categories, rules: rules, now: now),
                  let parts = sanitizedComponents(raw) else { continue }
            let dir = parts.reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }
            let destination = ConflictNamer.uniqueURL(for: dir.appendingPathComponent(file.name), reserved: reserved, source: file.url)
            reserved.insert(ConflictNamer.key(destination))
            moves.append(PlannedMove(source: file.url, destination: destination))
        }
        return moves
    }
}
