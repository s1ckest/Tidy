import Foundation
import Testing

struct OrganizerTests {
    let fx: Fixture
    init() throws { fx = try Fixture() }

    private func destinations(_ mode: OrganizeMode, rules: [SortRule] = [], categories: [SortCategory] = SortCategory.defaults) throws -> [String: String] {
        let plan = try Organizer.plan(root: fx.root, mode: mode, categories: categories, rules: rules, now: Fixture.date(2026, 6, 1))
        let rootLength = fx.root.standardizedFileURL.path.count + 1
        return Dictionary(uniqueKeysWithValues: plan.map {
            ($0.source.lastPathComponent, String($0.destination.standardizedFileURL.path.dropFirst(rootLength)))
        })
    }

    @Test func byFileTypeUsesCategoriesAndOther() throws {
        try fx.file("photo.JPG")
        try fx.file("report.pdf")
        try fx.file("mystery.xyz")
        try fx.file("Images/already.png")  // inside a subfolder: never touched
        try fx.file(".hidden.png")
        let d = try destinations(.category)
        #expect(d == ["photo.JPG": "Images/photo.JPG", "report.pdf": "Documents/report.pdf", "mystery.xyz": "Other/mystery.xyz"])
    }

    @Test func userDefinedCategories() throws {
        try fx.file("a.log")
        try fx.file("b.txt")
        let d = try destinations(.category, categories: [SortCategory(name: "Logs/Server", extensions: ["log"])])
        #expect(d["a.log"] == "Logs/Server/a.log")
        #expect(d["b.txt"] == "Other/b.txt")
    }

    @Test func byExtensionAndName() throws {
        try fx.file("song.mp3")
        try fx.file("README")
        try fx.file("2024 notes.txt")
        try fx.file("_draft.md")
        #expect(try destinations(.fileExtension) == ["song.mp3": "MP3/song.mp3", "README": "No Extension/README",
                                                     "2024 notes.txt": "TXT/2024 notes.txt", "_draft.md": "MD/_draft.md"])
        #expect(try destinations(.filename) == ["song.mp3": "S/song.mp3", "README": "R/README",
                                                "2024 notes.txt": "0-9/2024 notes.txt", "_draft.md": "#/_draft.md"])
    }

    @Test func byModificationAndCreationDate() throws {
        try fx.file("old.txt", modified: Fixture.date(2023, 3, 15), created: Fixture.date(2022, 11, 2))
        #expect(try destinations(.modificationDate)["old.txt"] == "2023-03/old.txt")
        #expect(try destinations(.creationDate)["old.txt"] == "2022-11/old.txt")
    }

    @Test func customRulesFirstMatchWinsAndDisabledSkipped() throws {
        try fx.file("Screenshot 2026-01-01.png")
        try fx.file("invoice-042.pdf")
        try fx.file("big.bin", String(repeating: "z", count: 4096))
        try fx.file("stale.txt", modified: Fixture.date(2025, 1, 1))
        try fx.file("untouched.txt")
        let rules = [
            SortRule(isEnabled: false, field: .name, comparison: .contains, value: "Screenshot", destination: "Never"),
            SortRule(field: .name, comparison: .beginsWith, value: "screenshot", destination: "Screenshots"),
            SortRule(field: .name, comparison: .matchesRegex, value: #"invoice-\d+"#, destination: "Finance/Invoices"),
            SortRule(field: .sizeKB, comparison: .greaterThan, value: "3", destination: "Large"),
            SortRule(field: .ageDays, comparison: .greaterThan, value: "100", destination: "Archive"),
        ]
        let d = try destinations(.rules, rules: rules)
        #expect(d == ["Screenshot 2026-01-01.png": "Screenshots/Screenshot 2026-01-01.png",
                      "invoice-042.pdf": "Finance/Invoices/invoice-042.pdf",
                      "big.bin": "Large/big.bin",
                      "stale.txt": "Archive/stale.txt"])
    }

    @Test func ruleDestinationsCannotEscapeTheRoot() throws {
        try fx.file("a.txt")
        for bad in ["../outside", "/etc", "~/Desktop", "a/../../b", "  "] {
            let rule = SortRule(field: .fileExtension, comparison: .equals, value: "txt", destination: bad)
            #expect(try destinations(.rules, rules: [rule]).isEmpty, "destination \(bad)")
        }
    }

    @Test func skipsSymlinksAndInProgressDownloads() throws {
        try fx.file("movie.mp4.crdownload")
        try FileManager.default.createSymbolicLink(at: fx.root.appendingPathComponent("link.txt"),
                                                   withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        #expect(try destinations(.category).isEmpty)
    }

    @Test func conflictWithExistingFileGetsNumberedName() throws {
        try fx.file("photo.jpg", "new")
        try fx.file("Images/photo.jpg", "old")
        try fx.file("Images/photo 2.jpg", "older")
        #expect(try destinations(.category)["photo.jpg"] == "Images/photo 3.jpg")
    }
}

struct ConflictNamerTests {
    let fx: Fixture
    init() throws { fx = try Fixture() }

    @Test func picksFinderStyleNames() throws {
        let a = try fx.file("a.txt")
        #expect(ConflictNamer.uniqueURL(for: a, reserved: []).lastPathComponent == "a 2.txt")
        let reserved: Set = [ConflictNamer.key(fx.root.appendingPathComponent("a 2.txt"))]
        #expect(ConflictNamer.uniqueURL(for: a, reserved: reserved).lastPathComponent == "a 3.txt")
        let noExt = try fx.file("Makefile")
        #expect(ConflictNamer.uniqueURL(for: noExt, reserved: []).lastPathComponent == "Makefile 2")
        #expect(ConflictNamer.uniqueURL(for: fx.root.appendingPathComponent("free.txt"), reserved: []).lastPathComponent == "free.txt")
    }

    @Test func danglingSymlinkCountsAsOccupied() throws {
        let link = fx.root.appendingPathComponent("gone.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: "/nonexistent/x"))
        #expect(ConflictNamer.uniqueURL(for: link, reserved: []).lastPathComponent == "gone 2.txt")
    }
}

struct PathGuardTests {
    let fx: Fixture
    init() throws { fx = try Fixture() }

    @Test func acceptsOnlyPathsStrictlyInsideRoots() throws {
        #expect(PathGuard.isInside(fx.root.appendingPathComponent("a/b.txt"), roots: fx.roots))
        #expect(!PathGuard.isInside(fx.root, roots: fx.roots))
        #expect(!PathGuard.isInside(fx.root.appendingPathComponent("../escape.txt"), roots: fx.roots))
        #expect(!PathGuard.isInside(URL(fileURLWithPath: "/etc/hosts"), roots: fx.roots))
        #expect(!PathGuard.isInside(URL(fileURLWithPath: fx.root.path + "-sibling/x"), roots: fx.roots))
    }

    @Test func symlinkedFolderPointingOutsideIsRejected() throws {
        let outside = fx.root.deletingLastPathComponent().appendingPathComponent("Outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: fx.root.appendingPathComponent("Images"), withDestinationURL: outside)
        #expect(!PathGuard.isInside(fx.root.appendingPathComponent("Images/photo.jpg"), roots: fx.roots))
        // The link itself is inside (moving a link never follows it).
        #expect(PathGuard.isInside(fx.root.appendingPathComponent("Images"), roots: fx.roots))
    }
}
