import SwiftUI
#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif

extension Image {
    init(platformImage: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: platformImage)
        #else
        self.init(uiImage: platformImage)
        #endif
    }
}

enum PlatformImageLoader {
    static func load(_ url: URL) -> PlatformImage? {
        #if os(macOS)
        return NSImage(contentsOf: url)
        #else
        return UIImage(contentsOfFile: url.path)
        #endif
    }

    #if os(macOS)
    static func appIcon(path: String) -> NSImage {
        NSWorkspace.shared.icon(forFile: path)
    }
    #endif
}

/// Открытие ссылок и приложений.
@MainActor
enum Launcher {
    /// Открывает первый URL из списка, который система смогла обработать.
    static func open(candidates: [URL], completion: (@MainActor (Bool) -> Void)? = nil) {
        guard let first = candidates.first else { completion?(false); return }
        open(first) { ok in
            if ok { completion?(true) } else { open(candidates: Array(candidates.dropFirst()), completion: completion) }
        }
    }

    static func open(_ url: URL, completion: (@MainActor (Bool) -> Void)? = nil) {
        #if os(macOS)
        let isWeb = ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        if !isWeb, NSWorkspace.shared.urlForApplication(toOpen: url) == nil {
            completion?(false); return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(url, configuration: config) { _, error in
            let ok = error == nil
            Task { @MainActor in completion?(ok) }
        }
        #else
        UIApplication.shared.open(url, options: [:]) { ok in
            Task { @MainActor in completion?(ok) }
        }
        #endif
    }

    /// Запуск плитки панели приложений. Возвращает false, если запустить не удалось.
    static func launch(_ tile: AppTile, completion: @escaping @MainActor (Bool) -> Void) {
        #if os(macOS)
        if let path = tile.appPath, FileManager.default.fileExists(atPath: path) {
            openApp(at: URL(fileURLWithPath: path), completion: completion); return
        }
        if let bid = tile.bundleID, let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            openApp(at: appURL, completion: completion); return
        }
        if let preset = tile.presetInfo, let appURL = findMacApp(preset) {
            openApp(at: appURL, completion: completion); return
        }
        #endif
        var urls: [URL] = []
        if let s = tile.url, let u = URL(string: s) { urls.append(u) }
        if let p = tile.presetInfo {
            #if os(iOS)
            if let scheme = p.iosScheme, let u = URL(string: scheme) { urls.append(u) }
            #endif
            if let s = p.url, let u = URL(string: s) { urls.append(u) }
        }
        open(candidates: urls, completion: completion)
    }

    #if os(macOS)
    static func findMacApp(_ preset: TilePreset) -> URL? {
        for bid in preset.macBundleIDs {
            if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) { return u }
        }
        let dirs = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications"]
        for dir in dirs {
            for name in preset.macAppNames {
                let path = "\(dir)/\(name).app"
                if FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
            }
        }
        return nil
    }

    static func openApp(at url: URL, completion: @escaping @MainActor (Bool) -> Void) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            let ok = error == nil
            Task { @MainActor in completion(ok) }
        }
    }
    #endif
}
