import SwiftUI

struct DuplicatesView: View {
    @Environment(AppModel.self) private var model
    @State private var selected = Set<URL>()
    @State private var confirmingTrash = false

    var body: some View {
        if let root = model.selectedFolder {
            VStack(spacing: 0) {
                HStack {
                    FolderPicker()
                    Spacer()
                    if let progress = model.scanProgress {
                        ProgressView(value: progress).frame(width: 120)
                        Button("Cancel") { model.cancelScan() }
                            .keyboardShortcut(.cancelAction)
                    } else {
                        Menu("Select") {
                            Button("Keep Oldest in Each Group") { selectAllBut { $0.first } }
                            Button("Keep Newest in Each Group") { selectAllBut { $0.last } }
                            Divider()
                            Button("Clear Selection") { selected = [] }
                        }
                        .fixedSize()
                        .disabled(groups.isEmpty)
                        Button("Scan", systemImage: "magnifyingglass") { scan(root) }
                            .keyboardShortcut("r")
                            .help("Find files with identical contents in this folder and its subfolders (⌘R)")
                    }
                }
                .padding()

                content(root)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                HStack {
                    if let scan = model.duplicateScan, scan.root == root {
                        Text("\(scan.groups.count) group\(scan.groups.count == 1 ? "" : "s") · \(formatBytes(scan.wastedBytes)) used by extra copies · \(scan.filesScanned) files checked")
                            .foregroundStyle(.secondary)
                    }
                    if !unsafeGroups.isEmpty {
                        Label("Keep at least one copy in every group", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Button("Move \(selected.count) to Trash…", systemImage: "trash") { confirmingTrash = true }
                        .disabled(selected.isEmpty || !unsafeGroups.isEmpty)
                        .keyboardShortcut(.delete, modifiers: .command)
                }
                .padding()
            }
            .confirmationDialog("Move \(selected.count) file\(selected.count == 1 ? "" : "s") to the Trash?", isPresented: $confirmingTrash) {
                Button("Move to Trash", role: .destructive) {
                    model.trash(Array(selected), root: root)
                    selected = selected.filter { ConflictNamer.isOccupied($0) }
                }
            } message: {
                Text("Nothing is deleted permanently. You can undo this from History or restore the files from the Trash.")
            }
            .onChange(of: model.selectedFolder) { selected = [] }
        } else {
            NoFolderView()
        }
    }

    private var groups: [DuplicateGroup] {
        model.duplicateScan?.root == model.selectedFolder ? model.duplicateScan?.groups ?? [] : []
    }

    private var unsafeGroups: [DuplicateGroup] {
        groups.filter { !$0.keepsACopy(whenTrashing: selected) }
    }

    @ViewBuilder
    private func content(_ root: URL) -> some View {
        if model.scanProgress != nil {
            ProgressView("Comparing files…").frame(maxHeight: .infinity)
        } else if model.duplicateScan?.root != root {
            ContentUnavailableView {
                Label("Find Duplicates", systemImage: "doc.on.doc")
            } description: {
                Text("Files are compared by size, then by SHA-256 content hash, so only exact copies are found. Symlinks and hidden files are skipped.")
            } actions: {
                Button("Scan \(root.lastPathComponent)") { scan(root) }
            }
        } else if groups.isEmpty {
            ContentUnavailableView("No Duplicates", systemImage: "checkmark.circle",
                                   description: Text("No exact copies were found in \(root.lastPathComponent)."))
        } else {
            List {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.files) { file in
                            Toggle(isOn: Binding(
                                get: { selected.contains(file.url) },
                                set: { if $0 { selected.insert(file.url) } else { selected.remove(file.url) } })
                            ) {
                                HStack {
                                    FileIcon(url: file.url, size: 20)
                                    VStack(alignment: .leading) {
                                        Text(file.url.lastPathComponent)
                                        Text(file.url.deletingLastPathComponent().path(relativeTo: root.deletingLastPathComponent()))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(file.modified, format: .dateTime.year().month().day().hour().minute())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .contextMenu { FileActions(urls: [file.url]) }
                        }
                    } header: {
                        Text("\(group.files.count) copies · \(formatBytes(group.size)) each · \(formatBytes(group.wastedBytes)) reclaimable")
                    }
                }
            }
        }
    }

    private func scan(_ root: URL) {
        selected = []
        Task { await model.scanDuplicates(in: root) }
    }

    private func selectAllBut(_ keep: ([DuplicateFile]) -> DuplicateFile?) {
        selected = Set(groups.flatMap { group in
            let kept = keep(group.files)?.url
            return group.files.map(\.url).filter { $0 != kept }
        })
    }
}
