import Foundation
import Testing

struct DuplicateFinderTests {
    let fx: Fixture
    init() throws { fx = try Fixture() }

    @Test func sha256MatchesKnownVector() throws {
        let url = try fx.file("abc.txt", "abc")
        #expect(try DuplicateFinder.sha256(of: url) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func groupsIdenticalContentAcrossSubfolders() throws {
        try fx.file("a.txt", "same content")
        try fx.file("deep/nested/a copy.txt", "same content")
        try fx.file("other/a again.txt", "same content")
        try fx.file("b.txt", "diff content")       // same size, different bytes
        try fx.file("empty1.txt", "")
        try fx.file("empty2.txt", "")              // empty files are ignored
        try fx.file(".hidden.txt", "same content") // hidden files are ignored
        try FileManager.default.createSymbolicLink(at: fx.root.appendingPathComponent("link.txt"),
                                                   withDestinationURL: fx.root.appendingPathComponent("a.txt"))

        let scan = DuplicateFinder.scan(root: fx.root)
        #expect(scan.groups.count == 1)
        let group = try #require(scan.groups.first)
        #expect(Set(group.files.map(\.url.lastPathComponent)) == ["a.txt", "a copy.txt", "a again.txt"])
        #expect(group.size == 12)
        #expect(group.wastedBytes == 24)
        #expect(scan.wastedBytes == 24)
    }

    @Test func trashSelectionMustKeepACopy() throws {
        try fx.file("x1", "dup")
        try fx.file("x2", "dup")
        var scan = DuplicateFinder.scan(root: fx.root)
        let group = try #require(scan.groups.first)
        let all = Set(group.files.map(\.url))
        #expect(!group.keepsACopy(whenTrashing: all))
        #expect(group.keepsACopy(whenTrashing: [group.files[1].url]))
        scan.remove([group.files[1].url])
        #expect(scan.groups.isEmpty)
    }

    @Test func cancellationStopsTheScan() throws {
        try fx.file("x1", "dup")
        try fx.file("x2", "dup")
        #expect(DuplicateFinder.scan(root: fx.root, isCancelled: { true }).groups.isEmpty)
    }
}

struct RenamerTests {
    let fx: Fixture
    init() throws { fx = try Fixture() }

    @Test func buildsNamesAndKeepsExtensions() {
        var o = RenameOptions()
        o.prefix = "2026-"
        o.suffix = "_"
        o.numbering = true
        o.start = 9
        o.padding = 3
        #expect(Renamer.newName(for: "IMG_0001.JPG", index: 0, options: o) == "2026-IMG_0001_009.JPG")
        #expect(Renamer.newName(for: "IMG_0002.JPG", index: 1, options: o) == "2026-IMG_0002_010.JPG")

        var r = RenameOptions()
        r.find = "img"
        r.replace = "Trip"
        #expect(Renamer.newName(for: "IMG_0001.jpg", index: 0, options: r) == "Trip_0001.jpg")
        r.caseSensitive = true
        #expect(Renamer.newName(for: "IMG_0001.jpg", index: 0, options: r) == "IMG_0001.jpg")
    }

    @Test func rejectsUnsafeOrEmptyNames() {
        var o = RenameOptions()
        o.prefix = "a/b:"
        #expect(Renamer.newName(for: "x.txt", index: 0, options: o) == "a-b-x.txt")
        o = RenameOptions()
        o.find = "x"
        #expect(Renamer.newName(for: "x.txt", index: 0, options: o) == "x.txt")  // would be empty
        o.prefix = "."
        o.find = ""
        #expect(Renamer.newName(for: "x.txt", index: 0, options: o) == "x.txt")  // would be hidden
    }

    @Test func planAvoidsExistingAndIntraBatchConflicts() throws {
        let a = try fx.file("a.txt")
        let b = try fx.file("b.txt")
        try fx.file("new.txt")
        var o = RenameOptions()
        o.find = "a"
        o.replace = "new"
        // a.txt -> new.txt is taken, so it becomes "new 2.txt".
        #expect(Renamer.plan(files: [a], options: o).map(\.destination.lastPathComponent) == ["new 2.txt"])

        var all = RenameOptions()
        all.prefix = "p"
        all.find = "b"
        all.replace = "a"   // a.txt -> pa.txt, b.txt -> pa.txt: second gets a number
        #expect(Renamer.plan(files: [a, b], options: all).map(\.destination.lastPathComponent) == ["pa.txt", "pa 2.txt"])
        #expect(Renamer.plan(files: [a, b], options: RenameOptions()).isEmpty)
    }
}
