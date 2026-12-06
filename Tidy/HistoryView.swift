import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var selectedID: BatchRecord.ID?
    @State private var confirmingUndo = false

    private var selected: BatchRecord? { model.history.first { $0.id == selectedID } }

    var body: some View {
        if model.history.isEmpty {
            ContentUnavailableView("No History Yet", systemImage: "clock",
                                   description: Text("Every organize, rename and trash operation is journaled here so it can be undone."))
        } else {
            HSplitView {
                List(model.history, selection: $selectedID) { batch in
                    HStack {
                        Image(systemName: batch.kind.symbol).frame(width: 20)
                        VStack(alignment: .leading) {
                            Text("\(batch.kind.title) · \(batch.root.lastPathComponent)")
                            Text(batch.date, format: .dateTime.month().day().hour().minute())
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(status(batch)).font(.caption).foregroundStyle(batch.wasInterrupted ? .orange : .secondary)
                    }
                    .contextMenu {
                        Button("Undo…") { selectedID = batch.id; confirmingUndo = true }.disabled(!batch.canUndo)
                        Button("Show Folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([batch.root]) }
                    }
                }
                .frame(minWidth: 260, idealWidth: 320)

                Group {
                    if let batch = selected {
                        detail(batch)
                    } else {
                        ContentUnavailableView("Select an Operation", systemImage: "clock.arrow.circlepath")
                    }
                }
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            }
            .confirmationDialog("Undo this operation?", isPresented: $confirmingUndo, presenting: selected) { batch in
                Button("Undo \(batch.count(.done)) Change\(batch.count(.done) == 1 ? "" : "s")") { model.undo(batch) }
            } message: { batch in
                Text(batch.kind == .trash
                     ? "Files will be moved back from the Trash to where they were."
                     : "Files will be moved back to where they were. Anything that would be overwritten is skipped.")
            }
            .onAppear { model.reloadHistory() }
        }
    }

    private func detail(_ batch: BatchRecord) -> some View {
        VStack(spacing: 0) {
            Table(batch.entries) {
                TableColumn("From") { entry in
                    HStack {
                        FileIcon(url: entry.to ?? entry.from)
                        Text(entry.from.path(relativeTo: batch.root))
                    }
                }
                TableColumn("To") { entry in
                    Text(entry.to.map { batch.kind == .trash ? "Trash" : $0.path(relativeTo: batch.root) } ?? "—")
                }
                TableColumn("Status") { entry in
                    switch entry.state {
                    case .done: Text("Done")
                    case .undone: Text("Undone").foregroundStyle(.secondary)
                    case .interrupted: Text("Interrupted, not applied").foregroundStyle(.orange)
                    case .failed(let message): Text(message).foregroundStyle(.red).help(message)
                    }
                }
            }
            Divider()
            HStack {
                if batch.wasInterrupted {
                    Label("This batch was interrupted. Completed moves were recovered from the journal.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button("Undo…", systemImage: "arrow.uturn.backward") { confirmingUndo = true }
                    .keyboardShortcut("z")
                    .disabled(!batch.canUndo)
            }
            .padding()
        }
    }

    private func status(_ batch: BatchRecord) -> String {
        var parts: [String] = []
        if batch.count(.done) > 0 { parts.append("\(batch.count(.done)) done") }
        if batch.count(.undone) > 0 { parts.append("\(batch.count(.undone)) undone") }
        let failed = batch.entries.filter { if case .failed = $0.state { true } else { false } }.count
        if failed > 0 { parts.append("\(failed) failed") }
        if batch.wasInterrupted { parts.append("interrupted") }
        return parts.joined(separator: " · ")
    }
}
