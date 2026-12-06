import SwiftUI

@main
struct TidyApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Tidy", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 880, minHeight: 560)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Add Folder…") { model.chooseFolders() }
                    .keyboardShortcut("o")
            }
            CommandMenu("Go") {
                ForEach(Array(AppModel.Section.allCases.enumerated()), id: \.element) { i, section in
                    Button(section.title) { model.section = section }
                        .keyboardShortcut(KeyEquivalent(Character(String(i + 1))))
                }
            }
        }
    }
}
