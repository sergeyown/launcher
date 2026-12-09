import Foundation

/// Поиск ссылки на онлайн-встречу.
/// Приоритет: поле «Место» → первая ссылка в «Описании» → URL события.
/// Учитываются только полные ссылки, начинающиеся с http:// или https://.
enum LinkExtractor {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func joinURL(location: String?, notes: String?, eventURL: URL?) -> URL? {
        if let u = firstWebURL(in: location) { return u }
        if let u = firstWebURL(in: notes) { return u }
        if let u = eventURL, isWeb(u) { return u }
        return nil
    }

    static func firstWebURL(in text: String?) -> URL? {
        guard let text, !text.isEmpty, let detector else { return nil }
        let ns = text as NSString
        let matches = detector.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        for m in matches {
            let raw = ns.substring(with: m.range).lowercased()
            guard raw.hasPrefix("http://") || raw.hasPrefix("https://") else { continue }
            if let u = m.url, isWeb(u) { return u }
        }
        return nil
    }

    private static func isWeb(_ url: URL) -> Bool {
        let s = url.scheme?.lowercased()
        return s == "http" || s == "https"
    }

    /// Нативные ссылки для приложений, которые иначе открываются через браузер.
    /// Возвращает список кандидатов по порядку; последний — исходная https-ссылка.
    static func launchCandidates(for url: URL) -> [URL] {
        var result: [URL] = []
        let host = (url.host ?? "").lowercased()
        if host.hasSuffix("zoom.us") || host.hasSuffix("zoom.com") {
            let parts = url.path.split(separator: "/")
            if let idx = parts.firstIndex(where: { $0 == "j" || $0 == "w" }), idx + 1 < parts.count {
                let confno = String(parts[idx + 1])
                var comps = URLComponents()
                #if os(macOS)
                comps.scheme = "zoommtg"
                #else
                comps.scheme = "zoomus"
                #endif
                comps.host = "zoom.us"
                comps.path = "/join"
                var items = [URLQueryItem(name: "action", value: "join"), URLQueryItem(name: "confno", value: confno)]
                if let pwd = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "pwd" })?.value {
                    items.append(URLQueryItem(name: "pwd", value: pwd))
                }
                comps.queryItems = items
                if let native = comps.url { result.append(native) }
            }
        }
        if host == "teams.microsoft.com", var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            comps.scheme = "msteams"
            if let native = comps.url { result.append(native) }
        }
        result.append(url)
        return result
    }
}
