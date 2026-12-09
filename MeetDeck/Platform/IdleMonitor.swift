import Foundation
#if os(macOS)
import AppKit
import CoreGraphics
#else
import UIKit
import UIKit.UIGestureRecognizerSubclass
#endif

/// Время простоя: нет касаний, мыши и клавиатуры.
@MainActor
final class IdleMonitor {
    private(set) var lastActivity = Date()
    #if os(iOS)
    private var installed = false
    #endif

    func touch() { lastActivity = Date() }

    var idleSeconds: TimeInterval {
        #if os(macOS)
        // Системный простой: учитывает ввод в любых приложениях.
        let anyEvent = CGEventType(rawValue: ~0)!
        let system = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
        return min(system, Date().timeIntervalSince(lastActivity))
        #else
        installIfNeeded()
        return Date().timeIntervalSince(lastActivity)
        #endif
    }

    #if os(iOS)
    /// Распознаватель на окне, который только отмечает касания и не мешает интерфейсу.
    private func installIfNeeded() {
        guard !installed else { return }
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else { return }
        let recognizer = ActivityRecognizer { [weak self] in self?.touch() }
        window.addGestureRecognizer(recognizer)
        installed = true
    }
    #endif
}

#if os(iOS)
private final class ActivityRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let onActivity: () -> Void

    init(onActivity: @escaping () -> Void) {
        self.onActivity = onActivity
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onActivity()
        state = .failed
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
#endif
