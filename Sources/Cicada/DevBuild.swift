import Foundation

enum DevBuild {
    static let label: String? = {
        if let stamp = Bundle.main.object(forInfoDictionaryKey: "LiveSubsDev") as? String { return stamp }
        return Bundle.main.bundleIdentifier == nil ? "swift run" : nil
    }()

    static var isDev: Bool { label != nil }

    static var isLive: Bool {
        Bundle.main.bundleIdentifier?.hasSuffix(".live") == true
    }

    static var isNoo: Bool {
        Bundle.main.bundleIdentifier == "com.phamchinang.noolisten"
    }

    static var supportFolder: String {
        if isNoo { return "Noo Listen" }
        if isDev { return "LiveSubs Dev" }
        if isLive { return "LiveSubs Live" }
        return "LiveSubs"
    }

    static let channel = ProcessInfo.processInfo.environment["CICADA_DEBUG_CHANNEL"].flatMap { $0.isEmpty ? nil : $0 }
    static var debugChannel: String { "com.wquguru.cicada.debug" + (channel.map { "." + $0 } ?? "") }

    static var logPath: String {
        let base: String
        if isNoo { base = "/tmp/noolisten-debug" }
        else if isDev { base = "/tmp/livesubs-dev-debug" }
        else if isLive { base = "/tmp/livesubs-live-debug" }
        else { base = "/tmp/livesubs-debug" }
        return base + (channel.map { "-" + $0 } ?? "") + ".log"
    }
}
