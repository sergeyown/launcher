import Foundation
import EventKit

/// Получение встреч на сегодня из выбранного источника.
@MainActor
final class CalendarService {
    let store = EKEventStore()

    struct CalendarInfo: Identifiable, Hashable {
        let id: String
        let title: String
        let account: String
    }

    var hasAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    var accessDenied: Bool {
        let s = EKEventStore.authorizationStatus(for: .event)
        return s == .denied || s == .restricted
    }

    func requestAccess() async -> Bool {
        do { return try await store.requestFullAccessToEvents() } catch { return false }
    }

    func availableCalendars() -> [CalendarInfo] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "") }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    func meetings(for settings: LauncherSettings, day: Date = Date()) async throws -> [Meeting] {
        switch settings.calendarSource {
        case .noCalendar: return []
        case .demo: return Self.demoMeetings(day: day)
        case .system: return systemMeetings(ids: settings.selectedCalendarIDs, day: day)
        case .ics: return try await icsMeetings(urlString: settings.icsURL, day: day)
        }
    }

    private func systemMeetings(ids: [String], day: Date) -> [Meeting] {
        guard hasAccess else { return [] }
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        let all = store.calendars(for: .event)
        let selected = ids.isEmpty ? all : all.filter { ids.contains($0.calendarIdentifier) }
        guard !selected.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: selected)
        return store.events(matching: predicate)
            .filter { $0.status != .canceled }
            .map { e in
                Meeting(id: (e.eventIdentifier ?? UUID().uuidString) + "#\(Int(e.startDate.timeIntervalSince1970))",
                        title: (e.title?.isEmpty == false ? e.title! : "Без названия"),
                        start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                        location: e.location, notes: e.notes, url: e.url,
                        organizer: e.organizer?.name)
            }
            .sorted { $0.start < $1.start }
    }

    private func icsMeetings(urlString: String, day: Date) async throws -> [Meeting] {
        var s = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return [] }
        if s.lowercased().hasPrefix("webcal://") { s = "https://" + s.dropFirst("webcal://".count) }
        guard let url = URL(string: s) else { throw CalendarError.badURL }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("text/calendar", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw CalendarError.http(http.statusCode)
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              text.contains("BEGIN:VCALENDAR") else { throw CalendarError.notICS }
        return ICSParser.meetings(from: text, on: day)
    }

    enum CalendarError: LocalizedError {
        case badURL, notICS, http(Int)
        var errorDescription: String? {
            switch self {
            case .badURL: return "Неверная ссылка на календарь"
            case .notICS: return "По ссылке не найден календарь в формате iCalendar"
            case .http(let code): return "Сервер календаря ответил ошибкой \(code)"
            }
        }
    }

    static func demoMeetings(day: Date) -> [Meeting] {
        let cal = Calendar.current
        let now = Date()
        let base = cal.date(bySetting: .second, value: 0, of: now) ?? now
        let minute = cal.component(.minute, from: base)
        let roundedNow = cal.date(byAdding: .minute, value: -(minute % 30), to: base) ?? base
        func at(_ offsetMin: Int) -> Date { cal.date(byAdding: .minute, value: offsetMin, to: roundedNow)! }
        return [
            Meeting(id: "demo-0", title: "Планёрка отдела продаж", start: at(-90), end: at(-60),
                    location: "https://telemost.yandex.ru/j/00000000000001"),
            Meeting(id: "demo-1", title: "Стратегия 2027: обсуждение", start: at(0), end: at(60),
                    location: "Переговорная", notes: "Ссылка на встречу: https://telemost.yandex.ru/j/00000000000002\nПрезентация: https://example.com/slides"),
            Meeting(id: "demo-2", title: "Созвон с партнёрами", start: at(90), end: at(120),
                    location: "https://zoom.us/j/1234567890?pwd=demo"),
            Meeting(id: "demo-3", title: "Ревью проекта", start: at(150), end: at(210),
                    notes: "https://ktalk.ru/demo-room"),
            Meeting(id: "demo-4", title: "Встреча без ссылки", start: at(240), end: at(270), location: "Офис, 3 этаж"),
        ].filter { cal.isDate($0.start, inSameDayAs: day) || cal.isDate($0.end, inSameDayAs: day) }
    }
}
