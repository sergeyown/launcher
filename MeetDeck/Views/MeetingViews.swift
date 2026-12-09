import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Карточка выбранной встречи с кнопкой «Подключиться».
struct MeetingCardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.uiScale) private var s

    var body: some View {
        VStack(spacing: 18 * s) {
            if model.settings.calendarSource == .noCalendar {
                emptyState(icon: "rectangle.on.rectangle", title: "Добро пожаловать",
                           subtitle: "Выберите приложение на панели ниже")
            } else if let m = model.selectedMeeting {
                content(for: m)
            } else if let error = model.calendarError {
                emptyState(icon: "exclamationmark.triangle", title: "Календарь недоступен", subtitle: error)
            } else {
                emptyState(icon: "calendar", title: "На сегодня встреч больше нет",
                           subtitle: "Можно запустить приложение с панели ниже")
            }
        }
        .padding(28 * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassPanel()
    }

    @ViewBuilder
    private func content(for m: Meeting) -> some View {
        let now = model.now
        Text(label(for: m, now: now))
            .font(.system(size: 15 * s, weight: .semibold))
            .textCase(.uppercase)
            .tracking(1.2)
            .opacity(0.75)

        Text(m.title)
            .font(.system(size: 34 * s, weight: .bold, design: .rounded))
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.6)

        HStack(spacing: 14 * s) {
            Label(m.timeRangeText, systemImage: "clock")
            if let service = m.service {
                Label(service.name, systemImage: service.symbol)
            }
        }
        .font(.system(size: 18 * s, weight: .medium))
        .opacity(0.9)

        if let organizer = m.organizer, !organizer.isEmpty {
            Text("Организатор: \(organizer)")
                .font(.system(size: 15 * s))
                .opacity(0.7)
        }

        Spacer(minLength: 0)

        if m.joinURL != nil {
            Button {
                model.join(m)
            } label: {
                Label("Подключиться", systemImage: "video.fill")
                    .font(.system(size: 22 * s, weight: .bold))
                    .padding(.horizontal, 44 * s)
                    .padding(.vertical, 18 * s)
                    .frame(minWidth: 280 * s)
                    .background(Color(hex: "#2BD98B")!, in: Capsule())
                    .foregroundStyle(Color(hex: "#06261A")!)
                    .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
            }
            .buttonStyle(PressableStyle())
            .keyboardShortcut(.defaultAction)
        } else {
            Text("В этой встрече нет ссылки на онлайн-подключение.\nДобавьте её в поле «Место» или в описание встречи.")
                .font(.system(size: 15 * s))
                .multilineTextAlignment(.center)
                .opacity(0.7)
        }
    }

    private func label(for m: Meeting, now: Date) -> String {
        if m.isNow(now) { return "Идёт сейчас" }
        if m.isPast(now) { return "Завершилась" }
        let minutes = Int(m.start.timeIntervalSince(now) / 60)
        if minutes < 60 { return "Начнётся через \(minutes) мин" }
        return "Далее в \(Formatters.time.string(from: m.start))"
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 12 * s) {
            Spacer(minLength: 0)
            Image(systemName: icon).font(.system(size: 44 * s)).opacity(0.8)
            Text(title).font(.system(size: 28 * s, weight: .bold, design: .rounded))
            Text(subtitle).font(.system(size: 16 * s)).opacity(0.75).multilineTextAlignment(.center)
            Spacer(minLength: 0)
        }
    }
}

/// Расписание комнаты на сегодня.
struct MeetingListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.uiScale) private var s

    var body: some View {
        VStack(alignment: .leading, spacing: 12 * s) {
            Text("Сегодня")
                .font(.system(size: 20 * s, weight: .bold, design: .rounded))
                .padding(.horizontal, 6 * s)
            let list = model.visibleMeetings
            if list.isEmpty {
                Spacer()
                Text(model.calendarError ?? "Встреч нет")
                    .font(.system(size: 16 * s))
                    .opacity(0.7)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 10 * s) {
                            ForEach(list) { m in
                                row(m).id(m.id)
                            }
                        }
                        .padding(2)
                    }
                    .onAppear { if let id = model.autoSelected?.id { proxy.scrollTo(id, anchor: .top) } }
                }
            }
        }
        .padding(18 * s)
        .frame(maxHeight: .infinity, alignment: .top)
        .glassPanel()
    }

    private func row(_ m: Meeting) -> some View {
        let now = model.now
        let selected = model.selectedMeeting?.id == m.id
        let past = m.isPast(now)
        return Button {
            model.select(m)
        } label: {
            HStack(alignment: .top, spacing: 12 * s) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(m.isNow(now) ? Color(hex: "#FF5A5F")! : (m.joinURL != nil ? Color(hex: "#2BD98B")! : .white.opacity(0.4)))
                    .frame(width: 5 * s)
                VStack(alignment: .leading, spacing: 4 * s) {
                    HStack {
                        Text(m.timeRangeText)
                            .font(.system(size: 16 * s, weight: .semibold))
                            .monospacedDigit()
                        Spacer()
                        if let service = m.service {
                            Image(systemName: service.symbol).font(.system(size: 14 * s)).opacity(0.8)
                        }
                    }
                    Text(m.title)
                        .font(.system(size: 17 * s))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(14 * s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.white.opacity(0.92) : Color.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 16 * s, style: .continuous))
            .foregroundStyle(selected ? Color(hex: "#14183A")! : .white)
            .opacity(past ? 0.55 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// Панель приложений.
struct AppPanelView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.uiScale) private var s

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 28 * s) {
                ForEach(model.settings.tiles) { tile in
                    Button { model.launch(tile) } label: {
                        VStack(spacing: 10 * s) {
                            TileIcon(tile: tile, size: 76 * s)
                            Text(tile.displayName)
                                .font(.system(size: 14 * s, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: 100 * s)
                        }
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, 24 * s)
            .padding(.vertical, 20 * s)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .glassPanel()
    }
}

/// Иконка плитки: своя картинка → иконка установленного приложения (macOS) → SF Symbol.
struct TileIcon: View {
    let tile: AppTile
    let size: CGFloat

    var body: some View {
        Group {
            if let image = TileIconCache.image(for: tile) {
                Image(platformImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                    .fill(LinearGradient(colors: [tile.tint.opacity(0.95), tile.tint.opacity(0.7)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: size, height: size)
                    .overlay(
                        Image(systemName: tile.displaySymbol)
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(.white)
                    )
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
    }
}

@MainActor
enum TileIconCache {
    private static var cache: [String: PlatformImage?] = [:]

    static func invalidate() { cache.removeAll() }

    static func image(for tile: AppTile) -> PlatformImage? {
        let key = "\(tile.id)|\(tile.iconFile ?? "")|\(tile.appPath ?? "")|\(tile.bundleID ?? "")|\(tile.preset ?? "")"
        if let cached = cache[key] { return cached }
        var result: PlatformImage?
        if let file = tile.iconFile {
            result = PlatformImageLoader.load(Storage.icons.appendingPathComponent(file))
        }
        #if os(macOS)
        if result == nil, let path = tile.appPath, FileManager.default.fileExists(atPath: path) {
            result = PlatformImageLoader.appIcon(path: path)
        }
        if result == nil, let bid = tile.bundleID,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            result = PlatformImageLoader.appIcon(path: url.path)
        }
        if result == nil, let preset = tile.presetInfo, !preset.isInternal, preset.id != "browser",
           let url = Launcher.findMacApp(preset) {
            result = PlatformImageLoader.appIcon(path: url.path)
        }
        #endif
        cache[key] = .some(result)
        return result
    }
}

/// Лёгкое «нажатие» для кнопок на сенсорном экране.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
