import Foundation

/// Встреча из календаря переговорной.
struct Meeting: Identifiable, Hashable {
    let id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool = false
    var location: String?
    var notes: String?
    var url: URL?
    var organizer: String?

    /// Ссылка для подключения: сначала поле «Место», затем первая ссылка в описании,
    /// затем URL события (если календарь его отдаёт).
    var joinURL: URL? {
        LinkExtractor.joinURL(location: location, notes: notes, eventURL: url)
    }

    var service: MeetingService? {
        joinURL.map(MeetingService.detect)
    }

    func isNow(_ date: Date) -> Bool { start <= date && date < end }
    func isPast(_ date: Date) -> Bool { end <= date }

    var timeRangeText: String {
        if isAllDay { return "Весь день" }
        return "\(Formatters.time.string(from: start)) – \(Formatters.time.string(from: end))"
    }
}

/// Распознавание сервиса ВКС по ссылке — для подписи и иконки на карточке.
struct MeetingService: Hashable {
    let name: String
    let symbol: String

    static func detect(_ url: URL) -> MeetingService {
        let host = (url.host ?? "").lowercased()
        func has(_ s: String) -> Bool { host == s || host.hasSuffix("." + s) }
        if has("zoom.us") || has("zoom.com") { return .init(name: "Zoom", symbol: "video.fill") }
        if has("telemost.yandex.ru") || has("telemost.360.yandex.ru") || host.contains("telemost") {
            return .init(name: "Телемост", symbol: "video.circle.fill")
        }
        if has("talk.kontur.ru") || host.contains("ktalk") { return .init(name: "Контур.Толк", symbol: "person.2.wave.2.fill") }
        if host.contains("trueconf") { return .init(name: "TrueConf", symbol: "video.badge.checkmark") }
        if host.contains("mts-link") || host.contains("webinar.ru") { return .init(name: "МТС Линк", symbol: "person.3.fill") }
        if has("teams.microsoft.com") || has("teams.live.com") { return .init(name: "Microsoft Teams", symbol: "person.3.sequence.fill") }
        if has("meet.google.com") { return .init(name: "Google Meet", symbol: "video.fill") }
        if host.contains("jitsi") || has("meet.jit.si") { return .init(name: "Jitsi Meet", symbol: "video.fill") }
        if host.contains("sberjazz") || host.contains("jazz.sber") { return .init(name: "SberJazz", symbol: "video.fill") }
        if host.contains("iva") { return .init(name: "IVA", symbol: "video.fill") }
        if has("vk.com") || host.contains("calls.vk") { return .init(name: "VK Звонки", symbol: "phone.fill") }
        if has("webex.com") { return .init(name: "Webex", symbol: "video.fill") }
        return .init(name: host.isEmpty ? "Онлайн-встреча" : host, symbol: "link")
    }
}

enum Formatters {
    static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "HH:mm"
        return f
    }()

    static let dayHeader: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMMM, EEEE"
        return f
    }()
}
