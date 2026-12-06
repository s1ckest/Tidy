import AppKit
import Observation

struct AppSettings: Codable {
    var folders: [String] = []
    var watched: [String] = []
    var categories = SortCategory.defaults
    var rules = [SortRule(field: .name, comparison: .beginsWith, value: "Screenshot", destination: "Screenshots")]
    var dryRun = false
    var watchMode: OrganizeMode = .category
}

/// App state, settings persistence and every action that changes files.
@MainActor @Observable
final class AppModel {
    enum Section: String, CaseIterable, Identifiable {
        case overview, organize, duplicates, rename, rules, history
        var id: String { rawValue }
        var title: String {
            switch self {
            case .overview: "Overview"
            case .organize: "Organize"
            case .duplicates: "Duplicates"
            case .rename: "Batch Rename"
            case .rules: "Rules"
            case .history: "History"
            }
        }
        var symbol: String {
            switch self {
            case .overview: "square.grid.2x2"
            case .organize: "folder.badge.gearshape"
            case .duplicates: "doc.on.doc"
            case .rename: "character.cursor.ibeam"
            case .rules: "list.bullet.rectangle"
            case .history: "clock.arrow.circlepath"
            }
        }
    }

    struct Banner: Equatable {
        let message: String
        let isError: Bool
    }

    var section: Section? = .overview
    var selectedFolder: URL?
    var settings: AppSettings { didSet { save() } }
    var history: [BatchRecord] = []
    var duplicateScan: DuplicateScan?
    var scanProgress: Double?
    var banner: Banner?

    let journal: Journal
    private let settingsURL: URL
    private var scanTask: Task<DuplicateScan, Never>?
    private var monitors: [String: FolderMonitor] = [:]
    private var pendingAuto: [String: Task<Void, Never>] = [:]
    private var bannerTask: Task<Void, Never>?

    init(supportDirectory: URL = URL.applicationSupportDirectory.appendingPathComponent("Tidy", isDirectory: true)) {
        settingsURL = supportDirectory.appendingPathComponent("settings.json")
        journal = Journal(directory: supportDirectory.appendingPathComponent("Journal", isDirectory: true))
        if let data = try? Data(contentsOf: settingsURL), let saved = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = saved
        } else {
            settings = AppSettings()
        }
        selectedFolder = folders.first
        reloadHistory()
        settings.watched.forEach(startMonitor)
        if history.contains(where: \.wasInterrupted) {
            show("An earlier operation was interrupted. Review it in History; completed moves can still be undone.", isError: true)
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(settings).write(to: settingsURL, options: .atomic)
        } catch {
            show("Could not save settings: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: Authorized folders

    var folders: [URL] { settings.folders.map { URL(fileURLWithPath: $0, isDirectory: true) } }

    func chooseFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Tidy only changes files inside folders you add here."
        if panel.runModal() == .OK { addFolders(panel.urls) }
    }

    /// Adds folders the user picked or dropped. Files and duplicates are ignored.
    @discardableResult
    func addFolders(_ urls: [URL]) -> Bool {
        let dirs = urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        guard !dirs.isEmpty else {
            show("Drop folders, not files. Tidy works on whole folders.", isError: true)
            return false
        }
        for dir in dirs {
            let path = dir.standardizedFileURL.path
            if !settings.folders.contains(path) { settings.folders.append(path) }
        }
        selectedFolder = URL(fileURLWithPath: dirs[0].standardizedFileURL.path, isDirectory: true)
        return true
    }

    func removeFolder(_ url: URL) {
        setWatching(url, false)
        settings.folders.removeAll { $0 == url.path }
        if selectedFolder == url { selectedFolder = folders.first }
    }

    // MARK: Operations

    /// Applies planned moves unless Dry Run is on. Returns true if anything was attempted.
    /// shortcut: runs on the main thread; fine for hundreds of same-volume moves, move to a background task if batches get huge.
    @discardableResult
    func apply(_ moves: [PlannedMove], kind: BatchKind, root: URL) -> Bool {
        guard !moves.isEmpty else { return false }
        if settings.dryRun {
            show("Dry run: \(moves.count) file\(moves.count == 1 ? "" : "s") would change. Nothing was moved.")
            return false
        }
        do {
            report(try Executor.apply(moves, kind: kind, root: root, allowedRoots: folders, journal: journal), verb: kind == .rename ? "Renamed" : "Moved")
        } catch {
            show("Could not start: \(error.localizedDescription)", isError: true)
        }
        reloadHistory()
        return true
    }

    func trash(_ urls: [URL], root: URL) {
        if settings.dryRun {
            show("Dry run: \(urls.count) file\(urls.count == 1 ? "" : "s") would move to the Trash. Nothing was moved.")
            return
        }
        do {
            let result = try Executor.trash(urls, root: root, allowedRoots: folders, journal: journal)
            report(result, verb: "Moved to Trash:")
            duplicateScan?.remove(Set(urls.filter { !ConflictNamer.isOccupied($0) }))
        } catch {
            show("Could not start: \(error.localizedDescription)", isError: true)
        }
        reloadHistory()
    }

    func undo(_ batch: BatchRecord) {
        do {
            report(try Executor.undo(batch, allowedRoots: folders), verb: "Restored")
        } catch {
            show("Could not undo: \(error.localizedDescription)", isError: true)
        }
        reloadHistory()
    }

    func reloadHistory() { history = journal.load() }

    private func report(_ r: ExecutionResult, verb: String) {
        if r.failures.isEmpty {
            show("\(verb) \(r.completed) file\(r.completed == 1 ? "" : "s").")
        } else {
            let first = r.failures[0]
            show("\(verb) \(r.completed); \(r.failures.count) skipped. \(first.url.lastPathComponent): \(first.message)", isError: true)
        }
    }

    func show(_ message: String, isError: Bool = false) {
        banner = Banner(message: message, isError: isError)
        bannerTask?.cancel()
        bannerTask = Task {
            try? await Task.sleep(for: .seconds(isError ? 10 : 5))
            if !Task.isCancelled { banner = nil }
        }
    }

    // MARK: Duplicates

    func scanDuplicates(in root: URL) async {
        scanTask?.cancel()
        scanProgress = 0
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            DuplicateFinder.scan(root: root, progress: { hashed, total in
                Task { @MainActor in self?.scanProgress = Double(hashed) / Double(max(total, 1)) }
            }, isCancelled: { Task.isCancelled })
        }
        scanTask = task
        let result = await task.value
        if !task.isCancelled {
            duplicateScan = result
            if !result.unreadable.isEmpty {
                show("\(result.unreadable.count) item\(result.unreadable.count == 1 ? "" : "s") could not be read (permissions or unavailable) and were skipped.", isError: true)
            }
        }
        scanProgress = nil
    }

    func cancelScan() { scanTask?.cancel() }

    // MARK: Folder monitoring

    func isWatching(_ url: URL) -> Bool { settings.watched.contains(url.path) }

    func setWatching(_ url: URL, _ on: Bool) {
        if on, !isWatching(url) {
            settings.watched.append(url.path)
            startMonitor(url.path)
            autoOrganize(url)
        } else if !on {
            settings.watched.removeAll { $0 == url.path }
            monitors.removeValue(forKey: url.path)?.cancel()
            pendingAuto.removeValue(forKey: url.path)?.cancel()
        }
    }

    private func startMonitor(_ path: String) {
        guard monitors[path] == nil else { return }
        guard let monitor = FolderMonitor(url: URL(fileURLWithPath: path), onChange: { [weak self] in self?.folderChanged(path) }) else {
            show("Cannot watch \(path): it is unavailable or not readable.", isError: true)
            return
        }
        monitors[path] = monitor
    }

    /// Debounced: waits for a quiet moment so bursts of changes become one batch.
    private func folderChanged(_ path: String) {
        pendingAuto[path]?.cancel()
        pendingAuto[path] = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            autoOrganize(URL(fileURLWithPath: path, isDirectory: true))
        }
    }

    private func autoOrganize(_ root: URL) {
        do {
            let moves = try Organizer.plan(root: root, mode: settings.watchMode, categories: settings.categories, rules: settings.rules)
            apply(moves, kind: .autoOrganize, root: root)
        } catch {
            show("Auto-organize of \(root.lastPathComponent) failed: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: Summary

    var filesOrganized: Int {
        history.filter { $0.kind == .organize || $0.kind == .autoOrganize }.reduce(0) { $0 + $1.count(.done) }
    }
}
