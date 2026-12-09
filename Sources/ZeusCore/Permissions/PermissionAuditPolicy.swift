import Foundation

/// Pure permissions audit policy comparing granted macOS TCC permissions against active Zeus features.
///
/// Surfaces clear "Granted, unused" warnings whenever a permission is granted in macOS System Settings
/// while every Zeus feature that uses it is switched off, so owners can revoke permissions they don't need.
public enum PermissionAuditPolicy {
    public enum PermissionID: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
        case microphone
        case speech
        case accessibility
        case camera
        case screen
        case systemAudio
        case bluetooth
        case filesAndFolders
        case appManagement
        case calendar
        case reminders
        case automation

        public var id: String { rawValue }
    }

    public struct ActiveFeatures: Equatable, Sendable {
        public var voiceOrDictation: Bool
        public var speechRecognition: Bool
        public var accessibilityFeatures: Bool
        public var cameraFeatures: Bool
        public var screenCaptureFeatures: Bool
        public var systemAudioFeatures: Bool
        public var bluetoothFeatures: Bool
        public var filesFeatures: Bool
        public var appManagementFeatures: Bool
        public var calendarFeatures: Bool
        public var remindersFeatures: Bool
        public var musicAutomationFeatures: Bool
        public var recordlyFeatures: Bool
        public var teleprompterFeatures: Bool
        public var liveSpectrumFeatures: Bool
        public var bannerAutoDismisserFeatures: Bool
        public var notchWatchFeatures: Bool

        public init(
            voiceOrDictation: Bool = false,
            speechRecognition: Bool = false,
            accessibilityFeatures: Bool = false,
            cameraFeatures: Bool = false,
            screenCaptureFeatures: Bool = false,
            systemAudioFeatures: Bool = false,
            bluetoothFeatures: Bool = false,
            filesFeatures: Bool = false,
            appManagementFeatures: Bool = false,
            calendarFeatures: Bool = false,
            remindersFeatures: Bool = false,
            musicAutomationFeatures: Bool = false,
            recordlyFeatures: Bool = false,
            teleprompterFeatures: Bool = false,
            liveSpectrumFeatures: Bool = false,
            bannerAutoDismisserFeatures: Bool = false,
            notchWatchFeatures: Bool = false
        ) {
            self.voiceOrDictation = voiceOrDictation
            self.speechRecognition = speechRecognition
            self.accessibilityFeatures = accessibilityFeatures
            self.cameraFeatures = cameraFeatures
            self.screenCaptureFeatures = screenCaptureFeatures
            self.systemAudioFeatures = systemAudioFeatures
            self.bluetoothFeatures = bluetoothFeatures
            self.filesFeatures = filesFeatures
            self.appManagementFeatures = appManagementFeatures
            self.calendarFeatures = calendarFeatures
            self.remindersFeatures = remindersFeatures
            self.musicAutomationFeatures = musicAutomationFeatures
            self.recordlyFeatures = recordlyFeatures
            self.teleprompterFeatures = teleprompterFeatures
            self.liveSpectrumFeatures = liveSpectrumFeatures
            self.bannerAutoDismisserFeatures = bannerAutoDismisserFeatures
            self.notchWatchFeatures = notchWatchFeatures
        }

        public func uses(_ permission: PermissionID) -> Bool {
            switch permission {
            case .microphone:
                voiceOrDictation || recordlyFeatures || teleprompterFeatures
            case .speech:
                speechRecognition || teleprompterFeatures
            case .accessibility:
                accessibilityFeatures || bannerAutoDismisserFeatures
            case .camera:
                cameraFeatures
            case .screen:
                screenCaptureFeatures || recordlyFeatures || notchWatchFeatures
            case .systemAudio:
                systemAudioFeatures || liveSpectrumFeatures || recordlyFeatures
            case .bluetooth:
                bluetoothFeatures
            case .filesAndFolders:
                filesFeatures
            case .appManagement:
                appManagementFeatures
            case .calendar:
                calendarFeatures
            case .reminders:
                remindersFeatures
            case .automation:
                musicAutomationFeatures
            }
        }
    }

    public struct AuditItem: Equatable, Sendable, Identifiable {
        public var id: PermissionID { permission }
        public var permission: PermissionID
        public var granted: Bool
        public var usedByActiveFeature: Bool
        public var isUnusedGrant: Bool { granted && !usedByActiveFeature }

        public init(permission: PermissionID, granted: Bool, usedByActiveFeature: Bool) {
            self.permission = permission
            self.granted = granted
            self.usedByActiveFeature = usedByActiveFeature
        }
    }

    /// Returns human-readable names of active Zeus features currently requiring `permission`.
    public static func activeConsumers(
        for permission: PermissionID,
        activeFeatures: ActiveFeatures
    ) -> [String] {
        var names: [String] = []
        switch permission {
        case .microphone:
            if activeFeatures.voiceOrDictation { names.append("Voice & Dictation") }
            if activeFeatures.recordlyFeatures { names.append("Screen Recorder") }
            if activeFeatures.teleprompterFeatures { names.append("Teleprompter voice tracking") }
        case .speech:
            if activeFeatures.speechRecognition { names.append("Apple Speech dictation") }
            if activeFeatures.teleprompterFeatures { names.append("Teleprompter voice tracking") }
        case .accessibility:
            if activeFeatures.accessibilityFeatures { names.append("Window, Dock, Mouse & Keyboard utilities") }
            if activeFeatures.bannerAutoDismisserFeatures { names.append("Banner auto-dismisser") }
        case .camera:
            if activeFeatures.cameraFeatures { names.append("Camera Mirror / Face Presence") }
        case .screen:
            if activeFeatures.screenCaptureFeatures { names.append("Screen Vision, Previews & Capture") }
            if activeFeatures.recordlyFeatures { names.append("Screen Recorder") }
            if activeFeatures.notchWatchFeatures { names.append("Notch Region Watch") }
        case .systemAudio:
            if activeFeatures.systemAudioFeatures { names.append("Per-app Sound Desk") }
            if activeFeatures.liveSpectrumFeatures { names.append("Live Notch Equalizer") }
            if activeFeatures.recordlyFeatures { names.append("Screen Recorder system audio") }
        case .bluetooth:
            if activeFeatures.bluetoothFeatures { names.append("Earbuds & Sleep Bluetooth") }
        case .filesAndFolders:
            if activeFeatures.filesFeatures { names.append("Notch Downloads, Finder & Wallpaper") }
        case .appManagement:
            if activeFeatures.appManagementFeatures { names.append("DMG Installer & App Management") }
        case .calendar:
            if activeFeatures.calendarFeatures { names.append("Notch Calendar & Agenda") }
        case .reminders:
            if activeFeatures.remindersFeatures { names.append("Notch Reminders & To-Do") }
        case .automation:
            if activeFeatures.musicAutomationFeatures { names.append("Music Controls, Queue & Finder") }
        }
        return names
    }

    /// Evaluates every permission and returns items flagging any granted permission with no active consumer.
    public static func audit(
        granted: [PermissionID: Bool],
        activeFeatures: ActiveFeatures
    ) -> [AuditItem] {
        PermissionID.allCases.map { perm in
            AuditItem(
                permission: perm,
                granted: granted[perm] ?? false,
                usedByActiveFeature: activeFeatures.uses(perm)
            )
        }
    }

    public static func unusedGrantedPermissions(
        granted: [PermissionID: Bool],
        activeFeatures: ActiveFeatures
    ) -> [PermissionID] {
        audit(granted: granted, activeFeatures: activeFeatures)
            .filter(\.isUnusedGrant)
            .map(\.permission)
    }
}
