import AppKit
import Foundation

func L(_ value: String.LocalizationValue) -> String { brandUI(String(localized: value)) }

func brandUI(_ s: String) -> String {
    guard DevBuild.isNoo else { return s }
    if s.contains("Apache-2.0") || s.contains("wquguru/cicada") { return s }
    return s
        .replacingOccurrences(of: "Cicada", with: "Noo Listen")
        .replacingOccurrences(of: "知了", with: "Noo Listen")
}

var uiLocale: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "zh-Hans") }

var uiIsChinese: Bool { (Bundle.main.preferredLocalizations.first ?? "zh").hasPrefix("zh") }

func dateText(_ date: Date, _ template: String) -> String {
    let f = DateFormatter()
    f.locale = uiLocale
    f.setLocalizedDateFormatFromTemplate(template)
    return f.string(from: date)
}

let appDisplayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? L("知了")

enum AppLanguage {
    static let key = "appLanguage"

    static var options: [(id: String, title: String)] {
        [
            ("", L("跟随系统")),
            ("vi", "Tiếng Việt"),
            ("en", "English"),
            ("ja", "日本語"),
            ("ko", "한국어"),
            ("zh-Hans", "简体中文"),
        ]
    }

    static func title(for code: String) -> String {
        options.first { $0.id == code }?.title ?? L("跟随系统")
    }

    static func applyAtLaunch() {
        let defaults = UserDefaults.standard
        let isNoo = Bundle.main.bundleIdentifier == "com.phamchinang.noolisten"
        let stored = defaults.object(forKey: key) as? String
        if stored == nil && !isNoo { return }
        let code: String?
        if let stored {
            code = stored.isEmpty ? nil : stored
        } else {
            defaults.set("vi", forKey: key)
            code = "vi"
        }
        if let code {
            defaults.set([code], forKey: "AppleLanguages")
        } else {
            defaults.removeObject(forKey: "AppleLanguages")
        }
    }

    static func needsRelaunch(desired: String) -> Bool {
        let preferred = Bundle.main.preferredLocalizations.first ?? ""
        if desired.isEmpty {
            return UserDefaults.standard.object(forKey: "AppleLanguages") != nil
        }
        return !preferred.hasPrefix(desired)
    }

    static func relaunch() {
        applyAtLaunch()
        let url = Bundle.main.bundleURL
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
