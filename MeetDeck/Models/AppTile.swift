import SwiftUI

/// Иконка на панели приложений.
/// Либо готовая (preset), либо своя: название + картинка + URL и/или приложение macOS.
struct AppTile: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    /// Идентификатор готовой иконки (см. `TilePreset.all`). Остальные поля тогда не нужны.
    var preset: String?
    /// Подпись (для своей иконки).
    var name: String?
    /// Имя SF Symbol для иконки (если не задана картинка).
    var symbol: String?
    /// Имя файла картинки в папке Icons (копируется туда при выборе).
    var iconFile: String?
    /// Ссылка или URL-схема (https://…, zoommtg://, shortcuts://…).
    var url: String?
    /// macOS: путь к приложению .app.
    var appPath: String?
    /// macOS: bundle identifier приложения.
    var bundleID: String?
    /// Цвет плашки в формате #RRGGBB.
    var colorHex: String?

    enum CodingKeys: String, CodingKey { case id, preset, name, symbol, iconFile, url, appPath, bundleID, colorHex }

    init(id: UUID = UUID(), preset: String? = nil, name: String? = nil, symbol: String? = nil,
         iconFile: String? = nil, url: String? = nil, appPath: String? = nil, bundleID: String? = nil,
         colorHex: String? = nil) {
        self.id = id; self.preset = preset; self.name = name; self.symbol = symbol
        self.iconFile = iconFile; self.url = url; self.appPath = appPath; self.bundleID = bundleID
        self.colorHex = colorHex
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        preset = try c.decodeIfPresent(String.self, forKey: .preset)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol)
        iconFile = try c.decodeIfPresent(String.self, forKey: .iconFile)
        url = try c.decodeIfPresent(String.self, forKey: .url)
        appPath = try c.decodeIfPresent(String.self, forKey: .appPath)
        bundleID = try c.decodeIfPresent(String.self, forKey: .bundleID)
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex)
    }

    var presetInfo: TilePreset? { preset.flatMap(TilePreset.find) }

    var displayName: String {
        if let name, !name.isEmpty { return name }
        if let p = presetInfo { return p.name }
        if let appPath { return URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent }
        if let url, let host = URL(string: url)?.host { return host }
        return "Приложение"
    }

    var displaySymbol: String { symbol ?? presetInfo?.symbol ?? (appPath != nil ? "app.fill" : "globe") }

    var tint: Color {
        if let colorHex, let c = Color(hex: colorHex) { return c }
        return presetInfo?.color ?? .indigo
    }

    static var defaultSet: [AppTile] {
        ["zoom", "telemost", "kontur", "whiteboard"].map { AppTile(preset: $0) }
    }
}

/// Готовые иконки. Для macOS сначала ищется установленное приложение,
/// если его нет — открывается веб-версия. На iOS открывается URL (приложение
/// перехватит ссылку, если установлено).
struct TilePreset: Identifiable, Hashable {
    let id: String
    let name: String
    let symbol: String
    let color: Color
    /// macOS: bundle id установленного приложения (по порядку).
    var macBundleIDs: [String] = []
    /// macOS: имена .app в /Applications для поиска, если bundle id неизвестен.
    var macAppNames: [String] = []
    /// URL, который открывается если приложение не найдено (или на iOS).
    var url: String?
    /// iOS: URL-схема приложения (пробуется первой).
    var iosScheme: String?
    /// Встроенная функция лаунчера (например, доска).
    var isInternal: Bool = false
    var macOnly: Bool = false

    static let all: [TilePreset] = [
        .init(id: "zoom", name: "Zoom", symbol: "video.fill", color: Color(hex: "#2D8CFF")!,
              macBundleIDs: ["us.zoom.xos"], macAppNames: ["zoom.us"],
              url: "https://zoom.us/join", iosScheme: "zoomus://"),
        .init(id: "telemost", name: "Телемост", symbol: "video.circle.fill", color: Color(hex: "#5B4CF5")!,
              macBundleIDs: ["ru.yandex.telemost", "ru.yandex.desktop.telemost"],
              macAppNames: ["Яндекс Телемост", "Yandex Telemost", "Telemost"],
              url: "https://telemost.yandex.ru"),
        .init(id: "kontur", name: "Контур.Толк", symbol: "person.2.wave.2.fill", color: Color(hex: "#00A3A3")!,
              macAppNames: ["Контур.Толк", "Kontur.Talk", "Толк"],
              url: "https://ktalk.ru"),
        .init(id: "trueconf", name: "TrueConf", symbol: "video.badge.checkmark", color: Color(hex: "#1F6FD1")!,
              macBundleIDs: ["com.trueconf.client", "com.trueconf.TrueConf"], macAppNames: ["TrueConf"],
              url: "https://trueconf.ru", iosScheme: "trueconf://"),
        .init(id: "mtslink", name: "МТС Линк", symbol: "person.3.fill", color: Color(hex: "#E30611")!,
              macAppNames: ["MTS Link", "МТС Линк"], url: "https://my.mts-link.ru"),
        .init(id: "teams", name: "Teams", symbol: "person.3.sequence.fill", color: Color(hex: "#5059C9")!,
              macBundleIDs: ["com.microsoft.teams2", "com.microsoft.teams"], macAppNames: ["Microsoft Teams"],
              url: "https://teams.microsoft.com", iosScheme: "msteams://"),
        .init(id: "meet", name: "Google Meet", symbol: "video.fill", color: Color(hex: "#00897B")!,
              url: "https://meet.google.com"),
        .init(id: "whiteboard", name: "Доска", symbol: "pencil.and.scribble", color: Color(hex: "#FF8A3D")!,
              isInternal: true),
        .init(id: "browser", name: "Браузер", symbol: "safari.fill", color: Color(hex: "#0A84FF")!,
              url: "https://ya.ru"),
        .init(id: "finder", name: "Finder", symbol: "folder.fill", color: Color(hex: "#4A90E2")!,
              macBundleIDs: ["com.apple.finder"], macOnly: true),
        .init(id: "files", name: "Файлы", symbol: "folder.fill", color: Color(hex: "#4A90E2")!,
              url: "shareddocuments://"),
    ]

    static func find(_ id: String) -> TilePreset? {
        all.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }

    static var available: [TilePreset] {
        #if os(macOS)
        return all.filter { $0.id != "files" }
        #else
        return all.filter { !$0.macOnly }
        #endif
    }
}

extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt64(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
