#if canImport(UIKit)
import UIKit
import QuartzCore
import Foundation
import MetalUICore
import MetalUIPlatform

/// The host view: it carries the surface's `CAMetalLayer` and, until `InputEvent.touch` lands, turns a
/// touch into the pointer events the framework already understands.
@MainActor
final class UIKitHostView: UIView {
    var onInput: ((InputEvent) -> Bool)?
    var onLayout: (() -> Void)?
    /// Called when the system's safe-area insets change (`UK-H`).
    var onSafeAreaInsetsChange: (() -> Void)?

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        onSafeAreaInsetsChange?()
    }
    var surfaceLayer: CAMetalLayer?
    private var touchDown = false
    /// The press in flight: which button the pointer's press is, so its drag and release match it.
    private var pointerButtonSecondary = false
    private var pointerPressActive = false
    var currentPointerStyle: PlatformPointerStyle = .arrow
    private var pointerInteraction: UIPointerInteraction?
    private(set) lazy var momentum = UIKitScrollMomentum { [weak self] e in _ = self?.onInput?(.scrollWheel(e)) }
    private var momentumLink: CADisplayLink?
    private var lastPanTranslation = CGPoint.zero
    private var lastPinchScale: CGFloat = 1
    private(set) var scrollRecognizer: UIPanGestureRecognizer?
    private(set) var pinchRecognizer: UIPinchGestureRecognizer?
    private(set) var hoverRecognizer: UIHoverGestureRecognizer?
    /// The HID usages of the keys held, so a repeated press is marked and a modifier's release is seen.
    private var keysDown: Set<Int> = []

    init(surface: UIKitLayerSurface) {
        super.init(frame: .zero)
        isMultipleTouchEnabled = false
        isOpaque = false
        // The surface's layer is a sublayer of the view's own, sized to the view in `layoutSubviews`.
        layer.addSublayer(surface.layer)
        surface.layer.frame = bounds
        surfaceLayer = surface.layer
        installPointerRecognizers()
    }

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { _ = becomeFirstResponder() } else { stopMomentum(); releaseKeys() }
    }

    override func resignFirstResponder() -> Bool {
        releaseKeys()
        return super.resignFirstResponder()
    }

    /// Forgets every held key and reports the modifiers released, since the key-up will go to another responder.
    func releaseKeys() {
        guard !keysDown.isEmpty else { return }
        keysDown.removeAll()
        _ = onInput?(.modifiersChanged([]))
    }

    /// Hover, two-finger scroll and pinch, from the iPad's trackpad and mouse (ruling `UK-G`).
    private func installPointerRecognizers() {
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:)))
        addGestureRecognizer(hover)
        hoverRecognizer = hover
        let pan = UIPanGestureRecognizer(target: self, action: #selector(scrolled(_:)))
        pan.allowedScrollTypesMask = .all
        pan.allowedTouchTypes = []
        pan.cancelsTouchesInView = false
        addGestureRecognizer(pan)
        scrollRecognizer = pan
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        pinch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        pinch.cancelsTouchesInView = false
        addGestureRecognizer(pinch)
        pinchRecognizer = pinch
        let interaction = UIPointerInteraction(delegate: self)
        addInteraction(interaction)
        pointerInteraction = interaction
    }

    /// Shows `style` for the pointer over the view; the system pointer where there is no mapping.
    func setPointerStyle(_ style: PlatformPointerStyle) {
        guard style != currentPointerStyle else { return }
        currentPointerStyle = style
        pointerInteraction?.invalidate()
    }

    private func position(of recognizer: UIGestureRecognizer) -> Point<Pixels> {
        let p = recognizer.location(in: self)
        return Point(x: Pixels(Float(p.x)), y: Pixels(Float(p.y)))
    }

    private func modifiers(of recognizer: UIGestureRecognizer) -> Modifiers {
        UIKitKeyMapping.modifiers(flags: UInt(bitPattern: recognizer.modifierFlags.rawValue))
    }

    @objc private func hovered(_ recognizer: UIHoverGestureRecognizer) {
        handleHover(state: recognizer.state, position: position(of: recognizer), modifiers: modifiers(of: recognizer))
    }

    /// A hover step: moves are dropped while a press is down (the drag reports them), but the pointer leaving
    /// is never swallowed. Called by the recognizer; tests call it with made values.
    func handleHover(state: UIGestureRecognizer.State, position: Point<Pixels>, modifiers: Modifiers) {
        switch state {
        case .began, .changed:
            guard !pointerPressActive else { return }
            _ = onInput?(.mouseMoved(MouseEvent(position: position, modifiers: modifiers,
                                                timestamp: ProcessInfo.processInfo.systemUptime)))
        case .ended, .cancelled:
            _ = onInput?(.pointerExited)
        default: break
        }
    }

    /// Test seam: marks a pointer press as in flight.
    var pointerPressActiveForTesting: Bool {
        get { pointerPressActive }
        set { pointerPressActive = newValue }
    }

    @objc private func scrolled(_ recognizer: UIPanGestureRecognizer) {
        handleScroll(state: recognizer.state, translation: recognizer.translation(in: self),
                     velocity: recognizer.velocity(in: self), position: position(of: recognizer),
                     modifiers: modifiers(of: recognizer), timestamp: ProcessInfo.processInfo.systemUptime)
    }

    /// One step of a two-finger scroll: the cumulative `translation` becomes this step's delta, `.ended` starts
    /// the glide from `velocity`, and a `.began` stops one under way. Called by the recognizer; tests call it
    /// with made values.
    func handleScroll(state: UIGestureRecognizer.State, translation: CGPoint, velocity: CGPoint,
                      position: Point<Pixels>, modifiers: Modifiers, timestamp: Double) {
        let phase: InputPhase
        switch state {
        case .began: momentum.stop(at: timestamp); lastPanTranslation = .zero; phase = .began
        case .changed: phase = .changed
        case .ended: phase = .ended
        case .cancelled, .failed: phase = .cancelled
        default: return
        }
        let delta = Point(x: Pixels(Float(translation.x - lastPanTranslation.x)),
                          y: Pixels(Float(translation.y - lastPanTranslation.y)))
        lastPanTranslation = translation
        // A cancelled gesture reports no motion; an ended one reports what moved since the last change.
        _ = onInput?(.scrollWheel(ScrollEvent(position: position, delta: phase == .cancelled ? Point(x: Pixels(0), y: Pixels(0)) : delta,
                                              modifiers: modifiers, phase: phase, momentumPhase: .none,
                                              isPrecise: true, timestamp: timestamp)))
        if phase == .ended {
            momentum.start(velocity: Point(x: Double(velocity.x), y: Double(velocity.y)), at: position,
                           modifiers: modifiers, time: timestamp)
            if momentum.isRunning { startMomentumLink() }
        }
    }

    private func startMomentumLink() {
        guard momentumLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(momentumTick(_:)))
        link.add(to: .main, forMode: .common)
        momentumLink = link
    }

    @objc private func momentumTick(_ link: CADisplayLink) {
        momentum.step(at: link.targetTimestamp)
        if !momentum.isRunning { stopMomentumLink() }
    }

    private func stopMomentumLink() {
        momentumLink?.invalidate()
        momentumLink = nil
    }

    /// Ends a glide now: a press, a new scroll or the view leaving its window.
    func stopMomentum() {
        momentum.stop(at: ProcessInfo.processInfo.systemUptime)
        stopMomentumLink()
    }

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        let phase: InputPhase
        switch recognizer.state {
        case .began: lastPinchScale = 1; phase = .began
        case .changed: phase = .changed
        case .ended: phase = .ended
        case .cancelled, .failed: phase = .cancelled
        default: return
        }
        let delta = Double(recognizer.scale - lastPinchScale)
        lastPinchScale = recognizer.scale
        _ = onInput?(.magnify(MagnifyEvent(position: position(of: recognizer), magnification: delta, phase: phase,
                                           modifiers: modifiers(of: recognizer),
                                           timestamp: ProcessInfo.processInfo.systemUptime)))
    }

    // MARK: Keys

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            guard let key = press.key else { unhandled.insert(press); continue }
            let taken = handleKeyDown(hidUsage: key.keyCode.rawValue, characters: key.characters,
                                      charactersIgnoringModifiers: key.charactersIgnoringModifiers,
                                      modifierFlags: UInt(bitPattern: key.modifierFlags.rawValue),
                                      timestamp: press.timestamp)
            if !taken { unhandled.insert(press) }
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            guard let key = press.key else { unhandled.insert(press); continue }
            let taken = handleKeyUp(hidUsage: key.keyCode.rawValue, characters: key.characters,
                                    charactersIgnoringModifiers: key.charactersIgnoringModifiers,
                                    modifierFlags: UInt(bitPattern: key.modifierFlags.rawValue),
                                    timestamp: press.timestamp)
            if !taken { unhandled.insert(press) }
        }
        if !unhandled.isEmpty { super.pressesEnded(unhandled, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses {
            guard let key = press.key else { continue }
            _ = handleKeyUp(hidUsage: key.keyCode.rawValue, characters: key.characters,
                            charactersIgnoringModifiers: key.charactersIgnoringModifiers,
                            modifierFlags: UInt(bitPattern: key.modifierFlags.rawValue), timestamp: press.timestamp)
        }
        super.pressesCancelled(presses, with: event)
    }

    /// A key went down: a modifier is `.modifiersChanged`; any other key is a `.keyDown`, followed by
    /// `.textInput` when the window left it unclaimed and it types text (the order `AppKitPlatform` has for a
    /// field with no input method). Returns whether the framework took it, so the system may have the rest.
    @discardableResult
    func handleKeyDown(hidUsage: Int, characters: String, charactersIgnoringModifiers: String,
                       modifierFlags: UInt, timestamp: Double) -> Bool {
        if UIKitKeyMapping.modifier(forHIDUsage: hidUsage) != nil {
            keysDown.insert(hidUsage)
            _ = onInput?(.modifiersChanged(heldModifiers()))
            return true
        }
        let isRepeat = !keysDown.insert(hidUsage).inserted
        let event = UIKitKeyMapping.keyEvent(hidUsage: hidUsage, characters: characters,
                                             charactersIgnoringModifiers: charactersIgnoringModifiers,
                                             modifierFlags: modifierFlags, isRepeat: isRepeat, timestamp: timestamp)
        if onInput?(.keyDown(event)) == true { return true }
        guard !event.modifiers.contains(.command), !event.modifiers.contains(.control),
              UIKitKeyMapping.isPrintable(event.characters) else { return false }
        _ = onInput?(.textInput(event.characters))
        return true
    }

    @discardableResult
    func handleKeyUp(hidUsage: Int, characters: String, charactersIgnoringModifiers: String,
                     modifierFlags: UInt, timestamp: Double) -> Bool {
        keysDown.remove(hidUsage)
        if UIKitKeyMapping.modifier(forHIDUsage: hidUsage) != nil {
            _ = onInput?(.modifiersChanged(heldModifiers()))
            return true
        }
        let event = UIKitKeyMapping.keyEvent(hidUsage: hidUsage, characters: characters,
                                             charactersIgnoringModifiers: charactersIgnoringModifiers,
                                             modifierFlags: modifierFlags, isRepeat: false, timestamp: timestamp)
        return onInput?(.keyUp(event)) ?? false
    }

    private func heldModifiers() -> Modifiers {
        keysDown.reduce(into: Modifiers()) { m, usage in
            if let mod = UIKitKeyMapping.modifier(forHIDUsage: usage) { m.insert(mod) }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        surfaceLayer?.frame = bounds
        onLayout?()
    }

    // MARK: Touches and the pointer's buttons

    private func point(_ touch: UITouch) -> Point<Pixels> {
        let p = touch.location(in: self)
        return Point(x: Pixels(Float(p.x)), y: Pixels(Float(p.y)))
    }

    private func modifiers(_ event: UIEvent?) -> Modifiers {
        guard let event else { return [] }
        return UIKitKeyMapping.modifiers(flags: UInt(bitPattern: event.modifierFlags.rawValue))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        _ = becomeFirstResponder()
        if t.type == .indirectPointer {
            stopMomentum()
            pointerPressActive = true
            pointerButtonSecondary = event?.buttonMask.contains(.secondary) ?? false
            let m = MouseEvent(position: point(t), modifiers: modifiers(event),
                               clickCount: max(t.tapCount, 1), buttonNumber: pointerButtonSecondary ? 1 : 0,
                               timestamp: t.timestamp)
            _ = onInput?(.mouseMoved(MouseEvent(position: m.position, modifiers: m.modifiers, timestamp: t.timestamp)))
            _ = onInput?(pointerButtonSecondary ? .rightMouseDown(m) : .mouseDown(m))
            touchDown = true
            return
        }
        touchDown = true
        _ = onInput?(.mouseMoved(MouseEvent(position: point(t), timestamp: t.timestamp)))
        _ = onInput?(.mouseDown(MouseEvent(position: point(t), clickCount: max(t.tapCount, 1), timestamp: t.timestamp)))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, touchDown else { return }
        if t.type == .indirectPointer {
            let m = MouseEvent(position: point(t), modifiers: modifiers(event),
                               buttonNumber: pointerButtonSecondary ? 1 : 0, timestamp: t.timestamp)
            _ = onInput?(pointerButtonSecondary ? .rightMouseDragged(m) : .mouseDragged(m))
            return
        }
        _ = onInput?(.mouseDragged(MouseEvent(position: point(t), timestamp: t.timestamp)))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, touchDown else { return }
        touchDown = false
        if t.type == .indirectPointer {
            pointerPressActive = false
            let m = MouseEvent(position: point(t), modifiers: modifiers(event),
                               clickCount: max(t.tapCount, 1), buttonNumber: pointerButtonSecondary ? 1 : 0,
                               timestamp: t.timestamp)
            _ = onInput?(pointerButtonSecondary ? .rightMouseUp(m) : .mouseUp(m))
            pointerButtonSecondary = false
            return   // the pointer is still over the view: no `pointerExited`
        }
        _ = onInput?(.mouseUp(MouseEvent(position: point(t), timestamp: t.timestamp)))
        _ = onInput?(.pointerExited)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard touchDown else { return }
        touchDown = false
        pointerPressActive = false
        // The system took the touch: release far outside so no control sees a click.
        let away = MouseEvent(position: Point(x: Pixels(-10000), y: Pixels(-10000)),
                              buttonNumber: pointerButtonSecondary ? 1 : 0, timestamp: touches.first?.timestamp)
        _ = onInput?(pointerButtonSecondary ? .rightMouseUp(away) : .mouseUp(away))
        pointerButtonSecondary = false
        _ = onInput?(.pointerExited)
    }
}

extension UIKitHostView: UIPointerInteractionDelegate {
    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        UIKitPointerStyleMapping.style(for: currentPointerStyle)
    }
}

/// `PlatformPointerStyle` as UIKit's pointer styles (ruling `UK-G`): the I-beams and the hidden pointer are
/// mapped; every other shape shows the system pointer until stage 3.
@MainActor
enum UIKitPointerStyleMapping {
    /// The beam's length: a line of body text.
    static let beamLength: CGFloat = 20

    static func style(for style: PlatformPointerStyle) -> UIPointerStyle? {
        switch style {
        case .iBeam: return UIPointerStyle(shape: .verticalBeam(length: beamLength))
        case .verticalIBeam: return UIPointerStyle(shape: .horizontalBeam(length: beamLength))
        case .hidden: return .hidden()
        default: return nil
        }
    }
}
#endif
