import Foundation

enum CalendarSourceKind: String, Codable, CaseIterable, Identifiable {
    /// Календари устройства (Exchange, Google, Яндекс CalDAV, iCloud…), добавленные в «Учётные записи интернета».
    case system
    /// Подписка на календарь по ссылке .ics / webcal://
    case ics
    /// Без календаря — только панель приложений.
    case noCalendar = "none"
    /// Демо-встречи для проверки интерфейса.
    case demo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Календари устройства"
        case .ics: return "Ссылка на календарь (ICS)"
        case .noCalendar: return "Без календаря"
        case .demo: return "Демо-режим"
        }
    }
}

struct SlideshowSettings: Codable, Equatable {
    var enabled = false
    /// Простой перед началом слайд-шоу, сек.
    var idleDelaySeconds = 15
    /// Смена фото, сек. Видео проигрывается целиком.
    var mediaIntervalSeconds = 15
    /// За сколько минут до встречи и после неё слайд-шоу не показывается.
    var prePostMeetingCloseMinutes = 5
    /// Пауза после возврата из ВКС перед возможным запуском слайд-шоу, сек.
    var postCallGraceSeconds = 30

    enum CodingKeys: String, CodingKey {
        case enabled, idleDelaySeconds, mediaIntervalSeconds, prePostMeetingCloseMinutes, postCallGraceSeconds
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SlideshowSettings()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        idleDelaySeconds = try c.decodeIfPresent(Int.self, forKey: .idleDelaySeconds) ?? d.idleDelaySeconds
        mediaIntervalSeconds = try c.decodeIfPresent(Int.self, forKey: .mediaIntervalSeconds) ?? d.mediaIntervalSeconds
        prePostMeetingCloseMinutes = try c.decodeIfPresent(Int.self, forKey: .prePostMeetingCloseMinutes) ?? d.prePostMeetingCloseMinutes
        postCallGraceSeconds = try c.decodeIfPresent(Int.self, forKey: .postCallGraceSeconds) ?? d.postCallGraceSeconds
    }
}

/// Все настройки лаунчера. Хранятся в JSON (Application Support/MeetDeck/settings.json),
/// их можно экспортировать и импортировать на другие устройства.
struct LauncherSettings: Codable, Equatable {
    var roomName = "Переговорная"
    var footerText = ""
    var calendarSource: CalendarSourceKind = .demo
    /// Пусто — все календари устройства.
    var selectedCalendarIDs: [String] = []
    var icsURL = ""
    var showPastMeetings = false
    /// Через сколько минут простоя выбор встречи сбрасывается на текущую/ближайшую.
    var resetSelectionMinutes = 2
    var tiles: [AppTile] = AppTile.defaultSet
    var slideshow = SlideshowSettings()
    /// macOS: полноэкранный режим киоска (скрыты Dock и меню, запрещён выход по ⌘Q).
    var kioskEnabled = false
    /// macOS: автозапуск при входе в систему и перезапуск при сбое (LaunchAgent).
    var autostartEnabled = false
    /// Возвращать лаунчер на передний план, когда закрыто запущенное из него приложение.
    var returnToLauncherOnAppQuit = true
    /// iOS: не гасить экран.
    var keepScreenOn = true
    /// PIN для входа в настройки. Пусто — без PIN.
    var adminPIN = ""

    enum CodingKeys: String, CodingKey {
        case roomName, footerText, calendarSource, selectedCalendarIDs, icsURL, showPastMeetings,
             resetSelectionMinutes, tiles, slideshow, kioskEnabled, autostartEnabled,
             returnToLauncherOnAppQuit, keepScreenOn, adminPIN
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LauncherSettings()
        roomName = try c.decodeIfPresent(String.self, forKey: .roomName) ?? d.roomName
        footerText = try c.decodeIfPresent(String.self, forKey: .footerText) ?? d.footerText
        calendarSource = (try? c.decodeIfPresent(CalendarSourceKind.self, forKey: .calendarSource)) ?? d.calendarSource
        selectedCalendarIDs = try c.decodeIfPresent([String].self, forKey: .selectedCalendarIDs) ?? d.selectedCalendarIDs
        icsURL = try c.decodeIfPresent(String.self, forKey: .icsURL) ?? d.icsURL
        showPastMeetings = try c.decodeIfPresent(Bool.self, forKey: .showPastMeetings) ?? d.showPastMeetings
        resetSelectionMinutes = try c.decodeIfPresent(Int.self, forKey: .resetSelectionMinutes) ?? d.resetSelectionMinutes
        tiles = try c.decodeIfPresent([AppTile].self, forKey: .tiles) ?? d.tiles
        slideshow = try c.decodeIfPresent(SlideshowSettings.self, forKey: .slideshow) ?? d.slideshow
        kioskEnabled = try c.decodeIfPresent(Bool.self, forKey: .kioskEnabled) ?? d.kioskEnabled
        autostartEnabled = try c.decodeIfPresent(Bool.self, forKey: .autostartEnabled) ?? d.autostartEnabled
        returnToLauncherOnAppQuit = try c.decodeIfPresent(Bool.self, forKey: .returnToLauncherOnAppQuit) ?? d.returnToLauncherOnAppQuit
        keepScreenOn = try c.decodeIfPresent(Bool.self, forKey: .keepScreenOn) ?? d.keepScreenOn
        adminPIN = try c.decodeIfPresent(String.self, forKey: .adminPIN) ?? d.adminPIN
    }
}

enum SettingsStore {
    static var fileURL: URL { Storage.root.appendingPathComponent("settings.json") }

    static func load() -> LauncherSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let s = try? JSONDecoder().decode(LauncherSettings.self, from: data) else {
            return LauncherSettings()
        }
        return s
    }

    static func save(_ settings: LauncherSettings) {
        guard let data = try? encode(settings) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    static func encode(_ settings: LauncherSettings) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(settings)
    }
}

/// Папки с данными лаунчера.
enum Storage {
    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("MeetDeck", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func folder(_ name: String) -> URL {
        let dir = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var slideshow: URL { folder("Slideshow") }
    static var icons: URL { folder("Icons") }
    static var backgroundFolder: URL { folder("Background") }

    /// Текущий файл фона, если задан.
    static var backgroundFile: URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: backgroundFolder, includingPropertiesForKeys: nil)) ?? []
        return files.first { ["png", "jpg", "jpeg", "heic", "bmp", "tiff", "tif"].contains($0.pathExtension.lowercased()) }
    }

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "bmp", "tiff", "tif", "gif"]
    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    static func slideshowItems() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: slideshow, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { imageExtensions.contains($0.pathExtension.lowercased()) || videoExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Копирует выбранный пользователем файл в папку лаунчера.
    @discardableResult
    static func importFile(_ source: URL, into folder: URL, replacingAll: Bool = false) throws -> URL {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        if replacingAll {
            for f in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                try? fm.removeItem(at: f)
            }
        }
        var dest = folder.appendingPathComponent(source.lastPathComponent)
        if fm.fileExists(atPath: dest.path) {
            let base = source.deletingPathExtension().lastPathComponent
            dest = folder.appendingPathComponent("\(base)-\(UUID().uuidString.prefix(6)).\(source.pathExtension)")
        }
        try fm.copyItem(at: source, to: dest)
        return dest
    }

    static func clear(_ folder: URL) {
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.removeItem(at: f)
        }
    }
}
