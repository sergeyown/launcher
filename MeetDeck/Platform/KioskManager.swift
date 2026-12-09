import SwiftUI
#if os(macOS)
import AppKit

/// Режим киоска на macOS: окно на весь экран без рамки, скрытые Dock и строка меню,
/// запрет переключения ⌘Tab, выхода ⌘Q и принудительного завершения.
@MainActor
final class KioskManager {
    static let shared = KioskManager()

    weak var window: NSWindow?
    private(set) var isEnabled = false
    /// Разрешение на выход (выставляется кнопкой «Выйти» в настройках).
    var allowQuit = false
    private var savedFrame: NSRect?
    private var savedStyle: NSWindow.StyleMask?

    func apply(enabled: Bool) {
        isEnabled = enabled
        guard let window else { return }
        if enabled {
            if savedFrame == nil { savedFrame = window.frame; savedStyle = window.styleMask }
            if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
            NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching,
                                         .disableForceQuit, .disableSessionTermination, .disableHideApplication]
            // Окно остаётся .titled (чтобы принимать ввод с клавиатуры), но заголовок скрыт.
            window.styleMask = [.titled, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(b)?.isHidden = true
            }
            window.collectionBehavior = [.managed, .fullScreenNone]
            window.isMovable = false
            if let screen = window.screen ?? NSScreen.main {
                window.setFrame(screen.frame, display: true)
            }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else {
            NSApp.presentationOptions = []
            window.collectionBehavior = [.managed, .fullScreenPrimary]
            window.isMovable = true
            for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(b)?.isHidden = false
            }
            if let style = savedStyle { window.styleMask = style } else {
                window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            }
            if let frame = savedFrame { window.setFrame(frame, display: true) }
            savedFrame = nil; savedStyle = nil
        }
    }

    /// Вернуть лаунчер на передний план.
    func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if isEnabled { apply(enabled: true) }
    }

    func quit() {
        allowQuit = true
        NSApp.terminate(nil)
    }
}

/// Автозапуск при входе и перезапуск после сбоя через LaunchAgent (~/Library/LaunchAgents).
enum AutostartManager {
    static let label = "app.meetdeck.launcher.agent"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    static func set(enabled: Bool) {
        if enabled { install() } else { uninstall() }
    }

    private static func install() {
        guard let exe = Bundle.main.executablePath else { return }
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [exe],
            "RunAtLoad": true,
            // Перезапуск только при аварийном завершении: обычный выход через настройки не перезапускается.
            "KeepAlive": ["SuccessfulExit": false],
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive",
            "ThrottleInterval": 5,
        ]
        let dir = plistURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else { return }
        try? data.write(to: plistURL, options: .atomic)
    }

    private static func uninstall() {
        try? FileManager.default.removeItem(at: plistURL)
    }
}

/// Делегат приложения: блокирует ⌘Q в режиме киоска и возвращает лаунчер,
/// когда закрывается запущенное из него приложение.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let k = KioskManager.shared
            return (k.isEnabled && !k.allowQuit) ? .terminateCancel : .terminateNow
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Даёт доступ к NSWindow, в котором показан SwiftUI-контент.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { if let w = v.window { onWindow(w) } }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { if let w = nsView.window { onWindow(w) } }
    }
}
#endif
