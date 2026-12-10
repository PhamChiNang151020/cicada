import SwiftUI

struct LanguageBadge: View {
    let code: String

    var body: some View {
        HStack(spacing: 4) {
            Text(languageFlag(code)).font(.system(size: 10))
            Text(languageBadgeName(code))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.tertiary)
                .tracking(0.4)
        }
    }
}

enum ChatPairChrome {
    static func fill(pairIndex: Int, scheme: ColorScheme) -> Color {
        let odd = pairIndex % 2 == 1
        switch scheme {
        case .dark:
            return Color.white.opacity(odd ? 0.10 : 0.055)
        default:
            return Color.black.opacity(odd ? 0.045 : 0.022)
        }
    }

    static func border(live: Bool, scheme: ColorScheme) -> Color {
        switch scheme {
        case .dark:
            return live ? Color.white.opacity(0.38) : Color.white.opacity(0.14)
        default:
            return live ? Palette.ink.opacity(0.22) : Palette.ink.opacity(0.08)
        }
    }

    static func borderWidth(live: Bool) -> CGFloat { live ? 1.5 : 1 }
}

private struct ChatPairIndexKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var chatPairIndex: Int {
        get { self[ChatPairIndexKey.self] }
        set { self[ChatPairIndexKey.self] = newValue }
    }
}

struct ChatBubble: View {
    enum Side { case source, translation }

    let text: AttributedString
    var side: Side = .source
    var compact = false
    var live = false

    var body: some View {
        Text(text)
            .font(.system(size: compact ? 13 : 14))
            .foregroundStyle(side == .source ? Palette.ink : Palette.chatDstInk)
            .lineSpacing(2)
            .textSelection(.enabled)
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.vertical, compact ? 7 : 9)
            .background(
                RoundedRectangle(cornerRadius: compact ? 12 : 14, style: .continuous)
                    .fill(side == .source ? Color.white : Palette.chatDst)
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 12 : 14, style: .continuous)
                    .stroke(side == .source ? Palette.line : Palette.chatDst.opacity(0.9), lineWidth: 1)
            )
            .opacity(live ? 0.92 : 1)
    }
}

struct ChatBubbleColumn: View {
    let src: AttributedString
    var dst: AttributedString?
    var srcLang: String
    var dstLang: String
    var showSource = true
    var showTranslation = true
    var compact = false
    var live = false
    var liveAccessory: AnyView?
    var pairIndex = 0

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let radius: CGFloat = compact ? 14 : 16
        VStack(alignment: .leading, spacing: compact ? 8 : 10) {
            if showSource, !src.characters.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        LanguageBadge(code: srcLang)
                        HStack(alignment: .lastTextBaseline, spacing: 0) {
                            ChatBubble(text: src, side: .source, compact: compact, live: live)
                            if let liveAccessory { liveAccessory }
                        }
                    }
                    Spacer(minLength: compact ? 28 : 48)
                }
            }
            if showTranslation, let dst, !dst.characters.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    Spacer(minLength: compact ? 28 : 48)
                    VStack(alignment: .trailing, spacing: 4) {
                        LanguageBadge(code: dstLang)
                        ChatBubble(text: dst, side: .translation, compact: compact, live: live)
                    }
                }
            }
        }
        .padding(.horizontal, compact ? 8 : 10)
        .padding(.vertical, compact ? 8 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(ChatPairChrome.fill(pairIndex: pairIndex, scheme: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(ChatPairChrome.border(live: live, scheme: colorScheme),
                        lineWidth: ChatPairChrome.borderWidth(live: live))
        )
    }
}
