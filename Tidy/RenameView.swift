import SwiftUI

struct RenameView: View {
    @Environment(AppModel.self) private var model
    @State private var options = RenameOptions()
    @State private var files: [FileFacts] = []
    @State private var selection = Set<URL>()
    @State private var loadError: String?

    var body: some View {
        if let root = model.selectedFolder {
            VStack(spacing: 0) {
                HStack {
                    FolderPicker()
                    Spacer()
                    Button("Reload", systemImage: "arrow.clockwise") { load(root) }
                        .keyboardShortcut("r")
                }
                .padding([.horizontal, .top])

                Form {
                    HStack {
                        TextField("Prefix", text: $options.prefix)
                        TextField("Suffix", text: $options.suffix)
                    }
                    HStack {
                        TextField("Find", text: $options.find)
                        TextField("Replace with", text: $options.replace)
                        Toggle("Match case", isOn: $options.caseSensitive)
                    }
                    HStack {
                        Toggle("Add number", isOn: $options.numbering)
                        Stepper("Start at \(options.start)", value: $options.start, in: 0...99_999)
                            .disabled(!options.numbering)
                        Stepper("Digits: \(options.padding)", value: $options.padding, in: 1...6)
                            .disabled(!options.numbering)
                    }
                }
                .padding()

                Group {
                if files.isEmpty {
                    ContentUnavailableView("No Files", systemImage: "doc",
                                           description: Text(loadError ?? "\(root.lastPathComponent) has no files directly inside it."))
                } else {
                    Table(files, selection: $selection) {
                        TableColumn("Current Name") { file in
                            HStack { FileIcon(url: file.url); Text(file.name) }
                        }
                        TableColumn("New Name") { file in
                            if let dest = newNames[file.url] {
                                Text(dest.lastPathComponent).foregroundStyle(Color.accentColor)
                            } else {
                                Text("—").foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .contextMenu(forSelectionType: URL.self) { FileActions(urls: Array($0)) }
                }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                HStack {
                    Text(selection.isEmpty ? "Renaming all \(files.count) files. Select rows to rename only some."
                                           : "Renaming \(targets.count) selected file\(targets.count == 1 ? "" : "s").")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(model.settings.dryRun ? "Simulate" : "Rename \(plan.count) Files") {
                        if model.apply(plan, kind: .rename, root: root) {
                            options = RenameOptions()  // a second ⌘↩ must not rename again
                            load(root)
                        }
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(plan.isEmpty)
                }
                .padding()
            }
            .onAppear { load(root) }
            .onChange(of: model.selectedFolder) { if let url = model.selectedFolder { load(url) } }
        } else {
            NoFolderView()
        }
    }

    private var targets: [URL] {
        files.map(\.url).filter { selection.isEmpty || selection.contains($0) }
    }

    private var plan: [PlannedMove] { Renamer.plan(files: targets, options: options) }

    private var newNames: [URL: URL] {
        Dictionary(uniqueKeysWithValues: plan.map { ($0.source, $0.destination) })
    }

    private func load(_ root: URL) {
        selection = []
        do {
            files = try Organizer.topLevelFiles(in: root)
            loadError = nil
        } catch {
            files = []
            loadError = "Could not read \(root.lastPathComponent): \(error.localizedDescription)"
        }
    }
}
