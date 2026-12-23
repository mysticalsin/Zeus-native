import Foundation
import ZeusCore

/// The app's one timer notification, kept in step with the notch timer by `TopBarModel.focus`'s `didSet`.
/// Notifications that are off, or a build that is not a `.app`, leave the notch timer working and say nothing.
@MainActor
enum TimerRing {
    static let shared = TimerRingController(
        notifier: UserNotificationTimer(),
        french: Locale.current.language.languageCode?.identifier == "fr")
}
