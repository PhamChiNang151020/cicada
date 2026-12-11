import SwiftUI
#if canImport(Translation)
import Translation
#endif

struct LanguageSettings: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    @State private var packStatus: [String: TranslationPackStatus] = [:]
    @State private var downloadSource = ""
    @State private var downloadTarget = ""
    @State private var downloadToken = 0
    @State private var downloadBusy: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !DevBuild.isNoo { route }
            group(L("听对方")) {
                SettingsRow(title: L("对方说的语言"), detail: heardDetail) {
                    PillMenu(value: heardValue, options: [("auto", L("自动识别"))] + sourceLanguages.map { ($0.locale, $0.name) }) {
                        model.sourceSelection = $0
                    }
                }
                SettingsRow(title: L("字幕"), detail: L("只看原文时不翻译，也不用 Ling 额度")) {
                    Segments(options: subtitleOptions, value: settings.subtitles) { model.setSubtitles($0) }
                }
                SettingsRow(title: L("翻译成"), detail: targetDetail, divider: false) {
                    PillMenu(value: settings.target == "system" ? L("跟随系统（\(targetName(model.listen.resolvedTarget))）")
                                                                : targetName(settings.target),
                             options: [("system", L("跟随系统"))] + targetLanguages.map { ($0.code, $0.name) }) {
                        model.targetSelection = $0
                    }
                }
            }
            if DevBuild.isNoo { compactPackGroup } else { packGroup }
            group(L("纪要")) {
                SettingsRow(title: L("纪要语言"), detail: L("实时纪要和完整版同一种语言"), divider: false) {
                    Segments(options: [("mine", L("我的语言 · \(targetName(settings.myLanguage))")), ("source", sourceTitle)],
                             value: settings.notesLanguage) { model.setNotesLanguage($0) }
                }
            }
            group(L("同声传译")) {
                if DevBuild.isNoo {
                    SettingsRow(title: L("把我说的翻译给对方"),
                                detail: settings.speakEnabled ? L("按住说话键；麦克风与虚拟麦克风在侧栏“同声传译”") : L("打开后把你说的翻给对方听")) {
                        Toggle("把我说的翻译给对方",
                               isOn: Binding(get: { settings.speakEnabled }, set: { model.enableSpeaking($0) }))
                            .toggleStyle(.switch).labelsHidden().controlSize(.small).tint(Palette.ink)
                    }
                }
                SettingsRow(title: L("我说"), detail: settings.speakEnabled ? nil : L("同声传译还没打开")) {
                    PillMenu(value: settings.speakFromLang.name, options: sourceLanguages.map { ($0.locale, $0.name) }) {
                        settings.speakFrom = $0
                        model.speakFromChanged()
                    }
                }
                SettingsRow(title: L("对方听到"), detail: L("跟随对方时，对方说什么语言就翻成什么"), divider: false) {
                    PillMenu(value: settings.speakTo == "room" ? L("跟随对方（\(targetName(model.speak.targetCode))）") : targetName(settings.speakTo),
                             options: [("room", L("跟随对方"))] + targetLanguages.map { ($0.code, $0.name) }) {
                        settings.speakTo = $0
                        model.objectWillChange.send()
                    }
                }
            }
        }
        .task { await refreshPackStatus() }
        .onChange(of: settings.target) { _, _ in
            Task { await refreshPackStatus() }
        }
        .modifier(TranslationDownloadModifier(
            source: downloadSource, target: downloadTarget, token: downloadToken
        ) {
            await refreshPackStatus()
            downloadBusy = nil
        })
    }

    // MARK: Pack status

    private var packGroup: some View {
        group(L("本机翻译语言包")) {
            VStack(alignment: .leading, spacing: 0) {
                Text(L("以英语为原文，检查各翻译语言是否已下载。未下载时点“需要下载”。"))
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
                ForEach(Array(targetLanguages.enumerated()), id: \.element.code) { i, lang in
                    let status = packStatus[lang.code] ?? .unavailable
                    let last = i == targetLanguages.count - 1
                    SettingsRow(title: lang.name, detail: packDetail(status), divider: !last) {
                        packBadge(lang.code, status)
                    }
                }
            }
        }
    }

    private struct CompactPack: Identifiable {
        var id: String { "\(from)->\(to)" }
        let from: String
        let to: String
        var title: String { "\(targetName(from)) -> \(targetName(to))" }
    }

    private var compactPacks: [CompactPack] {
        var packs = [CompactPack(from: "en", to: "vi"), CompactPack(from: "vi", to: "en")]
        let current = model.listen.resolvedTarget
        if targetLanguages.contains(where: { $0.code == current }),
           current != "vi", current != "en" {
            packs.append(CompactPack(from: "en", to: current))
        }
        return packs
    }

    private var compactPackGroup: some View {
        let packs = compactPacks
        return group(L("本机翻译语言包")) {
            VStack(alignment: .leading, spacing: 0) {
                Text(L("英语与越南语都要下载；未下载时点右侧。听对方用“自动识别”，混合会议才能双向出字幕。"))
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
                ForEach(Array(packs.enumerated()), id: \.element.id) { i, pack in
                    let status = packStatus[pack.id] ?? .unavailable
                    let last = i == packs.count - 1
                    SettingsRow(title: pack.title, detail: packDetail(status), divider: !last) {
                        packBadge(pack.to, status, from: pack.from)
                    }
                }
            }
        }
    }

    private func packDetail(_ status: TranslationPackStatus) -> String? {
        switch status {
        case .needsDownload: return L("点右侧下载，系统会弹出提示")
        case .unsupported: return L("这台 Mac 的翻译不支持此语言对")
        case .unavailable: return L("需要支持 Apple 翻译的系统版本；也可打开系统设置手动下载")
        case .installed: return nil
        }
    }

    @ViewBuilder
    private func packBadge(_ code: String, _ status: TranslationPackStatus, from: String = TranslationPacks.probeSourceCode) -> some View {
        let busyKey = "\(from)->\(code)"
        switch status {
        case .installed:
            Text(TranslationPacks.label(status))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ok)
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(Palette.okPale))
        case .needsDownload:
            Button {
                requestDownload(code, from: from)
            } label: {
                Text(downloadBusy == busyKey ? L("下载中…") : L("需要下载"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(Capsule().fill(Palette.accent))
            }
            .buttonStyle(.plain)
            .disabled(downloadBusy != nil)
        case .unsupported:
            Text(TranslationPacks.label(status))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.secondary)
        case .unavailable:
            Button {
                TranslationPacks.openSystemTranslationSettings()
            } label: {
                Text(L("打开系统设置"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(Capsule().fill(Palette.fill))
            }
            .buttonStyle(.plain)
        }
    }

    private func requestDownload(_ code: String, from: String = TranslationPacks.probeSourceCode) {
        #if canImport(Translation)
        if #available(macOS 26, *) {
            downloadBusy = "\(from)->\(code)"
            downloadSource = TranslationPacks.appleCode(from)
            downloadTarget = TranslationPacks.appleCode(code)
            downloadToken += 1
            return
        }
        #endif
        downloadBusy = nil
        TranslationPacks.openSystemTranslationSettings()
    }

    private func refreshPackStatus() async {
        var next: [String: TranslationPackStatus] = [:]
        if DevBuild.isNoo {
            for pack in compactPacks {
                next[pack.id] = await TranslationPacks.status(from: pack.from, to: pack.to)
            }
        } else {
            for lang in targetLanguages {
                next[lang.code] = await TranslationPacks.status(forTarget: lang.code)
            }
        }
        packStatus = next
    }

    // MARK: The route

    private var route: some View {
        VStack(alignment: .leading, spacing: 10) {
            if uiIsChinese {
                HStack(spacing: 8) {
                    heardRoute
                    Text("·").foregroundStyle(Color(white: 0.55))
                    notesRoute
                }
            } else {
                HStack(spacing: 8) { heardRoute }
                HStack(spacing: 8) { label(""); notesRoute }
            }
            HStack(spacing: 8) {
                label(L("你说"))
                chip(settings.speakFromLang.name, accent: false)
                arrow
                Text("对方听到").font(.system(size: 13)).foregroundStyle(.white)
                chip(targetName(model.speak.targetCode), accent: false)
                if !settings.speakEnabled {
                    Text("（同声传译未开）").font(.system(size: 12)).foregroundStyle(Color(white: 0.62))
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.ink))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var heardRoute: some View {
        label(L("对方说"))
        chip(heardNow, accent: false)
        arrow
        Text("字幕").font(.system(size: 13)).foregroundStyle(.white)
        chip(settings.subtitles == "original" ? L("原文") : targetName(model.listen.resolvedTarget), accent: true)
    }

    @ViewBuilder private var notesRoute: some View {
        Text("纪要").font(.system(size: 13)).foregroundStyle(.white)
        chip(notesNow, accent: true)
    }

    private func label(_ t: String) -> some View {
        Text(t).font(.system(size: 13)).foregroundStyle(Color(white: 0.72)).frame(width: uiIsChinese ? 46 : 64, alignment: .leading)
    }

    private func chip(_ t: String, accent: Bool) -> some View {
        Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 24)
            .background(Capsule().fill(accent ? Palette.accent : Color.white.opacity(0.14)))
    }

    private var arrow: some View {
        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.accent)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary).padding(.leading, 4)
            SettingsCard { content() }
        }
    }

    // MARK: Words

    private var heardValue: String {
        if case .fixed(let l) = settings.sourceMode { return l.name }
        return L("自动识别")
    }

    private var heardNow: String {
        if case .fixed(let l) = settings.sourceMode { return l.name }
        return model.listen.activeLang?.name ?? L("自动识别")
    }

    private var heardDetail: String {
        if case .fixed = settings.sourceMode { return L("只按这种语言识别") }
        let fallback = Recognition.cloudOnly ? L("说话后自动听出是哪种语言") : L("从已安装的语音模型里挑最有把握的")
        return model.listen.activeLang.map { L("现在听出是 \($0.name)") } ?? fallback
    }

    private var targetDetail: String {
        if settings.target != "system" { return L("对方说的就是这种语言时不翻译") }
        if DevBuild.isNoo { return L("英语译成越南语，越南语译成英语") }
        return L("对方说的正是系统语言时，翻成系统里的另一种")
    }

    private var sourceTitle: String {
        model.listen.activeLang.map { L("会议原文 · \($0.name)") } ?? L("会议原文")
    }

    private var notesNow: String {
        if settings.notesLanguage == "source" { return model.listen.activeLang?.name ?? L("会议原文") }
        return targetName(settings.myLanguage)
    }
}

private struct TranslationDownloadModifier: ViewModifier {
    var source: String
    var target: String
    var token: Int
    var onDone: () async -> Void

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(macOS 26, *) {
            content.background {
                PackDownloadHost(source: source, target: target, token: token, onDone: onDone)
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if canImport(Translation)
@available(macOS 26, *)
private struct PackDownloadHost: View {
    var source: String
    var target: String
    var token: Int
    var onDone: () async -> Void
    @State private var configuration: TranslationSession.Configuration?

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .translationTask(configuration) { session in
                do {
                    try await session.prepareTranslation()
                } catch {
                    debugLog("translation pack download: \(error)")
                    await MainActor.run { TranslationPacks.openSystemTranslationSettings() }
                }
                await onDone()
            }
            .onChange(of: token) { _, value in
                guard value > 0, !source.isEmpty, !target.isEmpty else { return }
                if configuration != nil {
                    configuration?.invalidate()
                }
                configuration = TranslationSession.Configuration(
                    source: Locale.Language(identifier: source),
                    target: Locale.Language(identifier: target)
                )
            }
    }
}
#endif

