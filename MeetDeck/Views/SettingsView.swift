import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Настройки лаунчера (для администратора).
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    enum ImportPurpose: Equatable {
        case background, slideshow, config
        case tileIcon(UUID), tileApp(UUID)

        var types: [UTType] {
            switch self {
            case .background, .tileIcon: return [.image]
            case .slideshow: return [.image, .movie]
            case .config: return [.json]
            case .tileApp: return [.application]
            }
        }
        var multiple: Bool { self == .slideshow }
    }

    @State private var importPurpose: ImportPurpose?
    @State private var showImporter = false
    @State private var showExporter = false
    @State private var calendars: [CalendarService.CalendarInfo] = []
    @State private var message: String?

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                roomSection(model)
                calendarSection(model)
                tilesSection(model)
                appearanceSection
                slideshowSection(model)
                kioskSection(model)
                securitySection(model)
                configSection
                aboutSection
            }
            .formStyle(.grouped)
            .navigationTitle("Настройки")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: importPurpose?.types ?? [.item],
                          allowsMultipleSelection: importPurpose?.multiple ?? false) { result in
                handleImport(result)
            }
            .fileExporter(isPresented: $showExporter, document: ConfigDocument(settings: model.settings),
                          contentType: .json, defaultFilename: "meetdeck-config") { result in
                if case .failure(let e) = result { message = e.localizedDescription }
            }
            .alert("Сообщение", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: {
                Text(message ?? "")
            }
            .task { calendars = model.calendar.availableCalendars() }
        }
        #if os(macOS)
        .frame(minWidth: 620, idealWidth: 680, minHeight: 640, idealHeight: 760)
        #endif
    }

    private func pick(_ purpose: ImportPurpose) {
        importPurpose = purpose
        showImporter = true
    }

    // MARK: Комната

    private func roomSection(_ model: AppModel) -> some View {
        @Bindable var model = model
        return Section("Переговорная") {
            TextField("Название комнаты", text: $model.settings.roomName)
            TextField("Подпись внизу экрана", text: $model.settings.footerText)
        }
    }

    // MARK: Календарь

    private func calendarSection(_ model: AppModel) -> some View {
        @Bindable var model = model
        return Section {
            Picker("Источник", selection: $model.settings.calendarSource) {
                ForEach(CalendarSourceKind.allCases) { Text($0.title).tag($0) }
            }
            switch model.settings.calendarSource {
            case .system:
                if model.calendar.hasAccess {
                    Toggle("Все календари", isOn: Binding(
                        get: { model.settings.selectedCalendarIDs.isEmpty },
                        set: { all in model.settings.selectedCalendarIDs = all ? [] : calendars.map(\.id) }))
                    if !model.settings.selectedCalendarIDs.isEmpty {
                        ForEach(calendars) { c in
                            Toggle(isOn: Binding(
                                get: { model.settings.selectedCalendarIDs.contains(c.id) },
                                set: { on in
                                    var ids = model.settings.selectedCalendarIDs
                                    if on { ids.append(c.id) } else { ids.removeAll { $0 == c.id } }
                                    if ids.isEmpty, let first = calendars.first(where: { $0.id != c.id }) { ids = [first.id] }
                                    model.settings.selectedCalendarIDs = ids
                                })) {
                                VStack(alignment: .leading) {
                                    Text(c.title)
                                    Text(c.account).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else {
                    Button("Разрешить доступ к календарю") {
                        Task {
                            let ok = await model.calendar.requestAccess()
                            calendars = model.calendar.availableCalendars()
                            await model.refreshMeetings()
                            if !ok { message = "Доступ не выдан. Откройте Системные настройки → Конфиденциальность → Календари и разрешите доступ для MeetDeck." }
                        }
                    }
                }
            case .ics:
                TextField("https://… или webcal://…", text: $model.settings.icsURL)
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                Button("Проверить и обновить") {
                    Task {
                        await model.refreshMeetings()
                        message = model.calendarError ?? "Календарь загружен: встреч на сегодня — \(model.meetings.count)"
                    }
                }
            case .noCalendar, .demo:
                EmptyView()
            }
            Toggle("Показывать прошедшие встречи", isOn: $model.settings.showPastMeetings)
        } header: {
            Text("Календарь")
        } footer: {
            Text(calendarFooter(model.settings.calendarSource))
        }
    }

    private func calendarFooter(_ kind: CalendarSourceKind) -> String {
        switch kind {
        case .system:
            #if os(macOS)
            return "Подключите календарь комнаты в «Системные настройки → Учётные записи интернета»: Exchange, Microsoft 365, Google или «Другая → CalDAV» (Яндекс: caldav.yandex.ru и пароль приложения). Ссылка на встречу ищется сначала в поле «Место», затем первая ссылка в описании."
            #else
            return "Подключите календарь комнаты в «Настройки → Приложения → Календарь → Учётные записи»: Exchange, Google или «Другое → CalDAV» (Яндекс: caldav.yandex.ru и пароль приложения). Ссылка на встречу ищется сначала в поле «Место», затем первая ссылка в описании."
            #endif
        case .ics:
            return "Публичная или секретная ссылка на календарь в формате iCalendar (.ics). Подходит для Яндекс Календаря, Google, Outlook/Exchange (публикация календаря). Обновляется раз в минуту."
        case .noCalendar:
            return "Лаунчер показывает только панель приложений — для комнат без календаря."
        case .demo:
            return "Демо-встречи, чтобы проверить интерфейс без подключения календаря."
        }
    }

    // MARK: Панель приложений

    private func tilesSection(_ model: AppModel) -> some View {
        @Bindable var model = model
        return Section {
            ForEach($model.settings.tiles) { $tile in
                NavigationLink {
                    TileEditorView(tile: $tile,
                                   pickIcon: { pick(.tileIcon(tile.id)) },
                                   pickApp: { pick(.tileApp(tile.id)) })
                } label: {
                    HStack(spacing: 12) {
                        TileIcon(tile: tile, size: 34)
                        Text(tile.displayName)
                        Spacer()
                        Text(tile.preset != nil ? "готовая" : "своя")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { model.settings.tiles.remove(atOffsets: $0) }
            .onMove { model.settings.tiles.move(fromOffsets: $0, toOffset: $1) }

            Menu {
                ForEach(TilePreset.available) { p in
                    Button { model.settings.tiles.append(AppTile(preset: p.id)) } label: {
                        Label(p.name, systemImage: p.symbol)
                    }
                }
                Divider()
                Button {
                    model.settings.tiles.append(AppTile(name: "Сайт", symbol: "globe", url: "https://"))
                } label: { Label("Своя ссылка…", systemImage: "link") }
                #if os(macOS)
                Button {
                    let tile = AppTile(name: nil, symbol: "app.fill")
                    model.settings.tiles.append(tile)
                    pick(.tileApp(tile.id))
                } label: { Label("Приложение Mac…", systemImage: "app.badge") }
                #endif
            } label: {
                Label("Добавить иконку", systemImage: "plus.circle.fill")
            }
            Button("Вернуть стандартный набор") {
                model.settings.tiles = AppTile.defaultSet
                TileIconCache.invalidate()
            }
        } header: {
            Text("Панель приложений")
        } footer: {
            #if os(macOS)
            Text("Готовые иконки запускают установленное приложение, а если его нет — открывают веб-версию. Порядок меняется перетаскиванием, удаление — клавишей Delete или свайпом.")
            #else
            Text("На iPhone и iPad иконка открывает ссылку или приложение по URL-схеме (zoomus://, msteams:// и т. п.). Порядок меняется в режиме правки.")
            #endif
        }
    }

    // MARK: Оформление

    private var appearanceSection: some View {
        Section("Фон") {
            HStack {
                if let img = model.backgroundImage {
                    Image(platformImage: img).resizable().scaledToFill()
                        .frame(width: 96, height: 54).clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    BackgroundView(image: nil).frame(width: 96, height: 54).clipShape(RoundedRectangle(cornerRadius: 6))
                }
                Spacer()
                Button("Выбрать картинку…") { pick(.background) }
                if model.backgroundImage != nil {
                    Button("Стандартный", role: .destructive) {
                        Storage.clear(Storage.backgroundFolder)
                        model.reloadMedia()
                    }
                }
            }
        }
    }

    // MARK: Слайд-шоу

    private func slideshowSection(_ model: AppModel) -> some View {
        @Bindable var model = model
        return Section {
            Toggle("Включить слайд-шоу", isOn: $model.settings.slideshow.enabled)
            Stepper("Простой до запуска: \(model.settings.slideshow.idleDelaySeconds) с",
                    value: $model.settings.slideshow.idleDelaySeconds, in: 5...3600, step: 5)
            Stepper("Смена фото: каждые \(model.settings.slideshow.mediaIntervalSeconds) с",
                    value: $model.settings.slideshow.mediaIntervalSeconds, in: 3...600, step: 1)
            Stepper("Не показывать за \(model.settings.slideshow.prePostMeetingCloseMinutes) мин до/после встречи",
                    value: $model.settings.slideshow.prePostMeetingCloseMinutes, in: 0...120)
            Stepper("Пауза после ВКС: \(model.settings.slideshow.postCallGraceSeconds) с",
                    value: $model.settings.slideshow.postCallGraceSeconds, in: 0...3600, step: 5)
            HStack {
                Text("Файлов: \(model.slideshowItems.count)")
                Spacer()
                Button("Добавить фото и видео…") { pick(.slideshow) }
                if !model.slideshowItems.isEmpty {
                    Button("Очистить", role: .destructive) {
                        Storage.clear(Storage.slideshow)
                        model.reloadMedia()
                    }
                }
            }
        } header: {
            Text("Слайд-шоу")
        } footer: {
            Text("Запускается, когда по календарю нет текущих и близких встреч, никто не в ВКС и нет касаний, мыши и клавиатуры. Фото: png, jpg, heic; видео: mp4, mov.")
        }
    }

    // MARK: Киоск

    private func kioskSection(_ model: AppModel) -> some View {
        @Bindable var model = model
        return Section {
            #if os(macOS)
            Toggle("Режим киоска (весь экран, без Dock и меню)", isOn: $model.settings.kioskEnabled)
            Toggle("Запуск при входе и перезапуск после сбоя", isOn: $model.settings.autostartEnabled)
            Toggle("Возвращать лаунчер после закрытия приложения", isOn: $model.settings.returnToLauncherOnAppQuit)
            Button("Выйти из лаунчера", role: .destructive) { model.quitApp() }
            #else
            Toggle("Не гасить экран", isOn: $model.settings.keepScreenOn)
            Text("Чтобы закрепить лаунчер на iPad, включите «Гид-доступ»: Настройки → Универсальный доступ → Гид-доступ, затем трижды нажмите боковую кнопку в лаунчере.")
                .font(.callout).foregroundStyle(.secondary)
            #endif
        } header: {
            Text("Режим киоска")
        } footer: {
            #if os(macOS)
            Text("В режиме киоска ⌘Q и ⌘Tab отключены, выйти можно только кнопкой выше. Для полной автоматизации включите автоматический вход пользователя: Системные настройки → Пользователи и группы.")
            #else
            EmptyView()
            #endif
        }
    }

    // MARK: Безопасность

    private func securitySection(_ model: AppModel) -> some View {
        @Bindable var model = model
        return Section {
            SecureField("PIN для входа в настройки (пусто — без PIN)", text: $model.settings.adminPIN)
        } header: {
            Text("Доступ к настройкам")
        }
    }

    // MARK: Конфигурация

    private var configSection: some View {
        Section {
            Button("Экспортировать настройки…") { showExporter = true }
            Button("Импортировать настройки…") { pick(.config) }
        } header: {
            Text("Конфигурация")
        } footer: {
            Text("Один файл JSON с названием комнаты, календарём, иконками и слайд-шоу — удобно разворачивать на нескольких переговорных.")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Версия", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
            LabeledContent("Папка данных", value: Storage.root.path)
                .textSelection(.enabled)
        }
    }

    // MARK: Импорт файлов

    private func handleImport(_ result: Result<[URL], Error>) {
        guard let purpose = importPurpose else { return }
        importPurpose = nil
        let urls: [URL]
        switch result {
        case .success(let u): urls = u
        case .failure(let e): message = e.localizedDescription; return
        }
        guard let first = urls.first else { return }
        do {
            switch purpose {
            case .background:
                try Storage.importFile(first, into: Storage.backgroundFolder, replacingAll: true)
                model.reloadMedia()
            case .slideshow:
                for u in urls { try Storage.importFile(u, into: Storage.slideshow) }
                model.reloadMedia()
            case .tileIcon(let id):
                let dest = try Storage.importFile(first, into: Storage.icons)
                if let i = model.settings.tiles.firstIndex(where: { $0.id == id }) {
                    model.settings.tiles[i].iconFile = dest.lastPathComponent
                }
                TileIconCache.invalidate()
            case .tileApp(let id):
                if let i = model.settings.tiles.firstIndex(where: { $0.id == id }) {
                    model.settings.tiles[i].appPath = first.path
                    model.settings.tiles[i].bundleID = Bundle(url: first)?.bundleIdentifier
                    if model.settings.tiles[i].name == nil {
                        model.settings.tiles[i].name = first.deletingPathExtension().lastPathComponent
                    }
                    model.settings.tiles[i].symbol = nil
                }
                TileIconCache.invalidate()
            case .config:
                let scoped = first.startAccessingSecurityScopedResource()
                defer { if scoped { first.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: first)
                model.settings = try JSONDecoder().decode(LauncherSettings.self, from: data)
                TileIconCache.invalidate()
                message = "Настройки импортированы"
            }
        } catch {
            message = "Не удалось загрузить файл: \(error.localizedDescription)"
        }
    }
}

/// Редактор одной иконки панели.
struct TileEditorView: View {
    @Binding var tile: AppTile
    let pickIcon: () -> Void
    let pickApp: () -> Void

    private let symbols = ["globe", "video.fill", "phone.fill", "person.3.fill", "doc.richtext", "play.rectangle.fill",
                           "music.note", "pencil.and.scribble", "folder.fill", "calendar", "chart.bar.fill",
                           "camera.fill", "lightbulb.fill", "speaker.wave.2.fill", "tv.fill", "app.fill"]

    var body: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    TileIcon(tile: tile, size: 96)
                    Spacer()
                }
            }
            if let p = tile.presetInfo {
                Section {
                    LabeledContent("Готовая иконка", value: p.name)
                    Text("Можно переопределить подпись и ссылку ниже — или оставить как есть.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("Подпись и вид") {
                TextField("Подпись", text: Binding(get: { tile.name ?? "" },
                                                   set: { tile.name = $0.isEmpty ? nil : $0 }))
                Picker("Значок", selection: Binding(get: { tile.symbol ?? tile.displaySymbol },
                                                    set: { tile.symbol = $0; tile.iconFile = nil; TileIconCache.invalidate() })) {
                    ForEach(Array(Set(symbols + [tile.displaySymbol])).sorted(), id: \.self) { s in
                        Label(s, systemImage: s).tag(s)
                    }
                }
                ColorPicker("Цвет плашки", selection: Binding(
                    get: { tile.tint },
                    set: { tile.colorHex = $0.hexString }))
                HStack {
                    Button("Своя картинка…", action: pickIcon)
                    if tile.iconFile != nil {
                        Button("Убрать", role: .destructive) { tile.iconFile = nil; TileIconCache.invalidate() }
                    }
                }
            }
            Section {
                TextField("https://… или схема приложения", text: Binding(get: { tile.url ?? "" },
                                                                          set: { tile.url = $0.isEmpty ? nil : $0 }))
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                #if os(macOS)
                LabeledContent("Приложение", value: tile.appPath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "не выбрано")
                HStack {
                    Button("Выбрать приложение…", action: pickApp)
                    if tile.appPath != nil {
                        Button("Убрать", role: .destructive) {
                            tile.appPath = nil; tile.bundleID = nil; TileIconCache.invalidate()
                        }
                    }
                }
                #endif
            } header: {
                Text("Что запускать")
            } footer: {
                #if os(macOS)
                Text("Если выбрано приложение — запускается оно, иначе открывается ссылка (сайт откроется в браузере по умолчанию).")
                #else
                Text("Ссылка откроется в Safari или в приложении, если оно её поддерживает.")
                #endif
            }
        }
        .formStyle(.grouped)
        .navigationTitle(tile.displayName)
    }
}

/// Документ для экспорта настроек.
struct ConfigDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var settings: LauncherSettings

    init(settings: LauncherSettings) { self.settings = settings }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        settings = try JSONDecoder().decode(LauncherSettings.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try SettingsStore.encode(settings))
    }
}

/// Ввод PIN перед настройками.
struct PINPromptView: View {
    let expected: String
    let completion: (Bool) -> Void
    @State private var pin = ""
    @State private var wrong = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill").font(.system(size: 36)).foregroundStyle(.secondary)
            Text("Введите PIN администратора").font(.title3.bold())
            SecureField("PIN", text: $pin)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 240)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .onSubmit(check)
            if wrong { Text("Неверный PIN").foregroundStyle(.red) }
            HStack {
                Button("Отмена") { completion(false) }
                Button("Войти", action: check).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(32)
        #if os(macOS)
        .frame(width: 360)
        #endif
    }

    private func check() {
        if pin == expected { completion(true) } else { wrong = true; pin = "" }
    }
}

extension Color {
    var hexString: String? {
        #if os(macOS)
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        #else
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        #endif
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }
}
