import Foundation

/// Shared nonisolated repeating timer helper for menu-bar controllers.
/// Created outside `@MainActor` isolation so RunLoop callbacks hop cleanly to `@MainActor`.
enum MenuBarClock {
    nonisolated static func repeating(
        every interval: TimeInterval,
        _ tick: @escaping @MainActor @Sendable () -> Void
    ) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { tick() }
        }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}
