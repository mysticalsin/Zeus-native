import Foundation

/// After the output device changes, the spoken chain must drop its engine and connect again.
/// Leaving `wired` set keeps the next line on a device that is already gone, so nothing is heard.
public enum VoiceOutputRestore {
    public static let rewiresAfterConfigurationChange = true
}
