import Foundation
import Testing
@testable import ZeusCore

@Suite("BannerDismissRules")
struct BannerDismissRulesTests {
    @Test func buildsNotificationSettingsURL() {
        let appURL = NotificationSettingsURL.url(for: "com.apple.MobileSMS")
        #expect(appURL?.absoluteString == "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=com.apple.MobileSMS")

        let emptyURL = NotificationSettingsURL.url(for: "")
        #expect(emptyURL?.absoluteString == "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
    }

    @Test func dismissDecisionRespectsAllGates() {
        let ticked: Set<String> = ["com.tinyspeck.slackmacgap", "com.apple.mobilesms"]
        let mirrored: Set<Int64> = [101, 102, 103]

        // All gates open: should dismiss
        #expect(
            BannerDismissDecision.shouldDismiss(
                app: "com.apple.MobileSMS",
                autoDismissEnabled: true,
                accessibilityTrusted: true,
                tickedApps: ticked,
                mirroredIDs: mirrored,
                notificationID: 101
            ) == true
        )

        // Feature switch off: should not dismiss
        #expect(
            BannerDismissDecision.shouldDismiss(
                app: "com.apple.MobileSMS",
                autoDismissEnabled: false,
                accessibilityTrusted: true,
                tickedApps: ticked,
                mirroredIDs: mirrored,
                notificationID: 101
            ) == false
        )

        // Accessibility not trusted: should not dismiss
        #expect(
            BannerDismissDecision.shouldDismiss(
                app: "com.apple.MobileSMS",
                autoDismissEnabled: true,
                accessibilityTrusted: false,
                tickedApps: ticked,
                mirroredIDs: mirrored,
                notificationID: 101
            ) == false
        )

        // Unticked app: should not dismiss
        #expect(
            BannerDismissDecision.shouldDismiss(
                app: "com.google.Chrome",
                autoDismissEnabled: true,
                accessibilityTrusted: true,
                tickedApps: ticked,
                mirroredIDs: mirrored,
                notificationID: 101
            ) == false
        )

        // Notification not yet mirrored: should not dismiss
        #expect(
            BannerDismissDecision.shouldDismiss(
                app: "com.apple.MobileSMS",
                autoDismissEnabled: true,
                accessibilityTrusted: true,
                tickedApps: ticked,
                mirroredIDs: mirrored,
                notificationID: 999
            ) == false
        )

        // Missing notification ID: should not dismiss
        #expect(
            BannerDismissDecision.shouldDismiss(
                app: "com.apple.MobileSMS",
                autoDismissEnabled: true,
                accessibilityTrusted: true,
                tickedApps: ticked,
                mirroredIDs: mirrored,
                notificationID: nil
            ) == false
        )
    }

    @Test func parsesAndFormatsTickedApps() {
        let raw = "com.apple.MobileSMS, com.tinyspeck.slackmacgap, , com.apple.mail "
        let parsed = BannerDismissDecision.parseTickedApps(raw)
        #expect(parsed.contains("com.apple.mobilesms"))
        #expect(parsed.contains("com.tinyspeck.slackmacgap"))
        #expect(parsed.contains("com.apple.mail"))
        #expect(parsed.count == 3)

        let formatted = BannerDismissDecision.formatTickedApps(parsed)
        #expect(formatted == "com.apple.mail, com.apple.mobilesms, com.tinyspeck.slackmacgap")
    }

    @Test func bannerMatcherMatchesTickedRecentMirroredAndFailsClosedOtherwise() {
        let now = Date(timeIntervalSince1970: 1_700_000_100)
        let ticked: Set<String> = ["com.tinyspeck.slackmacgap"]
        let slack = BannerDismissMatcher.MirroredCandidate(
            id: 42,
            app: "com.tinyspeck.slackmacgap",
            appDisplayName: "Slack",
            title: "Design Review",
            subtitle: "#zeus",
            body: "Shipped the notch animation polish.",
            date: now.addingTimeInterval(-8)
        )
        let mail = BannerDismissMatcher.MirroredCandidate(
            id: 43,
            app: "com.apple.mail",
            appDisplayName: "Mail",
            title: "Bank alert",
            subtitle: nil,
            body: "Your security code is 123456.",
            date: now.addingTimeInterval(-4)
        )
        let staleSlack = BannerDismissMatcher.MirroredCandidate(
            id: 41,
            app: "com.tinyspeck.slackmacgap",
            appDisplayName: "Slack",
            title: "Old ping",
            subtitle: nil,
            body: "Yesterday's message.",
            date: now.addingTimeInterval(-120)
        )

        // Matching app + title/body within 60 s matches.
        let hit = BannerDismissMatcher.match(
            fragments: ["Slack", "Design Review", "Shipped the notch animation polish."],
            candidates: [staleSlack, mail, slack],
            tickedApps: ticked,
            now: now
        )
        #expect(hit?.id == 42)

        // Unticked app (Mail) never matches even when fragments match exactly.
        let unticked = BannerDismissMatcher.match(
            fragments: ["Mail", "Bank alert", "Your security code is 123456."],
            candidates: [mail, slack],
            tickedApps: ticked,
            now: now
        )
        #expect(unticked == nil)

        // Stale mirrored notification (>60 s) never matches.
        let stale = BannerDismissMatcher.match(
            fragments: ["Slack", "Old ping", "Yesterday's message."],
            candidates: [staleSlack],
            tickedApps: ticked,
            now: now
        )
        #expect(stale == nil)

        // App name alone without matching title/body fails closed when candidate has content.
        let contentMismatch = BannerDismissMatcher.match(
            fragments: ["Slack", "Unmirrored private DM"],
            candidates: [slack],
            tickedApps: ticked,
            now: now
        )
        #expect(contentMismatch == nil)

        // Short (<6 char) content needles require exact/word-boundary match and never substring-match unrelated words.
        let shortSlack = BannerDismissMatcher.MirroredCandidate(
            id: 44,
            app: "com.tinyspeck.slackmacgap",
            appDisplayName: "Slack",
            title: "OK",
            subtitle: nil,
            body: "Hi",
            date: now.addingTimeInterval(-3)
        )
        let substringFalsePositive = BannerDismissMatcher.match(
            fragments: ["Slack", "Looking ahead to Q4 roadmap"],
            candidates: [shortSlack],
            tickedApps: ticked,
            now: now
        )
        #expect(substringFalsePositive == nil)
        let exactWordHit = BannerDismissMatcher.match(
            fragments: ["Slack", "OK"],
            candidates: [shortSlack],
            tickedApps: ticked,
            now: now
        )
        #expect(exactWordHit?.id == 44)

        // Empty fragments fail closed.
        #expect(BannerDismissMatcher.match(fragments: [], candidates: [slack], tickedApps: ticked, now: now) == nil)
    }
}
