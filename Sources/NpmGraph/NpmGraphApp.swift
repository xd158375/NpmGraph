import SwiftUI
import NpmGraphCore

@main
struct NpmGraphApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 1240, minHeight: 760)
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
