import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Summary") {
                LabeledContent("Authorized folders", value: "\(model.folders.count)")
                LabeledContent("Files organized", value: "\(model.filesOrganized)")
                LabeledContent("Operations in history", value: "\(model.history.count)")
                if let scan = model.duplicateScan {
                    LabeledContent("Storage used by duplicates",
                                   value: "\(formatBytes(scan.wastedBytes)) in \(scan.groups.count) group\(scan.groups.count == 1 ? "" : "s")")
                } else {
                    LabeledContent("Storage used by duplicates") {
                        Button("Scan in Duplicates") { model.section = .duplicates }
                            .buttonStyle(.link)
                    }
                }
                if model.settings.dryRun {
                    Label("Dry Run is on: nothing on disk will change.", systemImage: "eye.fill")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                if model.folders.isEmpty {
                    Text("No folders yet. Click Add Folder or drag folders into this window.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.folders, id: \.self) { url in
                    HStack {
                        FileIcon(url: url, size: 28)
                        VStack(alignment: .leading) {
                            Text(url.lastPathComponent)
                            Text(url.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Toggle("Watch", isOn: Binding(get: { model.isWatching(url) }, set: { model.setWatching(url, $0) }))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .help("Automatically organize new files in this folder by \(model.settings.watchMode.title)")
                    }
                    .contextMenu {
                        FileActions(urls: [url])
                        Divider()
                        Button("Organize…") { model.selectedFolder = url; model.section = .organize }
                        Button("Find Duplicates…") { model.selectedFolder = url; model.section = .duplicates }
                        Divider()
                        Button("Remove from Tidy") { model.removeFolder(url) }
                    }
                }
            } header: {
                HStack {
                    Text("Folders")
                    Spacer()
                    Button("Add Folder…", systemImage: "plus") { model.chooseFolders() }
                        .buttonStyle(.borderless)
                }
            } footer: {
                Text("Tidy only changes files inside these folders. Removing a folder from Tidy does not touch its files.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Folder Monitoring") {
                Picker("Watched folders are organized by", selection: $model.settings.watchMode) {
                    ForEach(OrganizeMode.allCases) { Text($0.title).tag($0) }
                }
                Text("New files in watched folders are organized about two seconds after they appear. Each run is recorded in History and can be undone. Partial downloads are skipped.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
