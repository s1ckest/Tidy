import AppKit
import SwiftUI

/// The Finder icon for a file or folder.
struct FileIcon: View {
    let url: URL
    var size: CGFloat = 16

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Reveal / Open / Copy Path, used in every file list's context menu.
struct FileActions: View {
    let urls: [URL]

    var body: some View {
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(urls) }
        if urls.count == 1 {
            Button("Open") { NSWorkspace.shared.open(urls[0]) }
        }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
        }
    }
}

/// Picks one of the authorized folders, or adds a new one.
struct FolderPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack {
            Picker("Folder", selection: $model.selectedFolder) {
                if model.folders.isEmpty { Text("No folders yet").tag(URL?.none) }
                ForEach(model.folders, id: \.self) { url in
                    Text(url.lastPathComponent).tag(Optional(url))
                }
            }
            .frame(maxWidth: 280)
            Button("Add Folder…", systemImage: "folder.badge.plus") { model.chooseFolders() }
                .help("Authorize another folder (⌘O)")
        }
    }
}

/// Shown when no folder has been authorized yet.
struct NoFolderView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("Add a Folder", systemImage: "folder.badge.plus")
        } description: {
            Text("Choose a folder or drag one into this window. Tidy never touches files outside the folders you add.")
        } actions: {
            Button("Choose Folder…") { model.chooseFolders() }
                .buttonStyle(.borderedProminent)
        }
    }
}

extension URL {
    func path(relativeTo root: URL) -> String {
        let base = root.standardizedFileURL.path
        let full = standardizedFileURL.path
        return full.hasPrefix(base + "/") ? String(full.dropFirst(base.count + 1)) : full
    }
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
