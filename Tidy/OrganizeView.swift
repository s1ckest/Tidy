import SwiftUI

struct OrganizeView: View {
    @Environment(AppModel.self) private var model
    @State private var mode: OrganizeMode = .category
    @State private var plan: [PlannedMove]?
    @State private var selection = Set<URL>()
    @State private var error: String?

    var body: some View {
        if let root = model.selectedFolder {
            VStack(spacing: 0) {
                HStack {
                    FolderPicker()
                    Picker("Organize by", selection: $mode) {
                        ForEach(OrganizeMode.allCases) { Text($0.title).tag($0) }
                    }
                    .frame(maxWidth: 260)
                    Spacer()
                    Button("Preview", systemImage: "eye") { preview(root) }
                        .keyboardShortcut("r")
                        .help("List every proposed move without changing anything (⌘R)")
                }
                .padding()

                Group {
                if let plan {
                    if plan.isEmpty {
                        ContentUnavailableView("Nothing to Organize", systemImage: "checkmark.circle",
                                               description: Text("No top-level files in \(root.lastPathComponent) match \(mode.title)."))
                    } else {
                        Table(plan, selection: $selection) {
                            TableColumn("File") { move in
                                HStack { FileIcon(url: move.source); Text(move.source.lastPathComponent) }
                            }
                            TableColumn("Moves To") { move in
                                HStack {
                                    Text(move.destination.path(relativeTo: root))
                                    if move.wasRenamedForConflict {
                                        Text("renamed: name taken").font(.caption).foregroundStyle(.orange)
                                    }
                                }
                            }
                        }
                        .contextMenu(forSelectionType: URL.self) { FileActions(urls: Array($0)) }
                    }
                } else {
                    ContentUnavailableView {
                        Label("Preview First", systemImage: "eye")
                    } description: {
                        Text(error ?? "Tidy shows every proposed move before anything changes. Only files directly inside \(root.lastPathComponent) are organized; subfolders are left alone.")
                    } actions: {
                        Button("Preview") { preview(root) }
                    }
                }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                HStack {
                    Text(summary).foregroundStyle(.secondary)
                    Spacer()
                    Button(model.settings.dryRun ? "Simulate" : "Organize \(plan?.count ?? 0) Files") {
                        if let plan, model.apply(plan, kind: .organize, root: root) { self.plan = nil }
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(plan?.isEmpty ?? true)
                }
                .padding()
            }
            .onChange(of: mode) { plan = nil }
            .onChange(of: model.selectedFolder) { plan = nil }
            .onChange(of: model.settings.categories) { plan = nil }
            .onChange(of: model.settings.rules) { plan = nil }
        } else {
            NoFolderView()
        }
    }

    private var summary: String {
        guard let plan, !plan.isEmpty else { return "Existing files are never overwritten; conflicting names get a number." }
        let folders = Set(plan.map { $0.destination.deletingLastPathComponent() }).count
        return "\(plan.count) file\(plan.count == 1 ? "" : "s") into \(folders) folder\(folders == 1 ? "" : "s"). Undo anytime from History."
    }

    private func preview(_ root: URL) {
        do {
            plan = try Organizer.plan(root: root, mode: mode, categories: model.settings.categories, rules: model.settings.rules)
            error = nil
        } catch {
            plan = nil
            self.error = "Could not read \(root.lastPathComponent): \(error.localizedDescription)"
        }
    }
}
