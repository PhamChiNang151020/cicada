import AppKit

@MainActor
final class OverlayController {
    struct Speaking {
        var phase: SpeakEngine.Phase
        var source: String
        var translation: String
    }

    private let panel: OverlayPanel
    private let view: OverlayView
    private var hoverTimer: Timer?
    private var speakClearWork: DispatchWorkItem?

    var mode: () -> (auto: Bool, hideAfter: Double) = { (true, 4) }
    var onCollapsed: (() -> Void)?
    var onMic: (() -> Void)?
    func setMic(_ on: Bool) {
        guard view.micOn != on else { return }
        view.micOn = on
        view.needsDisplay = true
    }
    enum Pointer: Equatable {
        case away
        case passing
        case editing
    }

    enum Visibility: Equatable {
        case hidden
        case open(Pointer)
        case tucked
        case peeking
        case manuallyHidden
    }

    private(set) var visibility = Visibility.hidden
    var isShown: Bool { visibility != .hidden }
    var expanded: Bool {
        switch visibility {
        case .open, .peeking, .manuallyHidden: true
        case .hidden, .tucked: false
        }
    }
    var manualHidden: Bool { visibility == .manuallyHidden }
    var dimmed: Bool { visibility == .open(.passing) }
    private var peeking: Bool { visibility == .peeking }
    private var lastContentAt = Date()
    private static let pollInterval = 0.05

    private var width: CGFloat = 520
    private var height: CGFloat = 180
    private var fontSize: CGFloat = 18
    private var origin = NSPoint.zero
    private var screenKey = ""

    static let margin: CGFloat = 14
    static let defaultWidth: CGFloat = 520
    static let defaultHeight: CGFloat = 180
    static let defaultFont: CGFloat = 18
    static let minWidth: CGFloat = 320
    static let minHeight: CGFloat = 110
    static let maxFont: CGFloat = 36

    init() {
        view = OverlayView(frame: NSRect(x: 0, y: 0, width: 520, height: 180))
        panel = OverlayPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.contentView = view
        view.controller = self
    }

    // MARK: Content

    struct Bubble: Equatable {
        enum Side: Equatable { case source, translation }
        var id: String
        var text: String
        var lang: String
        var side: Side
        var pairID: String
        var live: Bool = false
    }

    func setSubtitle(source: String, translation: String) {
        let changed = source != view.source || translation != view.translation || view.chat
        view.chat = false
        view.bubbles = []
        view.scrollOffset = 0
        view.stickToBottom = true
        view.source = source
        view.translation = translation
        let lines = view.neededLines(barWidth: width)
        if lines != view.transLines, view.dragMode == nil {
            view.transLines = lines
            layout()
        }
        view.needsDisplay = true
        if changed && !(source.isEmpty && translation.isEmpty) {
            lastContentAt = Date()
            expand()
        }
    }

    func setChat(_ bubbles: [Bubble]) {
        let changed = bubbles != view.bubbles || !view.chat
        view.chat = true
        view.bubbles = bubbles
        view.source = ""
        view.translation = ""
        view.isStatus = false
        if view.stickToBottom { view.scrollOffset = 0 }
        if view.dragMode == nil { layout() }
        view.needsDisplay = true
        if changed && !bubbles.isEmpty {
            lastContentAt = Date()
            expand()
        }
    }

    func setStatus(_ text: String) {
        guard (view.chat ? view.bubbles.isEmpty : view.source.isEmpty && view.translation.isEmpty) || view.isStatus else { return }
        view.chat = false
        view.bubbles = []
        view.source = ""
        view.translation = text
        view.isStatus = true
        view.needsDisplay = true
    }

    func clearStatus() {
        if view.isStatus {
            view.translation = ""
            view.isStatus = false
            view.needsDisplay = true
        }
    }

    func notice(_ text: String) {
        setStatus(text)
        guard view.isStatus else { return }
        lastContentAt = Date()
        expand()
    }

    func setAlert(_ text: String?) {
        guard text != view.alert else { return }
        view.alert = text
        if text != nil {
            lastContentAt = Date()
            expand()
        }
        layout()
    }

    func setSpeaking(_ s: Speaking?) {
        speakClearWork?.cancel()
        if s != nil {
            lastContentAt = Date()
            expand()
        }
        if let s, s.phase == .idle {
            view.speaking = s
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.view.speaking = nil
                    self?.layout()
                }
            }
            speakClearWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
        } else {
            view.speaking = s
        }
        layout()
    }

    // MARK: Show / hide

    func show() {
        restore()
        setExpanded(!mode().auto, animated: false)
        layout()
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        hoverTimer?.invalidate()
        let t = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollHover() }
        }
        hoverTimer = t
        RunLoop.main.add(t, forMode: .common)
    }

    func hide() {
        visibility = .hidden
        hoverTimer?.invalidate()
        hoverTimer = nil
        setHover(false)
        panel.orderOut(nil)
    }

    // MARK: Expand / collapse

    private func expand() {
        guard isShown, !manualHidden, !expanded else { return }
        setExpanded(true, animated: true)
    }

    private func setExpanded(_ on: Bool, animated: Bool) {
        if !on {
            onCollapsed?()
            setHover(false)
        }
        visibility = on ? .open(.away) : .tucked
        guard animated else {
            view.collapsed = !on
            view.needsDisplay = true
            panel.alphaValue = 1
            return
        }
        if on {
            view.collapsed = false
            view.needsDisplay = true
            panel.alphaValue = 0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                panel.animator().alphaValue = 1
            }
        } else {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.35
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.visibility == .tucked else { return }
                    self.view.collapsed = true
                    self.view.needsDisplay = true
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.2
                        self.panel.animator().alphaValue = 1
                    }
                }
            })
        }
    }

    func toggleManual() {
        guard isShown else { return }
        if manualHidden || !expanded {
            lastContentAt = Date()
            setExpanded(true, animated: true)
        } else {
            setHover(false)
            visibility = .manuallyHidden
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                panel.animator().alphaValue = 0
            }
        }
    }

    func reveal() {
        guard isShown else { show(); return }
        if manualHidden || !expanded { toggleManual() }
    }

    func modeChanged() {
        if !mode().auto { lastContentAt = Date(); expand() }
    }

    var stateDescription: String {
        "shown=\(isShown) expanded=\(expanded) manualHidden=\(manualHidden) dimmed=\(dimmed) editing=\(view.hover) " +
        "peek=\(peeking) alpha=\(String(format: "%.2f", panel.alphaValue)) clickThrough=\(panel.ignoresMouseEvents) " +
        "mouse=\(Int(NSEvent.mouseLocation.x)),\(Int(NSEvent.mouseLocation.y)) bar=\(barFrame.integral)"
    }

    // MARK: Geometry

    private var barHeight: CGFloat { height }

    private func layout() {
        view.fontSize = fontSize
        view.fixedHeight = height
        let m = Self.margin
        let frame = NSRect(x: origin.x - m, y: origin.y - m, width: width + 2 * m, height: height + 2 * m)
        panel.setFrame(frame, display: true)
        view.needsDisplay = true
    }

    private func currentScreen() -> NSScreen {
        let mid = NSPoint(x: origin.x + width / 2, y: origin.y + 10)
        return NSScreen.screens.first(where: { $0.frame.contains(mid) }) ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private static func key(for screen: NSScreen) -> String {
        let n = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
        return "overlay.\(n)"
    }

    private func defaults(on screen: NSScreen) {
        let v = screen.visibleFrame
        width = min(Self.defaultWidth, max(Self.minWidth, v.width - 200))
        height = min(Self.defaultHeight, max(Self.minHeight, v.height * 0.28))
        fontSize = Self.defaultFont
        origin = NSPoint(x: v.midX - width / 2, y: v.minY + 48)
    }

    private func restore() {
        let d = UserDefaults.standard
        let last = d.string(forKey: "overlay.lastScreen")
        let screen = NSScreen.screens.first(where: { Self.key(for: $0) == last })
            ?? NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main ?? NSScreen.screens[0]
        screenKey = Self.key(for: screen)
        if let a = d.array(forKey: screenKey) as? [Double], a.count >= 4 {
            let storedH = a.count >= 5 ? a[4] : Double(Self.defaultHeight)
            let rect = NSRect(x: a[0], y: a[1], width: a[2], height: storedH)
            if screen.frame.intersects(rect) {
                origin = NSPoint(x: a[0], y: a[1])
                width = a[2]
                fontSize = a[3]
                height = max(Self.minHeight, CGFloat(storedH))
                return
            }
        }
        defaults(on: screen)
    }

    private func save() {
        let screen = currentScreen()
        screenKey = Self.key(for: screen)
        UserDefaults.standard.set([Double(origin.x), Double(origin.y), Double(width), Double(fontSize), Double(height)],
                                  forKey: screenKey)
        UserDefaults.standard.set(screenKey, forKey: "overlay.lastScreen")
    }

    func resetPosition() {
        defaults(on: currentScreen())
        view.scrollOffset = 0
        view.stickToBottom = true
        layout()
        save()
    }

    func place(x: CGFloat, y: CGFloat, width w: CGFloat, fontSize fs: CGFloat, height h: CGFloat? = nil) {
        origin = NSPoint(x: x, y: y)
        width = w
        fontSize = fs
        if let h { height = max(Self.minHeight, h) }
        layout()
        save()
    }

    var barFrame: NSRect { NSRect(x: origin.x, y: origin.y, width: width, height: height) }
    var currentFontSize: CGFloat { fontSize }
    var currentHeight: CGFloat { height }

    // MARK: Hover

    private var pillFrame: NSRect {
        NSRect(x: origin.x + width / 2 - 34, y: origin.y - 4, width: 68, height: 30)
    }

    private func setDimmed(_ on: Bool) {
        guard dimmed != on, case .open = visibility else { return }
        visibility = .open(on ? .passing : .away)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = on ? 0.12 : 0.25
            panel.animator().alphaValue = on ? 0.15 : 1
        }
    }

    private func pollHover() {
        guard isShown, !manualHidden else { return }
        let mouse = NSEvent.mouseLocation
        let dragging = view.dragMode != nil
        let overHandle = !dragging && handleFrame.insetBy(dx: -6, dy: -6).contains(mouse)
        let overMic = !dragging && micFrame.insetBy(dx: -4, dy: -4).contains(mouse)
        let overGrip = !dragging && resizeFrame.insetBy(dx: -6, dy: -6).contains(mouse)
        let overBar = barFrame.insetBy(dx: -4, dy: -4).contains(mouse)
        let overChrome = overBar || overHandle || overMic || overGrip
        let wantsClicks = dragging || overChrome
        if panel.ignoresMouseEvents == wantsClicks {
            panel.ignoresMouseEvents = !wantsClicks
        }
        guard !dragging else { return }

        if !expanded {
            if pillFrame.contains(mouse) {
                setExpanded(true, animated: true)
                visibility = .peeking
            }
            return
        }

        if overChrome {
            setDimmed(false)
            setHover(true)
        } else {
            setDimmed(false)
            setHover(false)
        }

        if peeking {
            if !overChrome && !pillFrame.contains(mouse) {
                if mode().auto { setExpanded(false, animated: true) } else { visibility = .open(.away) }
            }
            return
        }

        let m = mode()
        if m.auto, visibility == .open(.away), view.speaking == nil,
           Date().timeIntervalSince(lastContentAt) > m.hideAfter {
            setExpanded(false, animated: true)
        }
    }

    private func setHover(_ on: Bool) {
        if case .open = visibility { visibility = .open(on ? .editing : .away) }
        view.hover = on
        view.needsDisplay = true
    }

    private var handleFrame: NSRect {
        let local = view.dragHandleRect
        return NSRect(x: origin.x - Self.margin + local.minX,
                      y: origin.y - Self.margin + local.minY,
                      width: local.width, height: local.height)
    }

    private var micFrame: NSRect {
        let local = view.micRect
        return NSRect(x: origin.x - Self.margin + local.minX,
                      y: origin.y - Self.margin + local.minY,
                      width: local.width, height: local.height)
    }

    private var resizeFrame: NSRect {
        let local = view.gripRect
        return NSRect(x: origin.x - Self.margin + local.minX,
                      y: origin.y - Self.margin + local.minY,
                      width: local.width, height: local.height)
    }

    // MARK: Dragging (called by the view)

    private var dragStartMouse = NSPoint.zero
    private var dragStartOrigin = NSPoint.zero
    private var dragStartWidth: CGFloat = 0
    private var dragStartHeight: CGFloat = 0
    private var snapped = false

    func beginDrag() {
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = origin
        dragStartWidth = width
        dragStartHeight = height
        snapped = false
    }

    func drag(resize: Bool) {
        let p = NSEvent.mouseLocation
        let dx = p.x - dragStartMouse.x
        let dy = p.y - dragStartMouse.y
        let screen = currentScreen()
        let sf = screen.visibleFrame
        if resize {
            let maxW = min(1400, sf.width - 16)
            let maxH = min(900, sf.height - 32)
            width = max(Self.minWidth, min(maxW, dragStartWidth + dx))
            let top = dragStartOrigin.y + dragStartHeight
            height = max(Self.minHeight, min(maxH, dragStartHeight - dy))
            origin = NSPoint(x: dragStartOrigin.x, y: top - height)
        } else {
            var x = dragStartOrigin.x + dx
            let y = dragStartOrigin.y + dy
            let centre = screen.visibleFrame.midX
            if abs(x + width / 2 - centre) < 18 {
                x = centre - width / 2
                if !snapped { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                snapped = true
            } else {
                snapped = false
            }
            origin = NSPoint(x: x, y: y)
        }
        let all = NSScreen.screens.reduce(NSRect.null) { $0.union($1.frame) }
        origin.x = max(all.minX + 4 - width + 120, min(all.maxX - 120, origin.x))
        origin.y = max(all.minY + 4, min(all.maxY - barHeight - 4, origin.y))
        view.snapped = snapped && !resize
        layout()
    }

    func endDrag() {
        view.snapped = false
        save()
        view.needsDisplay = true
    }
}

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class OverlayView: NSView {
    weak var controller: OverlayController?
    var source = ""
    var translation = ""
    var isStatus = false
    var chat = false
    var bubbles: [OverlayController.Bubble] = []
    var speaking: OverlayController.Speaking?
    var alert: String?
    var fontSize: CGFloat = 28
    var fixedHeight: CGFloat = 180
    var hover = false
    var snapped = false
    var collapsed = false
    var transLines = 1
    var dragMode: Bool?
    var micOn = false
    var scrollOffset: CGFloat = 0
    var stickToBottom = true

    private let orange = NSColor(srgbRed: 1.0, green: 0.71, blue: 0.62, alpha: 1)
    private let accent = NSColor(srgbRed: 0.91, green: 0.33, blue: 0.17, alpha: 1)
    private let chatSrcFill = NSColor.white
    private let chatDstFill = NSColor(srgbRed: 0.88, green: 0.90, blue: 0.98, alpha: 1)
    private let chatSrcInk = NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1)
    private let chatDstInk = NSColor(srgbRed: 0.22, green: 0.26, blue: 0.42, alpha: 1)
    private let chatLabel = NSColor(srgbRed: 0.75, green: 0.78, blue: 0.84, alpha: 1)

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Metrics

    private func k(_ fs: CGFloat) -> CGFloat { fs / 18 }
    private func srcFont(_ fs: CGFloat) -> NSFont { .systemFont(ofSize: max(11, fs * 0.55), weight: .medium) }
    private func transFont(_ fs: CGFloat) -> NSFont { .systemFont(ofSize: fs, weight: .semibold) }
    private func speakFont(_ fs: CGFloat) -> NSFont { .systemFont(ofSize: max(12, fs * 0.78), weight: .semibold) }
    private func alertFont(_ fs: CGFloat) -> NSFont { .systemFont(ofSize: max(10, fs * 0.5), weight: .semibold) }
    private func bubbleFont(_ fs: CGFloat) -> NSFont { .systemFont(ofSize: max(11, fs * 0.72), weight: .medium) }
    private func bubbleLabelFont(_ fs: CGFloat) -> NSFont { .systemFont(ofSize: max(8, fs * 0.42), weight: .semibold) }
    private func alertHeight(_ fs: CGFloat) -> CGFloat { ceil(line(alertFont(fs)) + 5 * k(fs)) }
    private func line(_ f: NSFont) -> CGFloat { ceil(f.ascender - f.descender + f.leading) * 1.14 }
    private var handleBand: CGFloat { 10 }

    func barHeight(fontSize fs: CGFloat, barWidth: CGFloat? = nil) -> CGFloat { fixedHeight }

    private struct ChatPair {
        var id: String
        var bubbles: [OverlayController.Bubble]
        var live: Bool { bubbles.contains(where: \.live) }
    }

    private func chatPairs() -> [ChatPair] {
        var pairs: [ChatPair] = []
        for b in bubbles {
            if var last = pairs.last, last.id == b.pairID {
                last.bubbles.append(b)
                pairs[pairs.count - 1] = last
            } else {
                pairs.append(ChatPair(id: b.pairID, bubbles: [b]))
            }
        }
        return pairs
    }

    private func chatStackHeight(fontSize fs: CGFloat, width: CGFloat) -> CGFloat {
        let pairs = chatPairs()
        guard !pairs.isEmpty else { return line(bubbleFont(fs)) }
        let pairGap = 8 * k(fs)
        let innerGap = 5 * k(fs)
        let pad = 6 * k(fs)
        var total: CGFloat = 0
        for (i, pair) in pairs.enumerated() {
            var h = pad * 2
            for (j, b) in pair.bubbles.enumerated() {
                h += bubbleHeight(b, fontSize: fs, width: width)
                if j + 1 < pair.bubbles.count { h += innerGap }
            }
            total += h
            if i + 1 < pairs.count { total += pairGap }
        }
        return total
    }

    private func bubbleHeight(_ b: OverlayController.Bubble, fontSize fs: CGFloat, width: CGFloat) -> CGFloat {
        let labelH = line(bubbleLabelFont(fs))
        let padY = 5 * k(fs)
        let pairPad = 6 * k(fs)
        let contentW = max(40, width - 2 * pairPad)
        let textW = max(36, contentW * 0.78 - 2 * 8 * k(fs))
        let attrs: [NSAttributedString.Key: Any] = [.font: bubbleFont(fs)]
        let textH = min(line(bubbleFont(fs)) * 2.5, height(of: b.text, attrs: attrs, width: textW))
        return labelH + 2 * k(fs) + textH + padY * 2
    }

    private var barRect: NSRect { bounds.insetBy(dx: OverlayController.margin, dy: OverlayController.margin) }

    var dragHandleRect: NSRect {
        let w: CGFloat = 58
        let h: CGFloat = 18
        return NSRect(x: barRect.midX - w / 2, y: barRect.maxY - 8, width: w, height: h)
    }

    var gripRect: NSRect {
        let s: CGFloat = 24
        return NSRect(x: barRect.maxX - s + 2, y: barRect.minY - 2, width: s, height: s)
    }

    var micRect: NSRect {
        let s: CGFloat = 22
        return NSRect(x: barRect.minX - 2, y: barRect.minY - 2, width: s + 6, height: s)
    }

    private var contentInner: NSRect {
        let fs = fontSize
        let pad = 8 * k(fs)
        return NSRect(x: barRect.minX + 14 * k(fs), y: barRect.minY + pad,
                      width: barRect.width - 28 * k(fs),
                      height: max(20, barRect.height - pad * 2 - handleBand))
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        if collapsed, let alert {
            let fs = fontSize
            let attrs: [NSAttributedString.Key: Any] = [.font: alertFont(fs), .foregroundColor: NSColor.white]
            let size = (alert as NSString).size(withAttributes: attrs)
            let h = alertHeight(fs)
            let w = min(barRect.width, ceil(size.width) + 2 * 12 * k(fs))
            let pill = NSRect(x: barRect.midX - w / 2, y: barRect.minY, width: w, height: h)
            accent.setFill()
            NSBezierPath(roundedRect: pill, xRadius: h / 2, yRadius: h / 2).fill()
            (alert as NSString).draw(at: NSPoint(x: pill.midX - size.width / 2, y: pill.midY - size.height / 2), withAttributes: attrs)
            return
        }
        if collapsed {
            let pill = NSRect(x: barRect.midX - 23, y: barRect.minY, width: 46, height: 18)
            NSColor(calibratedWhite: 0.05, alpha: 0.75).setFill()
            NSBezierPath(roundedRect: pill, xRadius: 9, yRadius: 9).fill()
            accent.setFill()
            NSBezierPath(ovalIn: NSRect(x: pill.minX + 12, y: pill.midY - 2.5, width: 5, height: 5)).fill()
            NSColor.white.withAlphaComponent(0.5).setFill()
            NSBezierPath(ovalIn: NSRect(x: pill.minX + 21, y: pill.midY - 1.5, width: 3, height: 3)).fill()
            NSBezierPath(ovalIn: NSRect(x: pill.minX + 28, y: pill.midY - 1.5, width: 3, height: 3)).fill()
            return
        }
        let bar = barRect
        let radius = 12 * k(fontSize)
        NSColor(calibratedWhite: 0.05, alpha: 0.92).setFill()
        NSBezierPath(roundedRect: bar, xRadius: radius, yRadius: radius).fill()

        if hover {
            let outline = NSBezierPath(roundedRect: bar.insetBy(dx: -3, dy: -3), xRadius: radius + 3, yRadius: radius + 3)
            outline.lineWidth = 1.5
            (snapped ? accent : NSColor.white.withAlphaComponent(0.5)).setStroke()
            outline.stroke()
        }

        let fs = fontSize
        let inner = contentInner
        drawDragHandle()

        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.lineBreakMode = .byWordWrapping

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bar.insetBy(dx: 1, dy: 1), xRadius: max(0, radius - 1), yRadius: max(0, radius - 1)).addClip()

        var y = inner.maxY
        func draw(_ text: String, font: NSFont, color: NSColor, maxLines: Int) {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: center]
            let maxH = line(font) * CGFloat(maxLines)
            let fitted = fitTail(text, attrs: attrs, width: inner.width, maxHeight: maxH + 1)
            let h = min(maxH, height(of: fitted, attrs: attrs, width: inner.width))
            let rect = NSRect(x: inner.minX, y: y - maxH, width: inner.width, height: h)
            (fitted as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)
            y -= maxH
        }

        if let alert {
            let font = alertFont(fs)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let size = (alert as NSString).size(withAttributes: attrs)
            let h = alertHeight(fs)
            let w = min(inner.width, ceil(size.width) + 2 * 10 * k(fs))
            let pill = NSRect(x: inner.midX - w / 2, y: y - h, width: w, height: h)
            accent.setFill()
            NSBezierPath(roundedRect: pill, xRadius: h / 2, yRadius: h / 2).fill()
            (alert as NSString).draw(at: NSPoint(x: pill.midX - size.width / 2, y: pill.midY - size.height / 2), withAttributes: attrs)
            y -= h + 6 * k(fs)
        }

        if chat, !isStatus {
            drawChat(in: inner, y: &y, fontSize: fs)
        } else {
            let srcText = isStatus ? "" : source
            draw(srcText, font: srcFont(fs), color: NSColor.white.withAlphaComponent(0.62), maxLines: 1)
            y -= 4 * k(fs)
            draw(translation, font: transFont(fs),
                 color: isStatus ? NSColor.white.withAlphaComponent(0.7) : .white, maxLines: transLines)
        }

        if let s = speaking {
            y -= 8 * k(fs)
            let label: String
            switch s.phase {
            case .listening: label = L("同传 · 你在说…  ") + s.source
            case .translating: label = L("同传 · 翻译中…  ") + s.source
            case .speaking, .idle: label = s.source.isEmpty ? L("同传") : L("同传 · 你：") + s.source
            }
            draw(label, font: srcFont(fs), color: orange.withAlphaComponent(0.8), maxLines: 1)
            draw(s.translation, font: speakFont(fs), color: orange, maxLines: 2)
        }
        NSGraphicsContext.restoreGraphicsState()

        drawResizeGrip()
        if hover { drawMicButton() }
    }

    private func drawDragHandle() {
        let h = dragHandleRect
        let shadow = NSBezierPath(roundedRect: h.offsetBy(dx: 0, dy: -1), xRadius: h.height / 2, yRadius: h.height / 2)
        NSColor.black.withAlphaComponent(0.28).setFill()
        shadow.fill()
        let fill = snapped ? accent.withAlphaComponent(0.98)
            : (hover || dragMode == false ? NSColor(calibratedWhite: 0.98, alpha: 1)
               : NSColor(calibratedWhite: 0.94, alpha: 0.95))
        fill.setFill()
        NSBezierPath(roundedRect: h, xRadius: h.height / 2, yRadius: h.height / 2).fill()
        accent.withAlphaComponent(hover || dragMode == false ? 0.9 : 0.55).setStroke()
        let outline = NSBezierPath(roundedRect: h.insetBy(dx: 0.5, dy: 0.5), xRadius: h.height / 2, yRadius: h.height / 2)
        outline.lineWidth = 1.2
        outline.stroke()
        let ink = NSColor(calibratedWhite: 0.12, alpha: 0.75)
        ink.setFill()
        let barW: CGFloat = 14
        let barH: CGFloat = 2.4
        let gap: CGFloat = 3.2
        let cx = h.midX
        let cy = h.midY
        for i in -1...1 {
            let r = NSRect(x: cx - barW / 2, y: cy + CGFloat(i) * gap - barH / 2, width: barW, height: barH)
            NSBezierPath(roundedRect: r, xRadius: 1.2, yRadius: 1.2).fill()
        }
    }

    private func drawResizeGrip() {
        let g = gripRect
        NSColor(calibratedWhite: 0.96, alpha: hover || dragMode == true ? 1 : 0.88).setFill()
        NSBezierPath(roundedRect: g, xRadius: 8, yRadius: 8).fill()
        accent.withAlphaComponent(0.55).setStroke()
        let outline = NSBezierPath(roundedRect: g.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        outline.lineWidth = 1
        outline.stroke()
        let p = NSBezierPath()
        p.lineWidth = 2
        p.lineCapStyle = .round
        p.move(to: NSPoint(x: g.minX + 7, y: g.minY + 7)); p.line(to: NSPoint(x: g.maxX - 6, y: g.maxY - 6))
        p.move(to: NSPoint(x: g.midX + 1, y: g.minY + 7)); p.line(to: NSPoint(x: g.maxX - 6, y: g.midY - 1))
        p.move(to: NSPoint(x: g.minX + 7, y: g.midY + 1)); p.line(to: NSPoint(x: g.midX - 1, y: g.maxY - 6))
        NSColor(calibratedWhite: 0.08, alpha: 1).setStroke()
        p.stroke()
    }

    private func drawMicButton() {
        let m = micRect
        (micOn ? NSColor(srgbRed: 0.99, green: 0.93, blue: 0.906, alpha: 1) : NSColor(calibratedWhite: 0.94, alpha: 1)).setFill()
        NSBezierPath(roundedRect: m, xRadius: 7, yRadius: 7).fill()
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            .applying(.init(paletteColors: [micOn ? accent : NSColor(calibratedWhite: 0.08, alpha: 1)]))
        if let icon = NSImage(systemSymbolName: micOn ? "mic.fill" : "mic", accessibilityDescription: micOn ? L("关闭麦克风") : L("打开麦克风"))?
            .withSymbolConfiguration(config) {
            icon.draw(in: NSRect(x: m.midX - icon.size.width / 2, y: m.midY - icon.size.height / 2,
                                 width: icon.size.width, height: icon.size.height))
        }
    }

    func neededLines(barWidth: CGFloat) -> Int {
        let fs = fontSize
        let attrs: [NSAttributedString.Key: Any] = [.font: transFont(fs)]
        let w = barWidth - 2 * 14 * k(fs)
        return height(of: translation, attrs: attrs, width: w) > line(transFont(fs)) * 1.3 ? 2 : 1
    }

    private func drawChat(in inner: NSRect, y: inout CGFloat, fontSize fs: CGFloat) {
        let pairGap = 8 * k(fs)
        let innerGap = 5 * k(fs)
        let pairPad = 6 * k(fs)
        let maxBubbleW = max(40, inner.width - 2 * pairPad) * 0.78
        let labelFont = bubbleLabelFont(fs)
        let textFont = bubbleFont(fs)
        let padX = 8 * k(fs)
        let padY = 5 * k(fs)
        let radius = 10 * k(fs)
        let pairRadius = 12 * k(fs)
        let pairs = chatPairs()
        let stackH = chatStackHeight(fontSize: fs, width: inner.width)
        let maxScroll = max(0, stackH - inner.height)
        if stickToBottom { scrollOffset = 0 }
        else { scrollOffset = min(maxScroll, max(0, scrollOffset)) }

        var yBottom = inner.minY - scrollOffset
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: inner).addClip()

        for (pairIndex, pair) in pairs.enumerated().reversed() {
            var blockHeights: [CGFloat] = []
            blockHeights.reserveCapacity(pair.bubbles.count)
            for b in pair.bubbles {
                blockHeights.append(bubbleHeight(b, fontSize: fs, width: inner.width))
            }
            let contentH = blockHeights.reduce(0, +) + CGFloat(max(0, pair.bubbles.count - 1)) * innerGap
            let containerH = contentH + 2 * pairPad
            let containerRect = NSRect(x: inner.minX, y: yBottom, width: inner.width, height: containerH)
            let visible = containerRect.maxY >= inner.minY - 2 && containerRect.minY <= inner.maxY + 2
            if visible {
                let odd = pairIndex % 2 == 1
                NSColor.white.withAlphaComponent(odd ? 0.10 : 0.055).setFill()
                NSBezierPath(roundedRect: containerRect, xRadius: pairRadius, yRadius: pairRadius).fill()
                let border = NSBezierPath(roundedRect: containerRect.insetBy(dx: 0.5, dy: 0.5),
                                          xRadius: pairRadius, yRadius: pairRadius)
                border.lineWidth = pair.live ? 1.5 : 1
                NSColor.white.withAlphaComponent(pair.live ? 0.38 : 0.14).setStroke()
                border.stroke()
            }

            var bubbleBottom = yBottom + pairPad
            for (bi, b) in pair.bubbles.enumerated().reversed() {
                let blockH = blockHeights[bi]
                let label = "\(languageFlag(b.lang))  \(languageBadgeName(b.lang))"
                let labelAttrs: [NSAttributedString.Key: Any] = [
                    .font: labelFont,
                    .foregroundColor: chatLabel,
                ]
                let labelSize = (label as NSString).size(withAttributes: labelAttrs)
                let textAttrs: [NSAttributedString.Key: Any] = [
                    .font: textFont,
                    .foregroundColor: b.side == .source ? chatSrcInk : chatDstInk,
                ]
                let textW = max(36, maxBubbleW - 2 * padX)
                let rawH = height(of: b.text, attrs: textAttrs, width: textW)
                let maxTextH = line(textFont) * 2.5
                let textH = min(maxTextH, rawH)
                let fitted = fitTail(b.text, attrs: textAttrs, width: textW, maxHeight: textH + 1)
                let fittedSize = (fitted as NSString).boundingRect(
                    with: NSSize(width: textW, height: textH + 1),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: textAttrs
                ).size
                let bubbleW = min(maxBubbleW, max(ceil(fittedSize.width) + 2 * padX, 40))
                let bubbleH = ceil(fittedSize.height) + 2 * padY
                let left = b.side == .source
                let contentLeft = inner.minX + pairPad
                let contentRight = inner.maxX - pairPad
                let bubbleX = left ? contentLeft : contentRight - bubbleW
                let labelX = left ? bubbleX : bubbleX + bubbleW - labelSize.width
                let top = bubbleBottom + blockH
                if visible {
                    (label as NSString).draw(at: NSPoint(x: labelX, y: top - labelSize.height), withAttributes: labelAttrs)
                    let bubbleRect = NSRect(x: bubbleX, y: bubbleBottom, width: bubbleW, height: bubbleH)
                    (b.side == .source ? chatSrcFill : chatDstFill).withAlphaComponent(b.live ? 0.92 : 1).setFill()
                    NSBezierPath(roundedRect: bubbleRect, xRadius: radius, yRadius: radius).fill()
                    let textRect = bubbleRect.insetBy(dx: padX, dy: padY)
                    (fitted as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: textAttrs)
                }
                bubbleBottom = top + innerGap
            }
            yBottom = containerRect.maxY + pairGap
        }
        NSGraphicsContext.restoreGraphicsState()
        y = inner.minY
        if maxScroll > 1 {
            drawScrollThumb(in: inner, content: stackH)
        }
    }

    private func drawScrollThumb(in inner: NSRect, content: CGFloat) {
        let trackH = inner.height
        guard content > trackH else { return }
        let thumbH = max(18, trackH * trackH / content)
        let maxScroll = content - trackH
        let t = maxScroll > 0 ? scrollOffset / maxScroll : 0
        let thumbY = inner.minY + (trackH - thumbH) * (1 - t)
        let thumb = NSRect(x: inner.maxX + 4, y: thumbY, width: 3, height: thumbH)
        NSColor.white.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: thumb, xRadius: 1.5, yRadius: 1.5).fill()
    }

    private func height(of s: String, attrs: [NSAttributedString.Key: Any], width: CGFloat) -> CGFloat {
        ceil((s as NSString).boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude),
                                          options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs).height)
    }

    private func fitTail(_ text: String, attrs: [NSAttributedString.Key: Any], width: CGFloat, maxHeight: CGFloat) -> String {
        if text.isEmpty || height(of: text, attrs: attrs, width: width) <= maxHeight { return text }
        let chars = Array(text)
        var lo = 0, hi = chars.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if height(of: "…" + String(chars[mid...]), attrs: attrs, width: width) <= maxHeight { hi = mid } else { lo = mid + 1 }
        }
        return "…" + String(chars[min(lo, chars.count)...])
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, dragHandleRect.insetBy(dx: -8, dy: -8).contains(convert(event.locationInWindow, from: nil)) {
            controller?.resetPosition()
            return
        }
        let p = convert(event.locationInWindow, from: nil)
        if micRect.insetBy(dx: -4, dy: -4).contains(p) {
            controller?.onMic?()
            return
        }
        if gripRect.insetBy(dx: -6, dy: -6).contains(p) {
            dragMode = true
            controller?.beginDrag()
            NSCursor.crosshair.push()
            return
        }
        if dragHandleRect.insetBy(dx: -8, dy: -6).contains(p) {
            dragMode = false
            controller?.beginDrag()
            NSCursor.closedHand.push()
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let mode = dragMode else { return }
        controller?.drag(resize: mode)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragMode != nil else { return }
        dragMode = nil
        NSCursor.pop()
        controller?.endDrag()
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        guard chat, !bubbles.isEmpty else { return }
        let fs = fontSize
        let inner = contentInner
        let stackH = chatStackHeight(fontSize: fs, width: inner.width)
        let maxScroll = max(0, stackH - inner.height)
        guard maxScroll > 0 else {
            stickToBottom = true
            scrollOffset = 0
            return
        }
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12
        scrollOffset = min(maxScroll, max(0, scrollOffset + delta))
        stickToBottom = scrollOffset <= 2
        if stickToBottom { scrollOffset = 0 }
        needsDisplay = true
    }

    override func resetCursorRects() {
        addCursorRect(dragHandleRect.insetBy(dx: -6, dy: -4), cursor: .openHand)
        addCursorRect(gripRect.insetBy(dx: -4, dy: -4), cursor: .crosshair)
        if hover {
            addCursorRect(micRect, cursor: .pointingHand)
        }
    }
}
