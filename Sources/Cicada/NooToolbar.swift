import AppKit
import SwiftUI

@MainActor
final class NooToolbarController {
    private var panel: NSPanel?
    private let model: AppModel

    init(model: AppModel) { self.model = model }

    func show() {
        if panel == nil {
            let w = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 56),
                styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
                backing: .buffered, defer: false
            )
            w.title = appDisplayName
            w.isFloatingPanel = true
            w.level = .floating
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.hidesOnDeactivate = false
            w.isReleasedWhenClosed = false
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.standardWindowButton(.miniaturizeButton)?.isHidden = true
            w.standardWindowButton(.zoomButton)?.isHidden = true
            w.contentView = NSHostingView(rootView: NooToolbarView(model: model, settings: model.settings))
            w.setFrameAutosaveName("NooListenToolbar")
            if w.frame.origin == .zero, let screen = NSScreen.main {
                let f = screen.visibleFrame
                w.setFrameOrigin(NSPoint(x: f.midX - 260, y: f.maxY - 80))
            }
            panel = w
        }
        panel?.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }
}

struct NooToolbarView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.setRunning(!model.running)
            } label: {
                HStack(spacing: 6) {
                    Circle().fill(model.running ? Palette.accent : Palette.ok).frame(width: 8, height: 8)
                    Text(model.running ? L("结束") : L("开始听"))
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).frame(height: 30)
                .background(Capsule().fill(Palette.ink))
            }
            .buttonStyle(.plain)

            Menu {
                ForEach(sourceLanguages, id: \.locale) { lang in
                    Button(lang.name) { model.sourceSelection = lang.locale }
                }
                Divider()
                Button(L("自动识别")) { model.sourceSelection = "auto" }
            } label: {
                Label(sourceLabel, systemImage: "waveform")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(Capsule().fill(Palette.fill))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                Button(L("跟随系统")) { model.targetSelection = "system" }
                ForEach(targetLanguages, id: \.code) { lang in
                    Button(lang.name) { model.targetSelection = lang.code }
                }
            } label: {
                Label(targetLabel, systemImage: "globe")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(Capsule().fill(Palette.fill))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer(minLength: 4)

            toolButton("doc.text", L("会议记录")) { model.openMainWindow?() }
            toolButton("note.text", L("实时纪要")) {
                model.notesShown ? model.hideNotesWindow() : model.openNotesWindow()
            }
            toolButton("gearshape", L("设置")) { model.openSettings() }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
    }

    private var sourceLabel: String {
        if case .fixed(let l) = settings.sourceMode { return l.name }
        return model.listen.activeLang?.name ?? L("自动")
    }

    private var targetLabel: String {
        settings.target == "system" ? targetName(model.listen.resolvedTarget) : targetName(settings.target)
    }

    private func toolButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.secondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Palette.fill))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
