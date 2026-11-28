// Copyright (c) 2026 EspressU (https://espressu.dev).
//
// Crema Licence: non-commercial use only. Anything that contains or is derived from this
// file must be fully open source, keep this file under the Crema Licence, keep this notice
// in every copy, and credit "Crema touch controls by EspressU (https://espressu.dev)" in
// its source, About screen, README, website, store page, release notes and ads.
// Full text: LICENSE.txt in the Crema folder. Not covered by MPL-2.0.

import UIKit

/// The one view that draws Crema and reads every finger on it.
///
/// It only accepts touches that land on a control or on the GamePad screen; everything else falls through
/// to the views underneath. Each finger is tracked on its own, so sticks, buttons and the touchscreen work
/// together, and a finger that slides from one button to the next presses the next one.
@MainActor
final class CremaSurfaceView: UIView {
    var settings = CremaSettings() {
        didSet {
            guard oldValue != settings else { return }
            if oldValue.touch.context != settings.touch.context { startContextTimer() }
            setNeedsLayout()
        }
    }
    var topInset: CGFloat = 0 { didSet { if oldValue != topInset { setNeedsLayout() } } }
    var padOpacity: CGFloat = 0.85 { didSet { content.opacity = Float(padOpacity) } }
    var hapticsEnabled = true
    /// The GamePad screen in window coordinates, if one is on screen.
    var touchscreenFrame: CGRect?
    var isActive = true {
        didSet {
            guard oldValue != isActive, !isActive else { return }
            releaseEverything()
        }
    }

    /// Edit mode: touches select and drag controls instead of reaching the game.
    var isEditing = false {
        didSet {
            guard oldValue != isEditing else { return }
            releaseEverything()
            dragging = nil
            refreshEditOverlay()
        }
    }
    var selection: CremaElement? { didSet { if oldValue != selection { refreshEditOverlay() } } }
    var onSelect: ((CremaElement?) -> Void)?
    var onTweak: ((CremaElement, CremaElementTweak) -> Void)?

    private struct Drag {
        var touch: UITouch
        var element: CremaElement
        var startPoint: CGPoint
        var startCentre: CGPoint
    }

    private var dragging: Drag?
    private let editOverlay = CALayer()

    private enum Claim {
        case stick(side: CremaSide, began: TimeInterval, travel: CGFloat)
        case keys(Set<CremaKey>)
        case screen
        /// A stick that appears where the thumb landed.
        case floatStick(side: CremaSide, origin: CGPoint, began: TimeInterval, travel: CGFloat)
        /// A touch on screen that is only waiting to be a tap.
        case tap(start: CGPoint, began: TimeInterval, travel: CGFloat)
        /// One of the one-touch combat buttons.
        case combo
        /// Right-side camera swipe. `last` is the previous position, for working out how far the finger moved.
        case swipe(start: CGPoint, last: CGPoint, began: TimeInterval, travel: CGFloat)
    }

    private var swipeAxis = CGPoint.zero
    private var swipeLink: CADisplayLink?
    private var lastTap: (time: TimeInterval, point: CGPoint)?
    private var floatLayers: [CremaSide: (base: CAShapeLayer, knob: CAShapeLayer)] = [:]
    private var comboHeld: Set<CremaKey> = []
    private var comboRunning = false
    private var comboToken = UUID()
    private var comboLayers: [CremaCombo: CAShapeLayer] = [:]

    private var floatingOn: Bool { settings.touch.floatingStick }

    private var contextState: WindWakerState?
    private var contextTimer: Timer?

    private func startContextTimer() {
        contextTimer?.invalidate()
        contextTimer = nil
        guard settings.touch.context, window != nil else { return }
        contextTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshContext() }
        }
        refreshContext()
    }

    private func refreshContext() {
        let next = settings.touch.context ? WindWakerState.read() : nil
        guard next != contextState else { return }
        contextState = next
        rebuild()
    }

    /// The combat buttons only appear once Link has a sword. Unknown state shows them.
    private var combosShown: Bool {
        guard settings.touch.context, !isEditing, let state = contextState else { return true }
        return state.hasSword
    }

    private func hidesRing(_ side: CremaSide) -> Bool {
        side == .left ? floatingOn : settings.touch.rightMode != .fixed
    }

    private var layout = CremaLayout()
    private var builtFor: (CGSize, UIEdgeInsets, CGFloat, CremaSettings)?
    private var claims: [UITouch: Claim] = [:]
    private var held: Set<CremaKey> = []
    private var pulsing: Set<CremaKey> = []

    private let content = CALayer()
    private var keyLayers: [CremaKey: CAShapeLayer] = [:]
    private var restFills: [CremaKey: CGColor] = [:]
    private var knobLayers: [CremaSide: CAShapeLayer] = [:]
    private lazy var impact = UIImpactFeedbackGenerator(style: .light)

    private static let restFill = UIColor.black.withAlphaComponent(0.34).cgColor
    private static let heldFill = UIColor.white.withAlphaComponent(0.5).cgColor
    private static let outline = UIColor.white.withAlphaComponent(0.72).cgColor
    private static let knobFill = UIColor.white.withAlphaComponent(0.42).cgColor

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = true
        content.opacity = Float(padOpacity)
        layer.addSublayer(content)
        layer.addSublayer(editOverlay)
        for side in [CremaSide.left, .right] {
            let base = CAShapeLayer()
            let knob = CAShapeLayer()
            base.fillColor = UIColor.black.withAlphaComponent(0.22).cgColor
            base.strokeColor = UIColor.white.withAlphaComponent(0.3).cgColor
            base.lineWidth = 1
            knob.fillColor = Self.knobFill
            for shape in [base, knob] {
                shape.isHidden = true
                layer.addSublayer(shape)
            }
            floatLayers[side] = (base, knob)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopSwipeLink() }
        startContextTimer()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Crema is created in code") }

    // MARK: Layout and drawing

    override func layoutSubviews() {
        super.layoutSubviews()
        let key = (bounds.size, safeAreaInsets, topInset, settings)
        if let built = builtFor, built.0 == key.0, built.1 == key.1, built.2 == key.2, built.3 == key.3 { return }
        builtFor = key
        rebuild()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    private func rebuild() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.sublayers?.forEach { $0.removeFromSuperlayer() }
        keyLayers.removeAll()
        restFills.removeAll()
        knobLayers.removeAll()
        content.frame = bounds

        layout = CremaLayout.make(size: bounds.size, safe: safeAreaInsets, topInset: topInset, settings: settings)
        let u = layout.unit

        for ring in layout.rings where !hidesRing(ring.side) {
            let base = shape(CGPath(ellipseIn: circleRect(ring.centre, ring.radius), transform: nil),
                             fill: UIColor.black.withAlphaComponent(0.22).cgColor)
            content.addSublayer(base)
            addSheen(over: base.path)
            let inner = CAShapeLayer()
            inner.path = CGPath(ellipseIn: circleRect(ring.centre, ring.radius * 0.7), transform: nil)
            inner.fillColor = UIColor.clear.cgColor
            inner.strokeColor = UIColor.white.withAlphaComponent(0.22).cgColor
            inner.lineWidth = 1
            content.addSublayer(inner)
            let knob = shape(CGPath(ellipseIn: circleRect(.zero, ring.knobRadius), transform: nil), fill: Self.knobFill)
            knob.position = ring.centre
            content.addSublayer(knob)
            knobLayers[ring.side] = knob
        }

        addCross(layout.dpad, u: u * layout.dpad.scale)
        buildCombos(u: u)

        for button in layout.faceButtons {
            addKey(button.key, path: CGPath(ellipseIn: circleRect(button.centre, button.radius), transform: nil),
                   glyph: button.key.label, glyphSize: button.radius * 0.6 / 0.58, glyphAt: button.centre)
        }

        addContextCaptions(u: u)

        let marks: [CremaKey: String] = [.minus: "\u{2212}", .plus: "+"]
        for pill in layout.pills {
            let factor = pill.frame.height / (pill.isRound ? u : 0.95 * u)
            let path = pill.isRound
                ? CGPath(ellipseIn: pill.frame, transform: nil)
                : CGPath(roundedRect: pill.frame, cornerWidth: 0.32 * u * factor, cornerHeight: 0.32 * u * factor, transform: nil)
            addKey(pill.key, path: path, glyph: marks[pill.key] ?? pill.key.label,
                   glyphSize: (pill.isRound ? 0.55 * u : 0.4 * u) * factor, glyphAt: CGPoint(x: pill.frame.midX, y: pill.frame.midY))
        }
        CATransaction.commit()
        refreshVisuals()
        refreshEditOverlay()
    }

    /// Small names next to the buttons for what Link has equipped. Nothing is drawn until the game answers.
    private func addContextCaptions(u: CGFloat) {
        guard settings.touch.context, !isEditing, let state = contextState else { return }
        let size = max(u * 0.22, 9)
        func caption(_ text: String?, at point: CGPoint) {
            guard let text, !text.isEmpty else { return }
            let layer = CATextLayer()
            layer.string = text
            layer.font = Self.glyphFont(size)
            layer.fontSize = size
            layer.foregroundColor = UIColor.white.withAlphaComponent(0.85).cgColor
            layer.alignmentMode = .center
            layer.contentsScale = traitCollection.displayScale
            layer.frame = CGRect(x: point.x - size * 4, y: point.y - size * 0.65, width: size * 8, height: size * 1.3)
            content.addSublayer(layer)
        }
        for button in layout.faceButtons {
            guard let arm = layout.face.arms.first(where: { $0.key == button.key }) else { continue }
            let distance = button.radius + size * 1.1
            let at = CGPoint(x: button.centre.x + cos(arm.angle) * distance, y: button.centre.y + sin(arm.angle) * distance)
            switch button.key {
            case .x: caption(state.label(forButton: 0), at: at)
            case .y: caption(state.label(forButton: 1), at: at)
            case .b: caption(state.hasSword ? loc("Sword") : nil, at: at)
            default: break
            }
        }
        for pill in layout.pills {
            let below = CGPoint(x: pill.frame.midX, y: pill.frame.maxY + size * 0.9)
            switch pill.key {
            case .r: caption(state.label(forButton: 2), at: below)
            case .zr: caption(state.hasShield ? loc("Shield") : loc("Crouch"), at: below)
            default: break
            }
        }
    }

    /// Dashed outlines around every control while editing, with the selected one picked out.
    private func refreshEditOverlay() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        editOverlay.sublayers?.forEach { $0.removeFromSuperlayer() }
        if isEditing {
            for (element, frame) in layout.frames {
                let chosen = element == selection
                let box = frame.insetBy(dx: -layout.unit * 0.2, dy: -layout.unit * 0.2)
                let outline = CAShapeLayer()
                outline.path = CGPath(roundedRect: box, cornerWidth: layout.unit * 0.3, cornerHeight: layout.unit * 0.3, transform: nil)
                outline.fillColor = chosen ? UIColor.systemYellow.withAlphaComponent(0.14).cgColor : UIColor.clear.cgColor
                outline.strokeColor = chosen ? UIColor.systemYellow.cgColor : UIColor.white.withAlphaComponent(0.4).cgColor
                outline.lineWidth = chosen ? 2.5 : 1
                outline.lineDashPattern = chosen ? nil : [4, 3]
                editOverlay.addSublayer(outline)
            }
        }
        CATransaction.commit()
    }

    private static func glyphFont(_ size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .semibold)
        guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: rounded, size: size)
    }

    /// A faint light-from-above gradient that gives flat shapes some depth.
    private func addSheen(over path: CGPath?) {
        guard let path else { return }
        let box = path.boundingBoxOfPath
        let sheen = CAGradientLayer()
        sheen.frame = box
        sheen.colors = [UIColor.white.withAlphaComponent(0.16).cgColor, UIColor.white.withAlphaComponent(0.0).cgColor]
        sheen.startPoint = CGPoint(x: 0.5, y: 0)
        sheen.endPoint = CGPoint(x: 0.5, y: 1)
        let mask = CAShapeLayer()
        var shift = CGAffineTransform(translationX: -box.minX, y: -box.minY)
        mask.path = path.copy(using: &shift)
        sheen.mask = mask
        content.addSublayer(sheen)
    }

    /// The D-pad: one connected cross. Each arm lights up on its own when pressed.
    private func addCross(_ cluster: CremaLayout.Cluster, u: CGFloat) {
        let half = 1.75 * u
        let width = 1.0 * u
        let corner = 0.32 * u
        let c = cluster.centre
        let bar = CGPath(roundedRect: CGRect(x: c.x - half, y: c.y - width / 2, width: half * 2, height: width),
                         cornerWidth: corner, cornerHeight: corner, transform: nil)
        let post = CGPath(roundedRect: CGRect(x: c.x - width / 2, y: c.y - half, width: width, height: half * 2),
                          cornerWidth: corner, cornerHeight: corner, transform: nil)
        let cross = bar.union(post)
        let base = shape(cross)
        content.addSublayer(base)
        addSheen(over: cross)

        let arrows: [CremaKey: String] = [.up: "\u{25B2}", .right: "\u{25B6}", .down: "\u{25BC}", .left: "\u{25C0}"]
        for arm in cluster.arms {
            // The part of the cross that belongs to this arm, from the middle out to its tip.
            let strip = CGRect(x: width / 2, y: -width / 2, width: half - width / 2, height: width)
            var turn = CGAffineTransform(rotationAngle: arm.angle)
            var move = CGAffineTransform(translationX: c.x, y: c.y)
            let armPath = CGPath(rect: strip, transform: &turn).copy(using: &move) ?? cross
            let light = CAShapeLayer()
            light.path = armPath
            light.fillColor = UIColor.clear.cgColor
            let clip = CAShapeLayer()
            clip.path = cross
            light.mask = clip
            content.addSublayer(light)
            keyLayers[arm.key] = light
            restFills[arm.key] = UIColor.clear.cgColor

            let tip = point(from: c, angle: arm.angle, distance: 1.12 * u)
            addGlyph(arrows[arm.key] ?? "", size: 0.4 * u, at: tip)
        }
    }

    private func circleRect(_ centre: CGPoint, _ radius: CGFloat) -> CGRect {
        CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
    }

    private func point(from origin: CGPoint, angle: CGFloat, distance: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + cos(angle) * distance, y: origin.y + sin(angle) * distance)
    }

    private func shape(_ path: CGPath, fill: CGColor? = nil) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.path = path
        layer.fillColor = fill ?? Self.restFill
        layer.strokeColor = Self.outline
        layer.lineWidth = 1.2
        return layer
    }

    /// The combat buttons, placed by the layout so the editor can move them.
    private func buildCombos(u: CGFloat) {
        comboLayers.removeAll()
        guard combosShown else { return }
        for spot in layout.combos {
            let button = shape(CGPath(ellipseIn: circleRect(spot.centre, spot.radius), transform: nil))
            content.addSublayer(button)
            addGlyph(spot.combo.glyph, size: spot.radius * 0.52, at: spot.centre)
            comboLayers[spot.combo] = button
        }
    }

    private func comboAt(_ point: CGPoint) -> CremaCombo? {
        guard combosShown else { return nil }
        return layout.combos.first { hypot(point.x - $0.centre.x, point.y - $0.centre.y) <= $0.radius * 1.2 }?.combo
    }

    private func flash(_ combo: CremaCombo, _ on: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        comboLayers[combo]?.fillColor = on ? Self.heldFill : Self.restFill
        CATransaction.commit()
    }

    private func runCombo(_ combo: CremaCombo) {
        guard !comboRunning else { return }
        comboRunning = true
        let token = UUID()
        comboToken = token
        if hapticsEnabled { impact.impactOccurred(intensity: 0.8) }
        flash(combo, true)
        Task { [weak self] in
            var usedStick = false
            for step in combo.steps {
                guard let self, self.comboToken == token else { return }
                self.comboHeld = step.keys
                if step.stick != .zero {
                    usedStick = true
                    CremaOutput.shared.setStick(.left, axis: step.stick)
                }
                self.settle()
                try? await Task.sleep(nanoseconds: UInt64(step.milliseconds) * 1_000_000)
            }
            guard let self, self.comboToken == token else { return }
            self.comboHeld = []
            if usedStick { CremaOutput.shared.setStick(.left, axis: .zero) }
            self.comboRunning = false
            self.settle()
            self.flash(combo, false)
        }
    }

    private func addKey(_ key: CremaKey, path: CGPath, glyph: String, glyphSize: CGFloat, glyphAt: CGPoint) {
        let button = shape(path)
        content.addSublayer(button)
        addSheen(over: path)
        keyLayers[key] = button

        if key == .home {
            addHouse(size: glyphSize, at: glyphAt)
            return
        }
        addGlyph(glyph, size: glyphSize, at: glyphAt)
    }

    private func addGlyph(_ glyph: String, size glyphSize: CGFloat, at glyphAt: CGPoint) {
        guard !glyph.isEmpty else { return }
        let text = CATextLayer()
        text.string = glyph
        text.font = Self.glyphFont(glyphSize)
        text.fontSize = glyphSize
        text.foregroundColor = UIColor.white.withAlphaComponent(0.9).cgColor
        text.alignmentMode = .center
        text.contentsScale = traitCollection.displayScale
        let height = glyphSize * 1.3
        text.frame = CGRect(x: glyphAt.x - glyphSize * 2, y: glyphAt.y - height / 2, width: glyphSize * 4, height: height)
        content.addSublayer(text)
    }

    /// HOME is drawn as a house symbol, centred in its button.
    private func addHouse(size: CGFloat, at centre: CGPoint) {
        let config = UIImage.SymbolConfiguration(pointSize: size * 0.8, weight: .semibold)
        guard let symbol = UIImage(systemName: "house.fill", withConfiguration: config) else { return }
        let scale = traitCollection.displayScale
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let icon = UIGraphicsImageRenderer(size: symbol.size, format: format).image { _ in
            symbol.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: CGRect(origin: .zero, size: symbol.size))
        }
        let layer = CALayer()
        layer.contents = icon.cgImage
        layer.contentsScale = scale
        layer.bounds = CGRect(origin: .zero, size: symbol.size)
        layer.position = centre
        content.addSublayer(layer)
    }

    private func refreshVisuals() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (key, layer) in keyLayers {
            layer.fillColor = held.contains(key) ? Self.heldFill : (restFills[key] ?? Self.restFill)
        }
        CATransaction.commit()
    }

    private func moveKnob(_ side: CremaSide, to offset: CGPoint) {
        guard let ring = layout.rings.first(where: { $0.side == side }), let knob = knobLayers[side] else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let inside = CremaStickMath.knob(offset: offset, radius: ring.radius)
        knob.position = CGPoint(x: ring.centre.x + inside.x, y: ring.centre.y + inside.y)
        CATransaction.commit()
    }

    // MARK: Hit testing

    private var touchscreenLocal: CGRect? {
        guard let frame = touchscreenFrame, frame.width > 1, frame.height > 1 else { return nil }
        return convert(frame, from: nil)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isActive || isEditing, !isHidden, self.point(inside: point, with: event) else { return nil }
        if isEditing { return self }
        if layout.ring(at: point) != nil || !layout.keys(at: point).isEmpty { return self }
        if touchscreenLocal?.contains(point) == true { return self }
        if comboAt(point) != nil || touchRegion(at: point) != nil { return self }
        return nil
    }

    private enum Region { case left, right, center }

    /// Which phone-style region a point falls in. The strip under the status bar stays free for the top bar's gestures.
    private func touchRegion(at point: CGPoint) -> Region? {
        let t = settings.touch
        guard point.y > topInset + layout.unit * 0.8 else { return nil }
        if t.tapConfirm == .center, abs(point.x - bounds.midX) <= bounds.width * 0.15 { return .center }
        if point.x < bounds.midX { return (floatingOn || t.tapConfirm == .anywhere) ? .left : nil }
        return (t.rightMode != .fixed || t.tapConfirm == .anywhere) ? .right : nil
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if isEditing { editBegan(touches); return }
        for touch in touches { begin(touch) }
        settle()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if isEditing { editMoved(touches); return }
        for touch in touches { move(touch) }
        settle()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if isEditing { editEnded(touches); return }
        for touch in touches { finish(touch, cancelled: false) }
        settle()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if isEditing { editEnded(touches); return }
        for touch in touches { finish(touch, cancelled: true) }
        settle()
    }

    // MARK: Editing

    private func element(at point: CGPoint) -> CremaElement? {
        let slack = layout.unit * 0.25
        return layout.frames
            .filter { $0.value.insetBy(dx: -slack, dy: -slack).contains(point) }
            .min { hypot(point.x - $0.value.midX, point.y - $0.value.midY) < hypot(point.x - $1.value.midX, point.y - $1.value.midY) }?
            .key
    }

    private func editBegan(_ touches: Set<UITouch>) {
        guard dragging == nil, let touch = touches.first else { return }
        let p = touch.location(in: self)
        guard let element = element(at: p), let frame = layout.frames[element] else {
            selection = nil
            onSelect?(nil)
            return
        }
        selection = element
        onSelect?(element)
        dragging = Drag(touch: touch, element: element, startPoint: p, startCentre: CGPoint(x: frame.midX, y: frame.midY))
    }

    private func editMoved(_ touches: Set<UITouch>) {
        guard let drag = dragging, touches.contains(drag.touch), layout.unit > 0 else { return }
        let p = drag.touch.location(in: self)
        let target = CGPoint(x: drag.startCentre.x + p.x - drag.startPoint.x, y: drag.startCentre.y + p.y - drag.startPoint.y)
        var defaults = settings
        defaults.elements = CremaElementOverrides()
        let home = CremaLayout.make(size: bounds.size, safe: safeAreaInsets, topInset: topInset, settings: defaults)
        guard let homeFrame = home.frames[drag.element] else { return }
        let u = layout.unit
        var tweak = settings.elements[drag.element]
        tweak.x = Double((target.x - homeFrame.midX) / u)
        tweak.y = Double((target.y - homeFrame.midY) / u)
        // Let the layout clamp the move, then store what actually happened so the offset never runs past the edge.
        var trial = settings
        trial.elements[drag.element] = tweak
        let placed = CremaLayout.make(size: bounds.size, safe: safeAreaInsets, topInset: topInset, settings: trial)
        if let frame = placed.frames[drag.element] {
            tweak.x = Double((frame.midX - homeFrame.midX) / u)
            tweak.y = Double((frame.midY - homeFrame.midY) / u)
        }
        settings.elements[drag.element] = tweak
        onTweak?(drag.element, tweak)
    }

    private func editEnded(_ touches: Set<UITouch>) {
        if let drag = dragging, touches.contains(drag.touch) { dragging = nil }
    }

    private func claimedSticks() -> Set<CremaSide> {
        var sides: Set<CremaSide> = []
        for case .stick(let side, _, _) in claims.values { sides.insert(side) }
        return sides
    }

    private func begin(_ touch: UITouch) {
        let p = touch.location(in: self)
        if let ring = layout.ring(at: p), !hidesRing(ring.side), !claimedSticks().contains(ring.side) {
            claims[touch] = .stick(side: ring.side, began: touch.timestamp, travel: 0)
            move(touch)
            return
        }
        let keys = layout.keys(at: p)
        if !keys.isEmpty {
            claims[touch] = .keys(keys)
            return
        }
        if let combo = comboAt(p) {
            claims[touch] = .combo
            runCombo(combo)
            return
        }
        if touchscreenLocal?.contains(p) == true, !claims.values.contains(where: { if case .screen = $0 { return true } else { return false } }) {
            claims[touch] = .screen
            sendTouchscreen(p)
            return
        }
        beginRegion(touch, at: p)
    }

    private func beginRegion(_ touch: UITouch, at p: CGPoint) {
        func has(_ test: (Claim) -> Bool) -> Bool { claims.values.contains(where: test) }
        func floating(_ side: CremaSide) -> Bool { has { if case .floatStick(let s, _, _, _) = $0 { return s == side } else { return false } } }
        let t = settings.touch
        switch touchRegion(at: p) {
        case .center:
            claims[touch] = .tap(start: p, began: touch.timestamp, travel: 0)
        case .left:
            if floatingOn {
                guard !floating(.left) else { return }
                claims[touch] = .floatStick(side: .left, origin: p, began: touch.timestamp, travel: 0)
                showFloatingStick(.left, at: p)
            } else {
                claims[touch] = .tap(start: p, began: touch.timestamp, travel: 0)
            }
        case .right:
            switch t.rightMode {
            case .swipe:
                guard !has({ if case .swipe = $0 { return true } else { return false } }) else { return }
                claims[touch] = .swipe(start: p, last: p, began: touch.timestamp, travel: 0)
            case .floating, .hold:
                guard !floating(.right) else { return }
                claims[touch] = .floatStick(side: .right, origin: p, began: touch.timestamp, travel: 0)
                if t.rightMode == .floating { showFloatingStick(.right, at: p) }
            case .fixed:
                claims[touch] = .tap(start: p, began: touch.timestamp, travel: 0)
            }
        case nil:
            break
        }
    }

    private func floatRadius(_ side: CremaSide) -> CGFloat {
        let ring = layout.rings.first(where: { $0.side == side })?.radius ?? layout.unit * 2
        // Swipe and hold needs a short reach, since nothing is drawn: faster settings shorten it further.
        if side == .right, settings.touch.rightMode == .hold {
            return max(ring * 0.45 / CGFloat(max(settings.touch.swipeSpeed, 0.4)), layout.unit * 0.35)
        }
        return ring
    }

    private func showFloatingStick(_ side: CremaSide, at p: CGPoint) {
        guard let pair = floatLayers[side] else { return }
        let r = floatRadius(side)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pair.base.path = CGPath(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2), transform: nil)
        let k = r * 0.42
        pair.knob.path = CGPath(ellipseIn: CGRect(x: -k, y: -k, width: k * 2, height: k * 2), transform: nil)
        pair.knob.position = p
        for shape in [pair.base, pair.knob] {
            shape.isHidden = false
            shape.opacity = Float(padOpacity)
        }
        CATransaction.commit()
        if hapticsEnabled { impact.impactOccurred(intensity: 0.4) }
    }

    private func hideFloatingStick(_ side: CremaSide? = nil) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (key, pair) in floatLayers where side == nil || side == key {
            pair.base.isHidden = true
            pair.knob.isHidden = true
        }
        CATransaction.commit()
    }

    // MARK: Swipe camera

    private func startSwipeLink() {
        guard swipeLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(swipeTick))
        link.add(to: .main, forMode: .common)
        swipeLink = link
    }

    private func stopSwipeLink() {
        swipeLink?.invalidate()
        swipeLink = nil
        swipeAxis = .zero
    }

    /// The finger only reports when it moves, so the camera eases back to rest between reports.
    @objc private func swipeTick() {
        CremaOutput.shared.setStick(.right, axis: swipeAxis)
        let fingerDown = claims.values.contains { if case .swipe = $0 { return true } else { return false } }
        swipeAxis = CGPoint(x: swipeAxis.x * 0.5, y: swipeAxis.y * 0.5)
        if hypot(swipeAxis.x, swipeAxis.y) < 0.02 {
            CremaOutput.shared.setStick(.right, axis: .zero)
            swipeAxis = .zero
            if !fingerDown { stopSwipeLink() }
        }
    }

    private func addSwipe(_ delta: CGPoint) {
        guard layout.unit > 0 else { return }
        let t = settings.touch
        let gain = CGFloat(t.swipeSpeed) / (layout.unit * 0.6)
        func clamp(_ v: CGFloat) -> CGFloat { min(max(v, -1), 1) }
        // Finger right turns the camera right and finger down looks down (stick y points up).
        let dx = delta.x * gain * (t.invertX ? -1 : 1)
        let dy = -delta.y * gain * (t.invertY ? -1 : 1)
        swipeAxis = CGPoint(x: clamp(swipeAxis.x + dx), y: clamp(swipeAxis.y + dy))
        startSwipeLink()
    }

    /// A quick tap: A in the tap modes, or half of a double tap that centres the camera.
    private func registerTap(at start: CGPoint, time: TimeInterval, region: Region) {
        let t = settings.touch
        if t.tapConfirm == .anywhere || (region == .center && t.tapConfirm != .off) {
            pulse(.a)
            return
        }
        guard region == .right, t.doubleTapCenter else { lastTap = nil; return }
        if let previous = lastTap, time - previous.time < 0.35,
           hypot(start.x - previous.point.x, start.y - previous.point.y) < layout.unit * 2 {
            lastTap = nil
            pulse(.zl)
        } else {
            lastTap = (time, start)
        }
    }

    private func move(_ touch: UITouch) {
        guard let claim = claims[touch] else { return }
        let p = touch.location(in: self)
        switch claim {
        case .stick(let side, let began, let travel):
            guard let ring = layout.rings.first(where: { $0.side == side }) else { return }
            let offset = CGPoint(x: p.x - ring.centre.x, y: p.y - ring.centre.y)
            claims[touch] = .stick(side: side, began: began, travel: max(travel, hypot(offset.x, offset.y)))
            moveKnob(side, to: offset)
            CremaOutput.shared.setStick(side, axis: CremaStickMath.axis(offset: offset, radius: ring.radius,
                                                                        deadzone: settings.deadzone))
        case .keys:
            claims[touch] = .keys(layout.keys(at: p))
        case .screen:
            sendTouchscreen(p)
        case .floatStick(let side, let origin, let began, let travel):
            let r = floatRadius(side)
            let offset = CGPoint(x: p.x - origin.x, y: p.y - origin.y)
            let inside = CremaStickMath.knob(offset: offset, radius: r)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            floatLayers[side]?.knob.position = CGPoint(x: origin.x + inside.x, y: origin.y + inside.y)
            CATransaction.commit()
            var axis = CremaStickMath.axis(offset: offset, radius: r, deadzone: settings.deadzone)
            if side == .right {
                axis = CGPoint(x: axis.x * (settings.touch.invertX ? -1 : 1), y: axis.y * (settings.touch.invertY ? -1 : 1))
            }
            claims[touch] = .floatStick(side: side, origin: origin, began: began, travel: max(travel, hypot(offset.x, offset.y)))
            CremaOutput.shared.setStick(side, axis: axis)
        case .tap(let start, let began, let travel):
            claims[touch] = .tap(start: start, began: began, travel: max(travel, hypot(p.x - start.x, p.y - start.y)))
        case .combo:
            break
        case .swipe(let start, let last, let began, let travel):
            addSwipe(CGPoint(x: p.x - last.x, y: p.y - last.y))
            claims[touch] = .swipe(start: start, last: p, began: began, travel: max(travel, hypot(p.x - start.x, p.y - start.y)))
        }
    }

    private func finish(_ touch: UITouch, cancelled: Bool) {
        guard let claim = claims.removeValue(forKey: touch) else { return }
        switch claim {
        case .stick(let side, let began, let travel):
            moveKnob(side, to: .zero)
            CremaOutput.shared.setStick(side, axis: .zero)
            if let ring = layout.rings.first(where: { $0.side == side }),
               !cancelled, touch.timestamp - began < 0.22, travel < ring.radius * 0.3 {
                pulse(side.stickKey)
            }
        case .keys:
            break
        case .screen:
            CremaOutput.shared.setTouchscreen(nil)
        case .floatStick(let side, let origin, let began, let travel):
            hideFloatingStick(side)
            CremaOutput.shared.setStick(side, axis: .zero)
            if !cancelled, touch.timestamp - began < 0.25, travel < layout.unit * 0.4 {
                registerTap(at: origin, time: touch.timestamp, region: side == .right ? .right : .left)
            }
        case .tap(let start, let began, let travel):
            if !cancelled, touch.timestamp - began < 0.25, travel < layout.unit * 0.4 {
                registerTap(at: start, time: touch.timestamp, region: .center)
            }
        case .combo:
            break
        case .swipe(let start, _, let began, let travel):
            if !cancelled, touch.timestamp - began < 0.25, travel < layout.unit * 0.4 {
                registerTap(at: start, time: touch.timestamp, region: .right)
            } else {
                lastTap = nil
            }
        }
    }

    /// A quick tap on a stick clicks it (L3 or R3).
    private func pulse(_ key: CremaKey) {
        pulsing.insert(key)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard let self else { return }
            self.pulsing.remove(key)
            self.settle()
        }
    }

    private func sendTouchscreen(_ p: CGPoint) {
        guard let rect = touchscreenLocal else { return }
        let x = min(max(p.x - rect.minX, 0), rect.width)
        let y = min(max(p.y - rect.minY, 0), rect.height)
        let scale = CGFloat(DisplayRouter.shared.padSurfaceScale)
        CremaOutput.shared.setTouchscreen(CGPoint(x: x * scale, y: y * scale))
    }

    /// Works out which keys should be down from every finger and sends only what changed.
    private func settle() {
        var wanted = pulsing.union(comboHeld)
        for case .keys(let keys) in claims.values { wanted.formUnion(keys) }
        let released = held.subtracting(wanted)
        let pressed = wanted.subtracting(held)
        guard !released.isEmpty || !pressed.isEmpty else { return }
        for key in released { CremaOutput.shared.setKey(key, pressed: false) }
        for key in pressed { CremaOutput.shared.setKey(key, pressed: true) }
        if !pressed.isEmpty, hapticsEnabled, !comboRunning {
            impact.impactOccurred(intensity: 0.7)
        }
        held = wanted
        refreshVisuals()
    }

    /// Lets go of every finger, key and stick. Used when the controls stop taking input or leave the screen.
    func releaseEverything() {
        claims.removeAll()
        pulsing.removeAll()
        held.removeAll()
        hideFloatingStick()
        stopSwipeLink()
        comboToken = UUID()
        comboHeld = []
        comboRunning = false
        lastTap = nil
        for side in [CremaSide.left, .right] { moveKnob(side, to: .zero) }
        CremaOutput.shared.releaseAll()
        refreshVisuals()
    }
}
