import AppKit
import Foundation
#if canImport(Translation)
import Translation
#endif

enum TranslationPackStatus: Equatable {
    case installed
    case needsDownload
    case unsupported
    case unavailable
}

@MainActor
enum TranslationPacks {
    static let probeSourceCode = "en"

    static func appleCode(_ code: String) -> String {
        switch code {
        case "zh-CN": "zh-Hans"
        case "zh-TW": "zh-Hant"
        default: code
        }
    }

    static func openSystemTranslationSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Localization-Settings.extension?translation",
            "x-apple.systempreferences:com.apple.Localization-Settings.extension?Translation",
            "x-apple.systempreferences:com.apple.Localization-Settings.extension",
        ]
        for s in urls {
            if let url = URL(string: s), NSWorkspace.shared.open(url) { return }
        }
    }

    static func status(from source: String, to target: String) async -> TranslationPackStatus {
        #if canImport(Translation)
        if #available(macOS 26, *) {
            if languageBase(source) == languageBase(target) { return .unsupported }
            let from = Locale.Language(identifier: appleCode(source))
            let to = Locale.Language(identifier: appleCode(target))
            let result = await LanguageAvailability().status(from: from, to: to)
            switch result {
            case .installed: return .installed
            case .supported: return .needsDownload
            case .unsupported: return .unsupported
            @unknown default: return .unsupported
            }
        }
        #endif
        return .unavailable
    }

    static func status(forTarget code: String) async -> TranslationPackStatus {
        await status(from: probeSourceCode, to: code)
    }

    static func label(_ status: TranslationPackStatus) -> String {
        switch status {
        case .installed: return L("已安装")
        case .needsDownload: return L("需要下载")
        case .unsupported: return L("本机不支持")
        case .unavailable: return L("需更新系统")
        }
    }
}
