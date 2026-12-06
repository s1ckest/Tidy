# Tidy

A lightweight native macOS app (Swift, SwiftUI, Foundation, CryptoKit) that organizes files and folders, finds exact duplicates, batch-renames, and can undo what it did.

Everything stays on your Mac: no network access, no accounts, no telemetry.

## Features

- **Folders you authorize.** Add folders with the native folder picker (⌘O) or by dragging them into the window. Tidy never changes anything outside them.
- **Organize** the files directly inside a folder by file type (your own editable categories), extension, date created, date modified, name (A–Z) or custom rules. Every move is previewed first (⌘R) and applied with ⌘↩.
- **Custom rules**: "if name / extension / size / age … contains, begins with, ends with, is, matches regex, is greater/less than … move to folder". First match wins; reorder by dragging.
- **Duplicates**: files are grouped by size and then compared by SHA-256, so only exact copies are reported. Each group shows size, location and modification date. Selected copies go to the Trash only after you confirm, and Tidy won't let you trash every copy in a group.
- **Batch rename** with prefix, suffix, find & replace (optionally case-sensitive) and numbering, with a live preview of every new name.
- **History and undo**: every batch is recorded in a local journal and can be undone from History, including moves to the Trash.
- **Folder monitoring**: switch on Watch for a folder and new files are organized automatically a couple of seconds after they appear. Each run shows up in History, and partial downloads (`.crdownload`, `.download`, `.part`…) are skipped.
- **Dry Run** (toolbar): preview everything, including monitoring, without changing anything on disk.
- **Overview** shows how many files have been organized and how much space duplicates take up.
- Sidebar navigation (⌘1–⌘6), Finder icons, context menus (Show in Finder, Open, Copy Path), and light and dark mode.

## Safety model

| Guarantee | How |
|---|---|
| Nothing is ever deleted permanently | The only removal is `FileManager.trashItem`, behind a confirmation dialog. Undo deletes nothing except empty folders that Tidy itself created (a leftover `.DS_Store` is the only exception). |
| No silent overwrites | Destinations get Finder-style names (`photo 2.jpg`). Each name is checked again right before the move, and `moveItem` refuses to overwrite. |
| Only authorized folders | `PathGuard` resolves symlinks on the path and rejects any source or destination outside the authorized folders, so a symlinked subfolder that points elsewhere is refused. Rule destinations containing `..`, `/…` or `~` are rejected. |
| Symlinks are not followed | Organizing and duplicate scans skip symlinks, hidden files and package contents. |
| Interrupted batches can be recovered | A write-ahead journal (JSON Lines, `fsync` after every line) records each `intent` before the move and `done` after it. On load, an intent with no outcome is resolved by checking the disk. A torn last line is ignored. |
| Errors don't stop a batch | Permission errors, files that vanished and name conflicts are recorded per file and shown in a banner and in History. |

The app is **not sandboxed**. Instead of sandbox bookmarks, the folder list in Settings is the authorization boundary, and every operation is checked against it. This keeps local ad-hoc builds simple. If you want to ship a sandboxed build, add security-scoped bookmarks where folders are added.

Data lives in `~/Library/Application Support/Tidy/` (`settings.json` and `Journal/*.jsonl`).

## Requirements

- macOS 14 or later
- Xcode 16 or later to build (the project uses folder-synchronized groups; it was developed with Xcode 27.2)

## Build and run

Open `Tidy.xcodeproj` in Xcode and press ⌘R. Or, from the command line:

```bash
xcodebuild build -project Tidy.xcodeproj -scheme Tidy -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData
```

```bash
open build/DerivedData/Build/Products/Debug/Tidy.app
```

Use `arch=x86_64` on an Intel Mac.

## Test

The tests use Swift Testing and build their own throwaway fixtures in the system temp folder. They cover the organizer, conflict naming, path guarding, duplicate detection, renaming, and the journal and undo, including recovery from a simulated crash.

```bash
xcodebuild test -project Tidy.xcodeproj -scheme Tidy -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData
```

One test (`trashThenUndoRestores`) really moves a temp file to your Trash and then restores it with undo.

### Sample data for trying the app

```bash
Scripts/make-fixture.sh
```

This creates `Fixture/` (git-ignored) with three folders:

- `Inbox/`: mixed files, a name conflict with `Images/photo.jpg`, a partial download, and a symlink pointing outside.
- `Duplicates/`: three identical copies in nested folders, a same-size impostor, and empty files.
- `Rename/`: camera-style `IMG_000N.JPG` files.

Add those folders in Tidy and try each section.

## Export a runnable `.app`

**Xcode:** Product ▸ Archive, then Distribute App ▸ Custom ▸ Copy App. The project signs ad hoc ("Sign to Run Locally"), so no Apple Developer account is needed.

**Command line:**

```bash
xcodebuild archive -project Tidy.xcodeproj -scheme Tidy -configuration Release -destination 'generic/platform=macOS' -archivePath build/Tidy.xcarchive
```

```bash
xcodebuild -exportArchive -archivePath build/Tidy.xcarchive -exportPath build/export -exportOptionsPlist Scripts/ExportOptions.plist
```

The result is `build/export/Tidy.app`, a universal (arm64 + x86_64) build that is ad-hoc signed. Copy it to `/Applications` if you like.

### Notes on ad-hoc signing

- The app runs on the Mac that built it. Ad-hoc signatures carry no developer identity, and the app isn't notarized.
- If you copy it to another Mac, Gatekeeper will block it. Right-click ▸ Open once, or allow it in System Settings ▸ Privacy & Security. Only do this for builds you made yourself.
- To distribute it properly, set your team in Signing & Capabilities, enable the Hardened Runtime, export with method `developer-id`, and notarize with `xcrun notarytool`.

## Project layout

```
Engine/      File logic shared by the app and the tests (no UI)
  Organizer.swift        modes, categories, rules, planning
  ConflictNamer.swift    Finder-style unique names, PlannedMove
  PathGuard.swift        authorized-folder and symlink checks, errors
  DuplicateFinder.swift  size grouping + streaming SHA-256
  Renamer.swift          batch rename planning
  Journal.swift          write-ahead journal and history reconstruction
  Executor.swift         apply / trash / undo
Tidy/        SwiftUI app (model, views, folder monitor)
TidyTests/   Swift Testing unit tests and a temp-folder fixture
Scripts/     make-fixture.sh, ExportOptions.plist
```

## Limitations

- Organize works on the files directly inside a folder. Its subfolders are left alone, so running it again is harmless.
- During a batch rename, a target name held by another file in the same batch counts as taken (it gets ` 2`), so swapping two names takes two passes.
- Folder monitoring watches only the folder's direct contents, and only while Tidy is running.
- Large organize, rename and undo batches run on the main thread. Duplicate scans run in the background and can be cancelled.

## License

MIT. See [LICENSE](LICENSE).
