import SwiftUI

@main
struct OSSDeskApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
        }
        .defaultSize(width: 1100, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("上传文件...") { model.chooseAndUpload() }
                    .keyboardShortcut("u", modifiers: [.command])
                    .disabled(model.selectedBucket == nil || model.isWorking)
            }
        }
    }
}
