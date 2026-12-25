import AppKit
import Foundation
import Observation
import ZeusCore

/// N6: resolves whether an update badge should show and handles dismiss / install.
@MainActor
@Observable
final class UpdateCoordinator {
    static let shared = UpdateCoordinator()

    private(set) var badgeState: UpdateBadgeState = .hidden
    var onBadgeDidChange: (() -> Void)?
    private let source: any UpdateSource
    private let defaults: UserDefaults
    private var pollTask: Task<Void, Never>?
    private var refreshState = UpdateRefresh.State.idle
    private var refreshTask: Task<Void, Never>?
    private var lastRefreshToken: UInt64 = 0
    private var lastFeedSucceeded = false
    private var retrySchedule = LiveDataRetrySchedule(delays: [15, 60, 300, 3600])

    private let feedSettings: @MainActor () -> (auto: Bool, url: String)
    /// What the last "Check now" found, in words.
    private(set) var checkNote: String?
    /// Kept so a background refresh with automatic checks off does not erase what "Check now" found.
    private var manualOffer: UpdateOffer?

    init(
        defaults: UserDefaults = .standard,
        source: (any UpdateSource)? = nil,
        feedSettings: @escaping @MainActor () -> (auto: Bool, url: String) = {
            (SettingsStore.shared.bool("about.autoUpdate"), SettingsStore.shared.string("about.updateFeedURL"))
        }
    ) {
        self.defaults = defaults
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        self.source = source ?? BundleUpdateSource(bundleShortVersion: version)
        self.feedSettings = feedSettings
        refreshBadge()
    }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollFeedIfNeeded()
                let sleepSeconds: TimeInterval = await MainActor.run { [weak self] in
                    guard let self else { return 3600 }
                    guard SettingsStore.shared.bool("about.autoUpdate"), !self.lastFeedSucceeded else { return 3600 }
                    return self.retrySchedule.recordFailure()
                }
                try? await Task.sleep(for: .seconds(sleepSeconds))
            }
        }
    }

    func handleConnectivityOrWake() {
        guard !TopBarStyle.isSnapshot else { return }
        retrySchedule.resetBackoff()
        if SettingsStore.shared.bool("about.autoUpdate"), !lastFeedSucceeded {
            refreshBadge()
        }
    }

    /// "Check now": asks the feed even when automatic checks are off, and says what happened.
    func checkNow() async {
        checkNote = nil
        refreshBadge(manual: true)
        await refreshTask?.value
    }

    func refreshBadge(manual: Bool = false) {
        let current = source.currentVersion()
        let (feedOn, feedURL) = feedSettings()
        let fake = defaults.string(forKey: DebugUpdateFake.defaultsKey)
        lastRefreshToken &+= 1
        let token = lastRefreshToken
        let (next, effects) = UpdateRefresh.reduce(refreshState, .requested(token: token))
        refreshState = next
        for effect in effects {
            switch effect {
            case .cancelFetch:
                refreshTask?.cancel()
                refreshTask = nil
            case .startFetch:
                refreshTask = Task { @MainActor [weak self] in
                    await self?.fetch(token: token, current: current, feedOn: feedOn, manual: manual, feedURL: feedURL, fake: fake)
                }
            case .apply:
                break
            }
        }
    }

    /// Only the newest request writes the badge: an older check that finishes late is dropped.
    private func fetch(token: UInt64, current: ZeusVersion, feedOn: Bool, manual: Bool, feedURL: String, fake: String?) async {
        let liveOffer = await source.latestOffer(feedEnabled: feedOn || manual, feedURL: feedURL)
        var offer = liveOffer
        let fetchedLive = liveOffer != nil
        if offer == nil, let fake, let v = ZeusVersion(parsing: fake) {
            offer = UpdateOffer(latest: v)
        }
        let (next, effects) = UpdateRefresh.reduce(refreshState, .completed(token: token))
        refreshState = next
        guard effects.contains(.apply(token: token)) else { return }
        refreshTask = nil
        if manual {
            if feedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                manualOffer = nil
                checkNote = "Add an update feed URL first."
            } else if let liveOffer {
                manualOffer = liveOffer
                checkNote = liveOffer.latest > current ? "Version \(liveOffer.latest.displayShort) is available." : "Zeus is up to date."
            } else {
                manualOffer = nil
                checkNote = "Could not read the update feed. Check the URL and try again."
            }
        }
        if fetchedLive || !feedOn {
            lastFeedSucceeded = true
            retrySchedule.recordSuccess()
        } else {
            lastFeedSucceeded = false
        }
        badgeState = UpdateBadgeLogic.badgeState(
            current: current,
            offer: offer ?? manualOffer,
            feedEnabled: feedOn || manualOffer != nil,
            debugFake: fake,
            defaults: defaults
        )
        onBadgeDidChange?()
        maybePresentHUD()
    }

    func setDebugFakeVersion(_ version: String?) {
        if let version, !version.isEmpty {
            defaults.set(version, forKey: DebugUpdateFake.defaultsKey)
        } else {
            defaults.removeObject(forKey: DebugUpdateFake.defaultsKey)
        }
        refreshBadge()
    }

    func dismissCurrent() {
        guard case .available(let offer, _) = badgeState else { return }
        UpdateDismissalStore.dismiss(offer.latest, defaults: defaults)
        refreshBadge()
    }

    func performUpdate() {
        guard case .available(let offer, _) = badgeState else { return }
        // The offer's link is re-checked here: only HTTPS ever reaches the browser.
        if let url = offer.downloadURL, UpdateFeedPolicy.isSecure(url) {
            NSWorkspace.shared.open(url)
        } else if let url = URL(string: "https://zeus.app") {
            NSWorkspace.shared.open(url)
        }
    }

    var menuBarBadgeText: String? {
        guard case .available(let offer, _) = badgeState else { return nil }
        return UpdateBadgeLogic.rollLabel(from: nil, to: offer.latest)
    }

    private func pollFeedIfNeeded() async {
        let task: Task<Void, Never>? = await MainActor.run {
            refreshBadge()
            return refreshTask
        }
        await task?.value
    }

    private func maybePresentHUD() {
        guard case .available(let offer, _) = badgeState else { return }
        guard UpdateHUDPresentation.shouldShowHUD(for: offer, defaults: defaults) else { return }
        UpdateHUDPresentation.markHUDShown(for: offer, defaults: defaults)
        NotchControllerBridge.controller?.showUpdateBadge(offer: offer)
    }
}

extension NotchController {
    func showUpdateBadge(offer: UpdateOffer) {
        let line = NotchModel.NotificationLine(
            id: Int64(offer.latest.major * 10_000 + offer.latest.minor * 100 + offer.latest.patch),
            app: "Zeus",
            title: UpdateBadgeLogic.rollLabel(from: nil, to: offer.latest),
            detail: ""
        )
        showNotificationLine(line)
    }
}
