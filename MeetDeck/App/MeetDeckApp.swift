import SwiftUI

@main
struct MeetDeckApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @State private var model = AppModel()

    var body: some Scene {
        #if os(macOS)
        Window("MeetDeck", id: "main") {
            root
                .background(WindowAccessor { model.attach(window: $0) })
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appSettings) {
                Button("Настройки лаунчера…") { model.openSettings() }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
        #else
        WindowGroup {
            root
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
        #endif
    }

    private var root: some View {
        LauncherView()
            .environment(model)
            .preferredColorScheme(.dark)
            .onAppear { model.start() }
    }
}
