import SwiftUI
import Observation
import EventKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
@Observable
final class AppModel {
    var settings: LauncherSettings {
        didSet {
            guard settings != oldValue else { return }
            SettingsStore.save(settings)
            if settings.calendarSource != oldValue.calendarSource
                || settings.icsURL != oldValue.icsURL
                || settings.selectedCalendarIDs != oldValue.selectedCalendarIDs {
                Task { await refreshMeetings() }
            }
            if settings.kioskEnabled != oldValue.kioskEnabled { applyKiosk() }
            #if os(macOS)
            if settings.autostartEnabled != oldValue.autostartEnabled {
                AutostartManager.set(enabled: settings.autostartEnabled)
            }
            #else
            UIApplication.shared.isIdleTimerDisabled = settings.keepScreenOn
            #endif
        }
    }

    var now = Date()
    var meetings: [Meeting] = []
    var calendarError: String?
    var isLoading = false
    var userSelectedID: String?
    var showSlideshow = false
    var showWhiteboard = false
    var showSettings = false
    var showPINPrompt = false
    var toast: String?
    var backgroundImage: PlatformImage?
    var slideshowItems: [URL] = []

    let calendar = CalendarService()
    let idle = IdleMonitor()

    /// Время нажатия «Подключиться» / запуска приложения.
    private var externalLaunchAt: Date?
    /// Сейчас пользователь во внешнем приложении (ВКС).
    private(set) var inExternalApp = false
    private var returnedFromExternalAt: Date?
    private var lastRefresh = Date.distantPast
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init() {
        settings = SettingsStore.load()
        reloadMedia()
    }

    // MARK: - Жизненный цикл

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { Task { await self?.refreshMeetings() } }
        })
        #if os(macOS)
        observers.append(nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didResignActive() }
        })
        observers.append(nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didBecomeActive() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.otherAppTerminated() }
        })
        if settings.autostartEnabled { AutostartManager.set(enabled: true) }
        #else
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenOn
        observers.append(nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didResignActive() }
        })
        observers.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didBecomeActive() }
        })
        #endif
        Task {
            if settings.calendarSource == .system, !calendar.hasAccess, !calendar.accessDenied {
                _ = await calendar.requestAccess()
            }
            await refreshMeetings()
        }
    }

    private func tick() {
        let previous = now
        now = Date()
        if !Calendar.current.isDate(previous, inSameDayAs: now) || now.timeIntervalSince(lastRefresh) > 60 {
            Task { await refreshMeetings() }
        }
        // Сброс ручного выбора после простоя.
        if userSelectedID != nil, idle.idleSeconds > Double(settings.resetSelectionMinutes * 60) {
            userSelectedID = nil
        }
        updateSlideshow()
    }

    func refreshMeetings() async {
        lastRefresh = Date()
        isLoading = true
        defer { isLoading = false }
        do {
            meetings = try await calendar.meetings(for: settings, day: now)
            calendarError = nil
            if settings.calendarSource == .system, !calendar.hasAccess {
                calendarError = "Нет доступа к календарю. Разрешите доступ в настройках."
            }
        } catch {
            calendarError = error.localizedDescription
        }
    }

    // MARK: - Встречи

    var visibleMeetings: [Meeting] {
        meetings.filter { settings.showPastMeetings || !$0.isPast(now) }
    }

    /// Встреча по умолчанию: идущая сейчас, иначе ближайшая.
    var autoSelected: Meeting? {
        let list = visibleMeetings.filter { !$0.isAllDay }
        return list.first { $0.isNow(now) } ?? list.first { $0.start > now } ?? visibleMeetings.first { !$0.isPast(now) }
    }

    var selectedMeeting: Meeting? {
        if let id = userSelectedID, let m = visibleMeetings.first(where: { $0.id == id }) { return m }
        return autoSelected
    }

    func select(_ meeting: Meeting) {
        idle.touch()
        userSelectedID = meeting.id
    }

    func join(_ meeting: Meeting) {
        idle.touch()
        guard let url = meeting.joinURL else { return }
        externalLaunchAt = Date()
        Launcher.open(candidates: LinkExtractor.launchCandidates(for: url)) { [weak self] ok in
            if !ok { self?.showToast("Не удалось открыть ссылку на встречу") }
        }
    }

    func launch(_ tile: AppTile) {
        idle.touch()
        if tile.preset == "whiteboard" { showWhiteboard = true; return }
        externalLaunchAt = Date()
        Launcher.launch(tile) { [weak self] ok in
            if !ok { self?.showToast("Не удалось запустить «\(tile.displayName)»") }
        }
    }

    func showToast(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if toast == text { toast = nil }
        }
    }

    // MARK: - Внешние приложения

    private func didResignActive() {
        if let t = externalLaunchAt, Date().timeIntervalSince(t) < 60 { inExternalApp = true }
        showSlideshow = false
    }

    private func didBecomeActive() {
        if inExternalApp {
            inExternalApp = false
            returnedFromExternalAt = Date()
        }
        externalLaunchAt = nil
        idle.touch()
        Task { await refreshMeetings() }
    }

    #if os(macOS)
    private func otherAppTerminated() {
        guard settings.returnToLauncherOnAppQuit || settings.kioskEnabled, !NSApp.isActive else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            KioskManager.shared.bringToFront()
        }
    }

    func attach(window: NSWindow) {
        guard KioskManager.shared.window !== window else { return }
        KioskManager.shared.window = window
        window.backgroundColor = .black
        applyKiosk()
    }
    #endif

    func applyKiosk() {
        #if os(macOS)
        KioskManager.shared.apply(enabled: settings.kioskEnabled)
        #endif
    }

    func quitApp() {
        #if os(macOS)
        KioskManager.shared.quit()
        #endif
    }

    // MARK: - Слайд-шоу

    private func updateSlideshow() {
        let s = settings.slideshow
        let idleTime = idle.idleSeconds
        guard s.enabled, !slideshowItems.isEmpty, !showSettings, !showWhiteboard, !showPINPrompt, !inExternalApp else {
            showSlideshow = false; return
        }
        if showSlideshow {
            // Любая активность закрывает слайд-шоу.
            if idleTime < 1 { showSlideshow = false }
            return
        }
        let margin = TimeInterval(s.prePostMeetingCloseMinutes * 60)
        let busy = meetings.contains { m in
            !m.isAllDay && m.start.addingTimeInterval(-margin) <= now && now <= m.end.addingTimeInterval(margin)
        }
        if busy { return }
        if let r = returnedFromExternalAt, now.timeIntervalSince(r) < TimeInterval(s.postCallGraceSeconds) { return }
        if idleTime >= TimeInterval(s.idleDelaySeconds) { showSlideshow = true }
    }

    func dismissSlideshow() {
        idle.touch()
        showSlideshow = false
    }

    // MARK: - Медиа

    func reloadMedia() {
        backgroundImage = Storage.backgroundFile.flatMap(PlatformImageLoader.load)
        slideshowItems = Storage.slideshowItems()
    }

    // MARK: - Настройки

    func openSettings() {
        idle.touch()
        if settings.adminPIN.isEmpty { showSettings = true } else { showPINPrompt = true }
    }
}
