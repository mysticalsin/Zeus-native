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
        public var calendarFeatures: Bool
        public var remindersFeatures: Bool
        public var musicAutomationFeatures: Bool

        public init(
            voiceOrDictation: Bool = false,
            speechRecognition: Bool = false,
            accessibilityFeatures: Bool = false,
            cameraFeatures: Bool = false,
            screenCaptureFeatures: Bool = false,
            calendarFeatures: Bool = false,
            remindersFeatures: Bool = false,
            musicAutomationFeatures: Bool = false
        ) {
            self.voiceOrDictation = voiceOrDictation
            self.speechRecognition = speechRecognition
            self.accessibilityFeatures = accessibilityFeatures
            self.cameraFeatures = cameraFeatures
            self.screenCaptureFeatures = screenCaptureFeatures
            self.calendarFeatures = calendarFeatures
            self.remindersFeatures = remindersFeatures
            self.musicAutomationFeatures = musicAutomationFeatures
        }

        public func uses(_ permission: PermissionID) -> Bool {
            switch permission {
            case .microphone: voiceOrDictation
            case .speech: speechRecognition
            case .accessibility: accessibilityFeatures
            case .camera: cameraFeatures
            case .screen: screenCaptureFeatures
            case .calendar: calendarFeatures
            case .reminders: remindersFeatures
            case .automation: musicAutomationFeatures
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
