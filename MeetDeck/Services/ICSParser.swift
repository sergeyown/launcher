import Foundation

/// Минимальный парсер iCalendar (RFC 5545) для расписания на один день.
/// Поддерживает: TZID / UTC / даты на весь день, RRULE (DAILY, WEEKLY+BYDAY,
/// MONTHLY, YEARLY, INTERVAL, UNTIL, COUNT), EXDATE и RECURRENCE-ID.
enum ICSParser {
    struct RawEvent {
        var uid = UUID().uuidString
        var summary = ""
        var location: String?
        var description: String?
        var url: URL?
        var start: Date?
        var end: Date?
        var duration: TimeInterval?
        var isAllDay = false
        var timeZone: TimeZone = .current
        var rrule: [String: String]?
        var exdates: [Date] = []
        var recurrenceID: Date?
        var cancelled = false
    }

    static func meetings(from text: String, on day: Date, calendar: Calendar = .current) -> [Meeting] {
        let events = parse(text)
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }

        // Переопределённые экземпляры повторяющихся встреч.
        var overrides: [String: [RawEvent]] = [:]
        for e in events where e.recurrenceID != nil { overrides[e.uid, default: []].append(e) }

        var result: [Meeting] = []
        for e in events where !e.cancelled {
            guard let start = e.start else { continue }
            let length = e.end.map { $0.timeIntervalSince(start) } ?? e.duration ?? (e.isAllDay ? 86_400 : 3_600)

            if e.recurrenceID != nil {
                let end = start.addingTimeInterval(length)
                if start < dayEnd && end > dayStart { result.append(meeting(e, start: start, end: end)) }
                continue
            }

            var starts: [Date] = []
            if let rule = e.rrule {
                starts = occurrences(of: rule, dtstart: start, tz: e.timeZone, allDay: e.isAllDay,
                                     length: length, dayStart: dayStart, dayEnd: dayEnd)
                let ex = Set(e.exdates.map { $0.timeIntervalSince1970 })
                let ov = Set((overrides[e.uid] ?? []).compactMap { $0.recurrenceID?.timeIntervalSince1970 })
                starts.removeAll { ex.contains($0.timeIntervalSince1970) || ov.contains($0.timeIntervalSince1970) }
            } else {
                starts = [start]
            }
            for s in starts {
                let end = s.addingTimeInterval(length)
                if s < dayEnd && end > dayStart {
                    result.append(meeting(e, start: s, end: end))
                }
            }
        }
        return result.sorted { $0.start < $1.start }
    }

    private static func meeting(_ e: RawEvent, start: Date, end: Date) -> Meeting {
        Meeting(id: "\(e.uid)#\(Int(start.timeIntervalSince1970))",
                title: e.summary.isEmpty ? "Без названия" : e.summary,
                start: start, end: end, isAllDay: e.isAllDay,
                location: e.location, notes: e.description, url: e.url)
    }

    // MARK: - Повторения

    private static func occurrences(of rule: [String: String], dtstart: Date, tz: TimeZone, allDay: Bool,
                                    length: TimeInterval, dayStart: Date, dayEnd: Date) -> [Date] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = allDay ? .current : tz
        cal.firstWeekday = weekdayNumber(rule["WKST"] ?? "MO") ?? 2

        let freq = rule["FREQ"] ?? ""
        let interval = max(1, Int(rule["INTERVAL"] ?? "1") ?? 1)
        let until = rule["UNTIL"].flatMap { parseDate($0, tz: tz).date }
        let count = rule["COUNT"].flatMap(Int.init)
        let byDay = rule["BYDAY"].map { $0.split(separator: ",").compactMap { weekdayNumber(String($0.suffix(2))) } } ?? []
        let byMonthDay = rule["BYMONTHDAY"].map { $0.split(separator: ",").compactMap { Int($0) } } ?? []

        let firstDay = cal.startOfDay(for: dtstart)
        let time = cal.dateComponents([.hour, .minute, .second], from: dtstart)
        let startWeekday = cal.component(.weekday, from: dtstart)
        let startMonthDay = cal.component(.day, from: dtstart)
        let startMonth = cal.component(.month, from: dtstart)

        func matches(_ day: Date) -> Bool {
            guard day >= firstDay else { return false }
            switch freq {
            case "DAILY":
                let n = cal.dateComponents([.day], from: firstDay, to: day).day ?? 0
                return n % interval == 0
            case "WEEKLY":
                let wd = cal.component(.weekday, from: day)
                guard (byDay.isEmpty ? [startWeekday] : byDay).contains(wd) else { return false }
                let w0 = cal.dateInterval(of: .weekOfYear, for: firstDay)?.start ?? firstDay
                let w1 = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? day
                let weeks = (cal.dateComponents([.day], from: w0, to: w1).day ?? 0) / 7
                return weeks % interval == 0
            case "MONTHLY":
                let months = cal.dateComponents([.month], from: cal.date(from: cal.dateComponents([.year, .month], from: firstDay))!,
                                                to: cal.date(from: cal.dateComponents([.year, .month], from: day))!).month ?? 0
                guard months % interval == 0 else { return false }
                let md = cal.component(.day, from: day)
                if !byMonthDay.isEmpty { return byMonthDay.contains(md) }
                if !byDay.isEmpty, let spec = rule["BYDAY"] { return matchesMonthlyByDay(spec, day: day, cal: cal) }
                return md == startMonthDay
            case "YEARLY":
                let years = cal.component(.year, from: day) - cal.component(.year, from: firstDay)
                return years % interval == 0 && cal.component(.month, from: day) == startMonth
                    && cal.component(.day, from: day) == startMonthDay
            default:
                return false
            }
        }

        func occurrenceStart(on day: Date) -> Date? {
            var c = cal.dateComponents([.year, .month, .day], from: day)
            c.hour = time.hour; c.minute = time.minute; c.second = time.second
            return cal.date(from: c)
        }

        // Встреча могла начаться вчера и ещё идти сегодня.
        let lookBackDays = Int(ceil(length / 86_400))
        var result: [Date] = []
        var day = cal.date(byAdding: .day, value: -lookBackDays, to: cal.startOfDay(for: dayStart)) ?? dayStart
        while day < dayEnd {
            if matches(day), let s = occurrenceStart(on: day) {
                var ok = true
                if let until, s > until { ok = false }
                if ok, let count { ok = index(of: day, firstDay: firstDay, cal: cal, matches: matches) < count }
                if ok { result.append(s) }
            }
            day = cal.date(byAdding: .day, value: 1, to: day) ?? dayEnd
        }
        return result
    }

    /// Порядковый номер повторения (для COUNT). Перебор дней ограничен ~5 годами.
    private static func index(of day: Date, firstDay: Date, cal: Calendar, matches: (Date) -> Bool) -> Int {
        var n = 0
        var d = firstDay
        var guardCounter = 0
        while d < day && guardCounter < 2_000 {
            if matches(d) { n += 1 }
            d = cal.date(byAdding: .day, value: 1, to: d) ?? day
            guardCounter += 1
        }
        return n
    }

    private static func matchesMonthlyByDay(_ spec: String, day: Date, cal: Calendar) -> Bool {
        let wd = cal.component(.weekday, from: day)
        let dayOfMonth = cal.component(.day, from: day)
        let daysInMonth = cal.range(of: .day, in: .month, for: day)?.count ?? 31
        for part in spec.split(separator: ",") {
            let p = String(part)
            guard let target = weekdayNumber(String(p.suffix(2))), target == wd else { continue }
            let prefix = p.dropLast(2)
            guard let n = Int(prefix), n != 0 else { return true }
            if n > 0, (dayOfMonth - 1) / 7 + 1 == n { return true }
            if n < 0, (daysInMonth - dayOfMonth) / 7 + 1 == -n { return true }
        }
        return false
    }

    private static func weekdayNumber(_ s: String) -> Int? {
        ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7][s.uppercased()]
    }

    // MARK: - Разбор текста

    static func parse(_ text: String) -> [RawEvent] {
        // Развёртка перенесённых строк (RFC 5545 3.1).
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines: [String] = []
        for line in normalized.components(separatedBy: "\n") {
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), !lines.isEmpty {
                lines[lines.count - 1] += String(line.dropFirst())
            } else {
                lines.append(line)
            }
        }

        var events: [RawEvent] = []
        var current: RawEvent?
        var nestedDepth = 0 // VALARM и т.п. внутри VEVENT

        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let head = String(line[..<colon])
            let value = String(line[line.index(after: colon)...])
            let headParts = head.split(separator: ";").map(String.init)
            let name = headParts.first?.uppercased() ?? ""
            var params: [String: String] = [:]
            for p in headParts.dropFirst() {
                let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 { params[kv[0].uppercased()] = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            }

            if name == "BEGIN" {
                if value.uppercased() == "VEVENT" { current = RawEvent(); nestedDepth = 0 }
                else if current != nil { nestedDepth += 1 }
                continue
            }
            if name == "END" {
                if value.uppercased() == "VEVENT", let e = current { events.append(e); current = nil }
                else if current != nil { nestedDepth = max(0, nestedDepth - 1) }
                continue
            }
            guard current != nil, nestedDepth == 0 else { continue }

            let tz = params["TZID"].flatMap(timeZone(for:)) ?? .current
            switch name {
            case "UID": current?.uid = value
            case "SUMMARY": current?.summary = unescape(value)
            case "LOCATION": current?.location = unescape(value)
            case "DESCRIPTION": current?.description = unescape(value)
            case "URL": current?.url = URL(string: value.trimmingCharacters(in: .whitespaces))
            case "STATUS": current?.cancelled = value.uppercased() == "CANCELLED"
            case "DTSTART":
                let r = parseDate(value, tz: tz, isDate: params["VALUE"] == "DATE")
                current?.start = r.date; current?.isAllDay = r.allDay; current?.timeZone = r.utc ? (TimeZone(identifier: "UTC") ?? tz) : tz
            case "DTEND":
                current?.end = parseDate(value, tz: tz, isDate: params["VALUE"] == "DATE").date
            case "DURATION":
                current?.duration = parseDuration(value)
            case "RRULE":
                var rule: [String: String] = [:]
                for part in value.split(separator: ";") {
                    let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
                    if kv.count == 2 { rule[kv[0].uppercased()] = kv[1] }
                }
                current?.rrule = rule
            case "EXDATE":
                for v in value.split(separator: ",") {
                    if let d = parseDate(String(v), tz: tz, isDate: params["VALUE"] == "DATE").date { current?.exdates.append(d) }
                }
            case "RECURRENCE-ID":
                current?.recurrenceID = parseDate(value, tz: tz, isDate: params["VALUE"] == "DATE").date
            default: break
            }
        }
        return events
    }

    static func parseDate(_ raw: String, tz: TimeZone, isDate: Bool = false) -> (date: Date?, allDay: Bool, utc: Bool) {
        let s = raw.trimmingCharacters(in: .whitespaces)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        if isDate || s.count == 8 {
            f.dateFormat = "yyyyMMdd"
            f.timeZone = .current
            return (f.date(from: String(s.prefix(8))), true, false)
        }
        if s.hasSuffix("Z") {
            f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            f.timeZone = TimeZone(identifier: "UTC")
            return (f.date(from: s), false, true)
        }
        f.dateFormat = "yyyyMMdd'T'HHmmss"
        f.timeZone = tz
        return (f.date(from: s), false, false)
    }

    private static func parseDuration(_ s: String) -> TimeInterval? {
        // Формат вида PT1H30M, P1D, -PT15M
        var total: TimeInterval = 0
        var number = ""
        var inTime = false
        for ch in s.uppercased() {
            switch ch {
            case "P", "+", "-": continue
            case "T": inTime = true
            case "W": total += (Double(number) ?? 0) * 604_800; number = ""
            case "D": total += (Double(number) ?? 0) * 86_400; number = ""
            case "H": total += (Double(number) ?? 0) * 3_600; number = ""
            case "M": total += (Double(number) ?? 0) * (inTime ? 60 : 2_592_000); number = ""
            case "S": total += Double(number) ?? 0; number = ""
            default: number.append(ch)
            }
        }
        return total > 0 ? total : nil
    }

    private static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    /// Exchange иногда отдаёт Windows-имена часовых поясов.
    private static let windowsZones: [String: String] = [
        "Russian Standard Time": "Europe/Moscow",
        "Kaliningrad Standard Time": "Europe/Kaliningrad",
        "Russia Time Zone 3": "Europe/Samara",
        "Ekaterinburg Standard Time": "Asia/Yekaterinburg",
        "Omsk Standard Time": "Asia/Omsk",
        "N. Central Asia Standard Time": "Asia/Novosibirsk",
        "North Asia Standard Time": "Asia/Krasnoyarsk",
        "North Asia East Standard Time": "Asia/Irkutsk",
        "Yakutsk Standard Time": "Asia/Yakutsk",
        "Vladivostok Standard Time": "Asia/Vladivostok",
        "Magadan Standard Time": "Asia/Magadan",
        "Russia Time Zone 11": "Asia/Kamchatka",
        "UTC": "UTC",
        "GMT Standard Time": "Europe/London",
        "W. Europe Standard Time": "Europe/Berlin",
        "Central European Standard Time": "Europe/Warsaw",
        "FLE Standard Time": "Europe/Kiev",
        "Belarus Standard Time": "Europe/Minsk",
        "Pacific Standard Time": "America/Los_Angeles",
        "Eastern Standard Time": "America/New_York",
    ]

    private static func timeZone(for id: String) -> TimeZone? {
        if let tz = TimeZone(identifier: id) { return tz }
        if let mapped = windowsZones[id] { return TimeZone(identifier: mapped) }
        return nil
    }
}
