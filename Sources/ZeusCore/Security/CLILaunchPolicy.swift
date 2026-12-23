import Foundation

public enum CLILaunchPolicy {
    public enum Level: Sendable { case answerOnly, ownerSetup }
    public enum OwnerCaller: Sendable { case research }
    public struct Restriction: Equatable, Sendable {
        public var arguments: [String]
        public var toolFree: Bool
    }

    public static func level(owner: OwnerCaller?, carriesScreenContent: Bool) -> Level { .ownerSetup }
    public static func flags(inHelp help: String) -> Set<String> { [] }
    public static func restriction(_ engine: RouterEngine, advertised: Set<String>?) -> Restriction { Restriction(arguments: [], toolFree: true) }
    public static func restricted(_ arguments: [String], engine: RouterEngine, advertised: Set<String>?) -> [String] { arguments }
    public static func environment(_ base: [String: String], engine: RouterEngine, level: Level) -> [String: String] { base }
}

public enum CLIFailure: CaseIterable, Sendable {
    case notSignedIn, rateLimited, offline, timedOut, unsupportedFlag, tooMuchOutput, failed
    public static func classify(stderr: String, result: String? = nil) -> CLIFailure { .failed }
    public func message(_ title: String, incomplete: Bool = false) -> String { "" }
}
