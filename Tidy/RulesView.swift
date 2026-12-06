import SwiftUI

struct RulesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                ForEach($model.settings.categories) { $category in
                    HStack {
                        TextField("Folder name", text: $category.name)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 150)
                        ExtensionsField(extensions: $category.extensions)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                        Button("Delete", systemImage: "minus.circle") {
                            model.settings.categories.removeAll { $0.id == category.id }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
                .onMove { model.settings.categories.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                HStack {
                    Text("File Type Categories")
                    Spacer()
                    Button("Restore Defaults") { model.settings.categories = SortCategory.defaults }
                        .buttonStyle(.borderless)
                    Button("Add Category", systemImage: "plus") {
                        model.settings.categories.append(SortCategory(name: "New Category", extensions: []))
                    }
                    .buttonStyle(.borderless)
                }
            } footer: {
                Text("Used by Organize ▸ File Type. Extensions are comma-separated; press Return to save. Unmatched files go to “Other”. A name like “Work/Invoices” creates nested folders.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                if model.settings.rules.isEmpty {
                    Text("No rules yet.").foregroundStyle(.secondary)
                }
                ForEach($model.settings.rules) { $rule in
                    HStack {
                        Toggle("Enabled", isOn: $rule.isEnabled).labelsHidden()
                        Picker("Field", selection: $rule.field) {
                            ForEach(SortRule.Field.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden().frame(width: 150)
                        Picker("Comparison", selection: $rule.comparison) {
                            ForEach(comparisons(for: rule.field)) { Text($0.title).tag($0) }
                        }
                        .labelsHidden().frame(width: 140)
                        TextField("Value", text: $rule.value)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        TextField("Destination folder", text: $rule.destination)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                        Button("Delete", systemImage: "minus.circle") {
                            model.settings.rules.removeAll { $0.id == rule.id }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                    .onChange(of: rule.field) {
                        if !comparisons(for: rule.field).contains(rule.comparison) { rule.comparison = comparisons(for: rule.field)[0] }
                    }
                }
                .onMove { model.settings.rules.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                HStack {
                    Text("Custom Rules")
                    Spacer()
                    Button("Add Rule", systemImage: "plus") { model.settings.rules.append(SortRule()) }
                        .buttonStyle(.borderless)
                }
            } footer: {
                Text("Used by Organize ▸ Custom Rules. Rules run top to bottom and the first match wins; drag to reorder. Files that match no rule stay where they are. Destinations are folders inside the organized folder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func comparisons(for field: SortRule.Field) -> [SortRule.Comparison] {
        field.isNumeric ? [.greaterThan, .lessThan, .equals] : [.contains, .beginsWith, .endsWith, .equals, .matchesRegex]
    }
}

/// Edits an extension list as text and commits on Return or when focus leaves,
/// so typing a trailing comma is not swallowed mid-edit.
private struct ExtensionsField: View {
    @Binding var extensions: [String]
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Extensions, e.g. jpg, png", text: $text)
            .focused($focused)
            .onSubmit(commit)
            .onChange(of: focused) { if !focused { commit() } }
            .onAppear { text = extensions.joined(separator: ", ") }
            .onChange(of: extensions) { if !focused { text = extensions.joined(separator: ", ") } }
    }

    private func commit() {
        extensions = text.split(whereSeparator: { $0 == "," || $0 == " " })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }
            .filter { !$0.isEmpty }
        text = extensions.joined(separator: ", ")
    }
}
