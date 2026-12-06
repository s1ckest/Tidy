import Foundation
import Testing

struct JournalTests {
    let fx: Fixture
    init() throws { fx = try Fixture() }

    private func organize() throws -> ExecutionResult {
        let plan = try Organizer.plan(root: fx.root, mode: .category, categories: SortCategory.defaults, rules: [])
        return try Executor.apply(plan, kind: .organize, root: fx.root, allowedRoots: fx.roots, journal: fx.journal)
    }

    @Test func organizeThenUndoRestoresEverything() throws {
        try fx.file("photo.jpg", "p")
        try fx.file("doc.pdf", "d")
        try fx.file("Images/photo.jpg", "existing")

        let result = try organize()
        #expect(result.completed == 2)
        #expect(result.failures.isEmpty)
        #expect(try fx.read("Images/photo.jpg") == "existing")  // never overwritten
        #expect(try fx.read("Images/photo 2.jpg") == "p")
        #expect(try fx.read("Documents/doc.pdf") == "d")

        let batch = try #require(fx.journal.load().first)
        #expect(batch.kind == .organize)
        #expect(batch.count(.done) == 2)
        #expect(batch.createdDirectories.map(\.lastPathComponent) == ["Documents"])

        let undo = try Executor.undo(batch, allowedRoots: fx.roots)
        #expect(undo.completed == 2)
        #expect(try fx.read("photo.jpg") == "p")
        #expect(try fx.read("doc.pdf") == "d")
        #expect(try fx.read("Images/photo.jpg") == "existing")
        #expect(!fx.exists("Documents"))  // created by the batch and now empty
        #expect(fx.exists("Images"))      // pre-existing folder is kept

        let after = try #require(fx.journal.load().first)
        #expect(after.count(.undone) == 2)
        #expect(!after.canUndo)
    }

    @Test func renameThenUndo() throws {
        let a = try fx.file("IMG_1.jpg", "1")
        let b = try fx.file("IMG_2.jpg", "2")
        var o = RenameOptions()
        o.find = "IMG_"
        o.replace = "Trip "
        let plan = Renamer.plan(files: [a, b], options: o)
        let r = try Executor.apply(plan, kind: .rename, root: fx.root, allowedRoots: fx.roots, journal: fx.journal)
        #expect(r.completed == 2)
        #expect(try fx.read("Trip 1.jpg") == "1")
        _ = try Executor.undo(try #require(fx.journal.load().first), allowedRoots: fx.roots)
        #expect(try fx.read("IMG_1.jpg") == "1")
        #expect(try fx.read("IMG_2.jpg") == "2")
    }

    @Test func refusesMovesOutsideAuthorizedFolders() throws {
        let a = try fx.file("a.txt")
        let outside = fx.root.deletingLastPathComponent().appendingPathComponent("a.txt")
        let r = try Executor.apply([PlannedMove(source: a, destination: outside)], kind: .organize,
                                   root: fx.root, allowedRoots: fx.roots, journal: fx.journal)
        #expect(r.completed == 0)
        #expect(r.failures.count == 1)
        #expect(fx.exists("a.txt"))
        #expect(!ConflictNamer.isOccupied(outside))
    }

    @Test func fileAppearingAfterPreviewIsNotOverwritten() throws {
        try fx.file("a.txt", "mine")
        let plan = try Organizer.plan(root: fx.root, mode: .category, categories: SortCategory.defaults, rules: [])
        try fx.file("Documents/a.txt", "appeared later")
        let r = try Executor.apply(plan, kind: .organize, root: fx.root, allowedRoots: fx.roots, journal: fx.journal)
        #expect(r.completed == 1)
        #expect(try fx.read("Documents/a.txt") == "appeared later")
        #expect(try fx.read("Documents/a 2.txt") == "mine")
    }

    @Test func undoSkipsWhenOriginalPlaceIsTaken() throws {
        try fx.file("a.txt", "moved")
        _ = try organize()
        try fx.file("a.txt", "new file with the same name")
        let r = try Executor.undo(try #require(fx.journal.load().first), allowedRoots: fx.roots)
        #expect(r.completed == 0)
        #expect(r.failures.count == 1)
        #expect(try fx.read("a.txt") == "new file with the same name")
        #expect(try fx.read("Documents/a.txt") == "moved")
    }

    /// Simulates a crash: intent written, move performed, but no "done" line.
    @Test func recoversInterruptedBatchFromDisk() throws {
        let moved = try fx.file("moved.txt", "m")
        try fx.file("notmoved.txt", "n")
        let writer = try fx.journal.begin(kind: .organize, root: fx.root)
        let dir = fx.root.appendingPathComponent("Documents")
        try writer.append(JournalEvent(e: .mkdir, to: dir.path))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        try writer.append(JournalEvent(e: .intent, i: 0, from: moved.path, to: dir.appendingPathComponent("moved.txt").path))
        try FileManager.default.moveItem(at: moved, to: dir.appendingPathComponent("moved.txt"))
        try writer.append(JournalEvent(e: .intent, i: 1, from: fx.root.appendingPathComponent("notmoved.txt").path,
                                       to: dir.appendingPathComponent("notmoved.txt").path))
        writer.close()
        // Torn final line from a crash mid-write.
        let handle = try FileHandle(forWritingTo: fx.journal.load()[0].fileURL)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"e":"do"#.utf8))
        try handle.close()

        let batch = try #require(fx.journal.load().first)
        #expect(batch.entries.map(\.state) == [.done, .interrupted])
        #expect(batch.wasInterrupted)
        let r = try Executor.undo(batch, allowedRoots: fx.roots)
        #expect(r.completed == 1)
        #expect(try fx.read("moved.txt") == "m")
        #expect(try fx.read("notmoved.txt") == "n")
        #expect(!fx.exists("Documents"))
    }

    /// Uses the real Trash; the undo puts the temp file straight back.
    @Test func trashThenUndoRestores() throws {
        let dup = try fx.file("dup copy.txt", "dup")
        let r = try Executor.trash([dup], root: fx.root, allowedRoots: fx.roots, journal: fx.journal)
        #expect(r.completed == 1)
        #expect(!fx.exists("dup copy.txt"))
        let batch = try #require(fx.journal.load().first)
        #expect(batch.kind == .trash)
        let trashed = try #require(batch.entries.first?.to)
        #expect(ConflictNamer.isOccupied(trashed))
        let u = try Executor.undo(batch, allowedRoots: fx.roots)
        #expect(u.completed == 1)
        #expect(try fx.read("dup copy.txt") == "dup")
    }

    @Test func trashRefusesFilesOutsideRoots() throws {
        let r = try Executor.trash([URL(fileURLWithPath: "/etc/hosts")], root: fx.root, allowedRoots: fx.roots, journal: fx.journal)
        #expect(r.completed == 0)
        #expect(ConflictNamer.isOccupied(URL(fileURLWithPath: "/etc/hosts")))
    }
}
