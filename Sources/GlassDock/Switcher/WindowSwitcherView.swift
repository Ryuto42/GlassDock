import AppKit
import SwiftUI

private let moveTiming = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)

private func withoutAnimation(_ changes: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    changes()
    CATransaction.commit()
}

private func animate(_ duration: CFTimeInterval, _ changes: () -> Void) {
    CATransaction.begin()
    CATransaction.setAnimationDuration(duration)
    CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
    changes()
    CATransaction.commit()
}

private extension CALayer {
    // 少し遅れて表示する（カードが動き終わる頃にアイコンや名前を出す）
    func fade(to value: Float, duration: CFTimeInterval, delay: CFTimeInterval = 0) {
        let from = presentation()?.opacity ?? opacity
        withoutAnimation { opacity = value }
        guard from != value else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = from
        a.toValue = value
        a.duration = duration
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        if delay > 0 {
            a.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay
            a.fillMode = .backwards
        }
        add(a, forKey: "fade")
    }

    // bounds と position はすぐ変え、見た目だけ from から動かす
    func slide(to frame: CGRect, from: CGRect?, duration: CFTimeInterval) {
        withoutAnimation {
            bounds = CGRect(origin: .zero, size: frame.size)
            position = CGPoint(x: frame.midX, y: frame.midY)
        }
        guard let from, from != frame, duration > 0 else { return }
        let a = CABasicAnimation(keyPath: "position")
        a.fromValue = NSValue(point: CGPoint(x: from.midX, y: from.midY))
        a.toValue = NSValue(point: position)
        a.duration = duration
        a.timingFunction = moveTiming
        add(a, forKey: "slide")
    }
}

// target の大きさの層を frame の位置・大きさに見せる変形
private func mapping(_ target: CGRect, to frame: CGRect) -> CATransform3D {
    let sx = frame.width / max(target.width, 1), sy = frame.height / max(target.height, 1)
    return CATransform3DConcat(
        CATransform3DMakeScale(sx, sy, 1),
        CATransform3DMakeTranslation(frame.midX - target.midX, frame.midY - target.midY, 0)
    )
}

// ウィンドウ 1 枚分のカード。MissionView と同じく、本体は縮小したウィンドウ、下辺の中央にアイコン、その下に名前
private final class SwitcherCard {
    let id: CGWindowID
    let body = CALayer()
    let image = CALayer()
    let glyph = CALayer()
    let ring = CALayer()
    let icon = CALayer()
    let label = CATextLayer()
    var target: CGRect = .zero
    var isShelf = false
    var filtered = false
    var hasThumbnail = false
    var labelText = ""

    init(id: CGWindowID, scale: CGFloat) {
        self.id = id
        body.shadowColor = NSColor.black.cgColor
        body.shadowOpacity = 0.35
        body.shadowRadius = 14
        body.shadowOffset = CGSize(width: 0, height: -6)

        image.contentsGravity = .resize
        image.cornerCurve = .continuous
        image.contentsScale = scale
        body.addSublayer(image)

        glyph.contentsGravity = .resizeAspect
        glyph.contentsScale = scale
        body.addSublayer(glyph)

        ring.borderColor = NSColor.controlAccentColor.cgColor
        ring.borderWidth = 4
        ring.cornerRadius = 18
        ring.cornerCurve = .continuous
        ring.opacity = 0
        body.addSublayer(ring)

        icon.contentsGravity = .resizeAspect
        icon.contentsScale = scale
        icon.zPosition = 10_000
        label.zPosition = 10_000
        // 文字を描き直すたびに前の文字と重なって見えないよう、切り替えの動きを付けない
        label.actions = ["contents": NSNull()]
        label.foregroundColor = NSColor.white.cgColor
        label.alignmentMode = .center
        label.truncationMode = .end
        label.isWrapped = false
        label.contentsScale = scale
        label.shadowColor = NSColor.black.cgColor
        label.shadowOpacity = 0.6
        label.shadowRadius = 3
        label.shadowOffset = .zero
        icon.opacity = 0
        label.opacity = 0
    }

    var layers: [CALayer] { [body, icon, label] }

    // ライトモードのパネルでは白い文字が読みにくいため、外観に合わせて文字色と影を切り替える
    func setDark(_ dark: Bool) {
        label.foregroundColor = (dark ? NSColor.white : NSColor.black.withAlphaComponent(0.85)).cgColor
        label.shadowOpacity = dark ? 0.6 : 0
    }

    var font: NSFont { NSFont.systemFont(ofSize: isShelf ? 11 : 14, weight: .medium) }

    func setThumbnail(_ thumbnail: CGImage?, icon appIcon: NSImage?) {
        hasThumbnail = thumbnail != nil
        image.contents = thumbnail
        // サムネイルは角の透けたウィンドウそのものなので切り抜かない。ないときは暗い板にアイコンを載せる
        image.backgroundColor = thumbnail == nil ? NSColor(white: 0.2, alpha: 0.8).cgColor : nil
        image.cornerRadius = thumbnail == nil ? 12 : 0
        glyph.contents = thumbnail == nil ? appIcon : nil
        icon.contents = appIcon
    }

    func setTarget(_ frame: CGRect, from: CGRect?, duration: CFTimeInterval) {
        let previous = from ?? body.presentation()?.frame
        target = frame
        withoutAnimation {
            body.transform = CATransform3DIdentity
            body.bounds = CGRect(origin: .zero, size: frame.size)
            body.position = CGPoint(x: frame.midX, y: frame.midY)
            body.shadowPath = CGPath(roundedRect: body.bounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
            image.frame = body.bounds
            let g = min(frame.width, frame.height) * 0.42
            glyph.frame = CGRect(x: (frame.width - g) / 2, y: (frame.height - g) / 2, width: g, height: g)
            ring.frame = body.bounds.insetBy(dx: -6, dy: -6)
        }
        if let previous, previous != frame, duration > 0, previous.width > 0 {
            let a = CABasicAnimation(keyPath: "transform")
            a.fromValue = NSValue(caTransform3D: mapping(frame, to: previous))
            a.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            a.duration = duration
            a.timingFunction = moveTiming
            body.add(a, forKey: "move")
        }
        placeLabels(duration: from == nil ? duration : 0)
    }

    // 選んでいるカードは名前を広げて表示できるよう、幅は外から渡す
    func placeLabels(width: CGFloat? = nil, duration: CFTimeInterval = 0) {
        let f = target
        let previousIcon = icon.presentation()?.frame
        let previousLabel = label.presentation()?.frame
        let w = width ?? f.width
        if isShelf {
            icon.slide(to: CGRect(x: f.midX - 13, y: f.minY - 13, width: 26, height: 26), from: previousIcon, duration: duration)
            label.slide(to: CGRect(x: f.midX - w / 2 - 10, y: f.minY - 31, width: w + 20, height: 16), from: previousLabel, duration: duration)
        } else {
            icon.slide(to: CGRect(x: f.midX - 22, y: f.minY - 22, width: 44, height: 44), from: previousIcon, duration: duration)
            label.slide(to: CGRect(x: f.midX - w / 2, y: f.minY - 46, width: w, height: 20), from: previousLabel, duration: duration)
        }
    }

    func setLabel(_ text: String) {
        guard text != labelText || label.string == nil else { return }
        labelText = text
        let font = font
        withoutAnimation {
            label.string = text
            label.font = font
            label.fontSize = font.pointSize
        }
    }

    func textWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    func hitRect() -> CGRect {
        target.insetBy(dx: -6, dy: -6).union(CGRect(x: target.minX, y: target.minY - (isShelf ? 31 : 46), width: target.width, height: isShelf ? 31 : 46))
    }
}

// 透明部分を含め、クリックはすべて下のキャンバスへ渡す
private final class SwitcherOverlayHostingView: NSHostingView<AnyView> {
    required init(rootView: AnyView) {
        super.init(rootView: rootView)
        sizingOptions = []
    }

    @MainActor required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// 画面中央のガラスのパネルに、各ウィンドウを縮小したカードとして並べる（カードの見た目は MissionView と同じ）
final class SwitcherCanvasView: NSView {
    private let state: SwitcherState
    private let overlay: SwitcherOverlayHostingView
    private let stage = NSView()
    private let cardLayer = CALayer()
    private var cards: [CGWindowID: SwitcherCard] = [:]
    private var order: [CGWindowID] = []
    private var scale: CGFloat = 2
    private var dark = true
    private var dismissToken = 0

    init(state: SwitcherState) {
        self.state = state
        overlay = SwitcherOverlayHostingView(rootView: AnyView(SwitcherOverlayView(state: state)))
        super.init(frame: .zero)
        wantsLayer = true

        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay)

        stage.layer = CALayer()
        stage.wantsLayer = true
        stage.autoresizingMask = [.width, .height]
        addSubview(stage)
        stage.layer!.addSublayer(cardLayer)
    }

    @MainActor required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        withoutAnimation { cardLayer.frame = bounds }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        if let id = card(at: convert(event.locationInWindow, from: nil)) { WindowSwitcher.shared.hover(id) }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let id = card(at: p) {
            WindowSwitcher.shared.commit(id)
        } else if !state.panelRect.contains(p) {
            WindowSwitcher.shared.close()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if !state.panelRect.contains(convert(event.locationInWindow, from: nil)) { WindowSwitcher.shared.close() }
    }

    private func card(at p: CGPoint) -> CGWindowID? {
        order.reversed().first { id in
            guard let c = cards[id], !c.filtered else { return false }
            return c.hitRect().contains(p)
        }
    }

    // MARK: - Open / Close

    func present(scale: CGFloat) {
        dismissToken += 1
        self.scale = scale
        dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        removeAllCards()
        cardLayer.removeAllAnimations()
        // 以前のポップアップと同じく、少し小さい状態からフェードしながら出す
        withoutAnimation {
            cardLayer.opacity = 1
            cardLayer.transform = CATransform3DIdentity
        }
        let group = CAAnimationGroup()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let zoom = CABasicAnimation(keyPath: "transform.scale")
        zoom.fromValue = 0.96
        zoom.toValue = 1
        group.animations = [fade, zoom]
        group.duration = 0.18
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        cardLayer.add(group, forKey: "present")
        sync(opening: true)
    }

    // カードを作り直さずに、絞り込みやウィンドウ一覧の更新を反映する
    func sync(opening: Bool = false) {
        let visible = Set(state.items.map(\.id))
        let all = state.windows
        let alive = Set(all.map(\.id))
        for id in cards.keys where !alive.contains(id) {
            withoutAnimation { cards[id]?.layers.forEach { $0.removeFromSuperlayer() } }
            cards[id] = nil
        }
        order = all.map(\.id)
        for (index, w) in all.enumerated() {
            guard let target = state.targets[w.id] ?? cards[w.id]?.target, target.width > 0 else { continue }
            let isNew = cards[w.id] == nil
            let card = cards[w.id] ?? makeCard(w)
            card.isShelf = !w.isOnScreen
            withoutAnimation { card.body.zPosition = CGFloat(all.count - index) }
            let shouldShow = visible.contains(w.id)
            if isNew {
                card.filtered = !shouldShow
                if opening {
                    card.setTarget(target, from: nil, duration: 0)
                    for l in card.layers { withoutAnimation { l.opacity = shouldShow ? 1 : 0 } }
                } else {
                    // 開いたあとに加わったカードは、その場で少し縮めた状態から出す
                    let start = target.insetBy(dx: target.width * 0.08, dy: target.height * 0.08)
                    for l in card.layers { withoutAnimation { l.opacity = 0 } }
                    card.setTarget(target, from: start, duration: 0.25)
                    if shouldShow { for l in card.layers { l.fade(to: 1, duration: 0.2) } }
                }
            } else {
                if card.target != target { card.setTarget(target, from: nil, duration: 0.25) }
                if card.filtered == shouldShow {
                    card.filtered = !shouldShow
                    let value: Float = shouldShow ? 1 : 0
                    for l in card.layers { l.fade(to: value, duration: 0.15) }
                }
            }
        }
        updateSelection()
    }

    private func makeCard(_ w: WindowInfo) -> SwitcherCard {
        let card = SwitcherCard(id: w.id, scale: scale)
        card.isShelf = !w.isOnScreen
        withoutAnimation {
            card.setDark(dark)
            card.setThumbnail(state.thumbnails[w.id], icon: state.icons[w.pid])
            card.layers.forEach(cardLayer.addSublayer)
        }
        cards[w.id] = card
        return card
    }

    private func removeAllCards() {
        withoutAnimation {
            for card in cards.values { card.layers.forEach { $0.removeFromSuperlayer() } }
        }
        cards = [:]
        order = []
    }

    func thumbnailArrived(_ id: CGWindowID) {
        guard let card = cards[id], let w = state.windows.first(where: { $0.id == id }) else { return }
        animate(0.15) { card.setThumbnail(state.thumbnails[id], icon: state.icons[w.pid]) }
    }

    // 選んだカードに枠を付け、名前の代わりにウィンドウのタイトルを出す
    func updateSelection() {
        let selected = state.selectedID
        for w in state.windows {
            guard let card = cards[w.id] else { continue }
            let name = state.appNames[w.pid] ?? ""
            let isSelected = w.id == selected && !card.filtered
            card.setLabel(isSelected && !w.title.isEmpty ? w.title : name)
            card.placeLabels(width: isSelected ? selectedLabelWidth(card) : nil)
            card.ring.fade(to: isSelected ? 1 : 0, duration: 0.15)
            withoutAnimation {
                card.ring.cornerRadius = card.isShelf ? 12 : 18
                card.ring.frame = card.body.bounds.insetBy(dx: card.isShelf ? -5 : -6, dy: card.isShelf ? -5 : -6)
                card.ring.borderWidth = card.isShelf ? 3 : 4
            }
        }
    }

    // 同じ行の隣のカードの名前に重ならず、パネルからはみ出さない範囲で、タイトルを広げて見せる
    private func selectedLabelWidth(_ card: SwitcherCard) -> CGFloat {
        let wanted = min(card.textWidth(card.labelText) + 8, 420)
        guard wanted > card.target.width else { return card.target.width }
        var half = wanted / 2
        let mid = card.target.midX
        for other in cards.values where other !== card && !other.filtered && abs(other.target.minY - card.target.minY) < 1 {
            let otherHalf = min(other.textWidth(other.labelText), other.target.width) / 2
            let room = abs(other.target.midX - mid) - otherHalf - 10
            half = min(half, max(room, card.target.width / 2))
        }
        let panel = state.panelRect
        half = min(half, mid - panel.minX - 10, panel.maxX - mid - 10)
        return max(card.target.width, half * 2)
    }

    // 決めたときはすぐ消し、取り消したときは軽くフェードして消す
    func dismiss(animated: Bool, completion: @escaping () -> Void) {
        dismissToken += 1
        let token = dismissToken
        let finish = {
            guard token == self.dismissToken else { return }
            self.removeAllCards()
            completion()
        }
        guard animated else { return finish() }
        let group = CAAnimationGroup()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = cardLayer.presentation()?.opacity ?? 1
        fade.toValue = 0
        let zoom = CABasicAnimation(keyPath: "transform.scale")
        zoom.fromValue = 1
        zoom.toValue = 0.96
        group.animations = [fade, zoom]
        group.duration = 0.12
        group.timingFunction = CAMediaTimingFunction(name: .easeIn)
        withoutAnimation {
            cardLayer.opacity = 0
            cardLayer.transform = CATransform3DMakeScale(0.96, 0.96, 1)
        }
        cardLayer.add(group, forKey: "present")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { finish() }
    }
}

// ガラスのパネル本体と、上部の検索欄、ウィンドウがないときの表示
private struct SwitcherOverlayView: View {
    let state: SwitcherState

    var body: some View {
        GeometryReader { geo in
            if state.visible {
                let r = state.panelRect
                ZStack(alignment: .top) {
                    AppGlass(cornerRadius: 28)
                    searchPill
                        .padding(.top, SwitcherLayout.panelPadding)
                    if state.items.isEmpty {
                        Text(state.query.isEmpty ? loc("ウィンドウがありません") : loc("一致するウィンドウがありません"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.top, SwitcherLayout.panelTop)
                    }
                }
                .frame(width: r.width, height: r.height)
                .position(x: r.midX, y: geo.size.height - r.midY)
                .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }
        .environment(DockSettings.shared)
    }

    // 長く入力してもパネルより広がらないよう打ち切り、入力した末尾を見せる
    private var searchPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .semibold))
            if state.query.isEmpty {
                Text(state.searching ? loc("検索…") : loc("/ で検索"))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(state.query)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 12)
        .frame(minWidth: 160, maxWidth: max(160, state.panelRect.width - SwitcherLayout.panelPadding * 2),
               minHeight: SwitcherLayout.pillHeight, maxHeight: SwitcherLayout.pillHeight)
        .fixedSize()
        .background(Capsule().fill(.primary.opacity(state.searching ? 0.12 : 0.07)))
        .overlay {
            if state.searching { Capsule().strokeBorder(Color(nsColor: .controlAccentColor).opacity(0.7), lineWidth: 1) }
        }
    }
}
