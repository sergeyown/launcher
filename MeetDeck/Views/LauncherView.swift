import SwiftUI

private struct UIScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues {
    /// Масштаб интерфейса под размер экрана (ТВ 4K, ноутбук, iPhone).
    var uiScale: CGFloat {
        get { self[UIScaleKey.self] }
        set { self[UIScaleKey.self] = newValue }
    }
}

/// Главный экран лаунчера.
struct LauncherView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 760
            let scale = compact ? 1 : min(max(min(geo.size.width / 1280, geo.size.height / 800), 0.75), 2.2)
            ZStack {
                BackgroundView(image: model.backgroundImage)

                Group {
                    if compact { compactLayout } else { wideLayout(scale: scale) }
                }
                .environment(\.uiScale, scale)
                .foregroundStyle(.white)

                if let toast = model.toast {
                    VStack {
                        Spacer()
                        Text(toast)
                            .font(.callout.weight(.medium))
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            .background(.black.opacity(0.75), in: Capsule())
                            .foregroundStyle(.white)
                            .padding(.bottom, 40)
                    }
                    .transition(.opacity)
                }

                if model.showWhiteboard {
                    WhiteboardView { model.showWhiteboard = false }
                        .transition(.opacity)
                        .zIndex(2)
                }

                if model.showSlideshow {
                    SlideshowView(items: model.slideshowItems,
                                  interval: TimeInterval(model.settings.slideshow.mediaIntervalSeconds)) {
                        model.dismissSlideshow()
                    }
                    .transition(.opacity)
                    .zIndex(3)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: model.showSlideshow)
            .animation(.easeInOut(duration: 0.25), value: model.showWhiteboard)
            .animation(.easeInOut(duration: 0.25), value: model.toast)
        }
        .ignoresSafeArea()
        .sheet(isPresented: Binding(get: { model.showSettings }, set: { model.showSettings = $0 })) {
            SettingsView()
                .environment(model)
        }
        .sheet(isPresented: Binding(get: { model.showPINPrompt }, set: { model.showPINPrompt = $0 })) {
            PINPromptView(expected: model.settings.adminPIN) { ok in
                model.showPINPrompt = false
                if ok {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        model.showSettings = true
                    }
                }
            }
        }
    }

    private func wideLayout(scale s: CGFloat) -> some View {
        VStack(spacing: 22 * s) {
            HeaderView()
            HStack(alignment: .top, spacing: 22 * s) {
                VStack(spacing: 22 * s) {
                    MeetingCardView()
                    if !model.settings.tiles.isEmpty { AppPanelView() }
                }
                .frame(maxWidth: .infinity)
                if model.settings.calendarSource != .noCalendar {
                    MeetingListView()
                        .frame(width: 380 * s)
                }
            }
            .frame(maxHeight: .infinity)
            FooterView()
        }
        .padding(.horizontal, 40 * s)
        .padding(.top, 30 * s)
        .padding(.bottom, 20 * s)
    }

    private var compactLayout: some View {
        ScrollView {
            VStack(spacing: 16) {
                HeaderView()
                MeetingCardView()
                if !model.settings.tiles.isEmpty { AppPanelView() }
                if model.settings.calendarSource != .noCalendar {
                    MeetingListView().frame(minHeight: 260)
                }
                FooterView()
            }
            .padding(.horizontal, 16)
            .padding(.top, 56)
            .padding(.bottom, 24)
        }
    }
}

// MARK: - Фон

struct BackgroundView: View {
    let image: PlatformImage?

    var body: some View {
        ZStack {
            if let image {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFill()
                    .overlay(Color.black.opacity(0.25))
            } else {
                LinearGradient(colors: [Color(hex: "#1B1F4B")!, Color(hex: "#23346E")!, Color(hex: "#0F6E78")!],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle()
                    .fill(Color(hex: "#5B8CFF")!.opacity(0.35))
                    .frame(width: 700, height: 700)
                    .blur(radius: 160)
                    .offset(x: -380, y: -260)
                Circle()
                    .fill(Color(hex: "#21D4B4")!.opacity(0.28))
                    .frame(width: 600, height: 600)
                    .blur(radius: 160)
                    .offset(x: 420, y: 300)
            }
        }
        .ignoresSafeArea()
        .clipped()
    }
}

// MARK: - Шапка

struct HeaderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.uiScale) private var s

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6 * s) {
                Text(model.settings.roomName)
                    .font(.system(size: 30 * s, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if model.settings.calendarSource != .noCalendar {
                    HStack(spacing: 8 * s) {
                        Circle().fill(status.color).frame(width: 12 * s, height: 12 * s)
                        Text(status.text)
                            .font(.system(size: 17 * s, weight: .medium))
                            .opacity(0.9)
                    }
                }
            }
            Spacer(minLength: 16)
            VStack(alignment: .trailing, spacing: 2 * s) {
                Text(Formatters.time.string(from: model.now))
                    .font(.system(size: 46 * s, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(Formatters.dayHeader.string(from: model.now).capitalizedFirst)
                    .font(.system(size: 16 * s, weight: .medium))
                    .opacity(0.85)
            }
        }
    }

    private var status: (text: String, color: Color) {
        let now = model.now
        let timed = model.meetings.filter { !$0.isAllDay }
        if let current = timed.first(where: { $0.isNow(now) }) {
            return ("Занято до \(Formatters.time.string(from: current.end))", Color(hex: "#FF5A5F")!)
        }
        if let next = timed.first(where: { $0.start > now }) {
            return ("Свободно до \(Formatters.time.string(from: next.start))", Color(hex: "#2BD98B")!)
        }
        return ("Свободно до конца дня", Color(hex: "#2BD98B")!)
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Подвал

struct FooterView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.uiScale) private var s

    var body: some View {
        HStack {
            if model.isLoading {
                ProgressView().controlSize(.small).tint(.white)
            }
            Text(model.settings.footerText)
                .font(.system(size: 14 * s))
                .opacity(0.75)
            Spacer()
            Button {
                model.openSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 20 * s))
                    .padding(10 * s)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Настройки")
        }
    }
}

// MARK: - Стеклянная панель

struct GlassPanel: ViewModifier {
    @Environment(\.uiScale) private var s
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: 26 * s, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26 * s, style: .continuous).strokeBorder(.white.opacity(0.18)))
            .environment(\.colorScheme, .dark)
    }
}

extension View {
    func glassPanel() -> some View { modifier(GlassPanel()) }
}
