#if canImport(UIKit)
import UIKit
import MetalUICore
import MetalUIPlatform

// Touch arbitration over hosted views (`UR-F`, iOS stage 5 lane L5; spec §8.1 to §8.2). UIKit gives a touch on a hosted view to the
// view alone. A hosted view inside a MetalUI scroller must still behave as a view inside a `UIScrollView` does (Q4, `UT1`, `UT2`):
// the touch is held back 0.15 s, and a drag that MetalUI's scroller takes cancels the view's touch. Two recognizers on the container
// do it; every decision is a method of `UIKitNativeTouchArbiter` taking plain values, so tests drive it without a `UITouch`.
//
// **A touch reaches either the hosted view or MetalUI, never both.** UIKit's hit test gave the touch to the view
// (`UIKitHostedViewsContainer.hitTest`), so the host view never sees it; the core marks its session native, which never sends a
// pointer event (`NativeViewTouch.swift`).
//
// **Who keeps a drag** (measured, `docs/probes/ios/ui/p13-representable-touch/App.swift` `UT3`, `UT4`, `UT7`): MetalUI's scroller takes
// a drag past the slop unless the hosted view has its own claim on it (`UIKitNativeTouchRules`): a `UIScrollView` with room to scroll
// in the drag's direction, a view with its own pan recognizer (a map), a `UIControl` that tracks along the drag's axis.

/// The press delay and the slop the core uses (`TouchConstants`, internal to `MetalUI`; `IOS-S2` and `UK-B`, duplicated here and
/// pinned equal by `aTheDelayAndTheSlopAreTheCores`).
enum UIKitNativeTouchConstants {
    static let pressDelay = 0.15
    static let slop: CGFloat = 10
}

/// The rules for a hosted view's own claim on a drag, read from the view hierarchy. Plain functions of a view and a translation.
@MainActor
enum UIKitNativeTouchRules {
    /// Whether the hosted view `touched` (or something it is in, up to its wrapper) keeps a drag of `translation` for itself. `down`
    /// is where the finger went down, in the coordinates of `space` (the host view's).
    static func keepsTheDrag(_ touched: UIView, translation: CGPoint, down: CGPoint = .zero, in space: UIView? = nil) -> Bool {
        let horizontal = abs(translation.x) > abs(translation.y)
        // A touch lands on an internal subview of a control or a scroll view (a `UISwitch`'s track and thumb, a `WKWebView`'s content view
        // carry pans of their own): the control's tracking rule or the scroll view's room judges the drag, not its internals' pans
        // (measured on iOS 27.3, `NativeViewFlows`: a vertical drag on a switch, on a web view with nothing to scroll).
        var cursor: UIView? = touched.nearestJudge ?? touched
        while let view = cursor, !(view is UIKitHostedViewClip) {
            if let scroller = view as? UIScrollView { return scroller.canScroll(toward: translation, horizontal: horizontal) }
            if let control = view as? UIControl {
                if tracks(control, horizontal: horizontal, down: space.map { control.convert(down, from: $0) }) { return true }
                cursor = view.superview   // a control's own recognizers are its tracking, judged by the axis rule above
                continue
            }
            if view.hasOwnPan { return true }
            cursor = view.superview
        }
        return false
    }

    /// A control keeps a drag that runs along the axis it tracks. `UIScrollView` never cancels a `UIControl`'s touch (its
    /// `touchesShouldCancel(in:)` default), yet a vertical drag on a `UISwitch` or a `UISegmentedControl` scrolls the page (`UT7`):
    /// their tracking is along one axis and a drag across it is the scroller's. A `UISlider` grabbed on its thumb keeps every drag
    /// (measured: a vertical and a mostly vertical one move the slider with the page still), one that starts on the track and goes
    /// vertical scrolls the page (measured); a horizontal one from the track is assumed the slider's (not measured). Controls with
    /// no drag (a button, a stepper: measured, a vertical drag on it scrolls the page) have no axis. `point` is the touch-down in the
    /// control's own coordinates.
    static func tracks(_ control: UIControl, horizontal: Bool, down point: CGPoint?) -> Bool {
        switch control {
        case let slider as UISlider:
            guard let point else { return horizontal }
            return horizontal || slider.thumbFrame.insetBy(dx: -12, dy: -12).contains(point)
        case is UISwitch, is UISegmentedControl: return horizontal
        default: return false
        }
    }
}

extension UIScrollView {
    /// Whether the scroll view can still move in the direction a finger dragging by `translation` pushes it (the finger moving up
    /// or left moves the offset up or left). At its end it cannot: a new drag there is the enclosing scroller's (`UT3`).
    fileprivate func canScroll(toward translation: CGPoint, horizontal: Bool) -> Bool {
        guard isScrollEnabled else { return false }
        let inset = adjustedContentInset
        if horizontal {
            let low = -inset.left, high = contentSize.width + inset.right - bounds.width
            return translation.x < 0 ? contentOffset.x < high - 0.5 : contentOffset.x > low + 0.5
        }
        let low = -inset.top, high = contentSize.height + inset.bottom - bounds.height
        return translation.y < 0 ? contentOffset.y < high - 0.5 : contentOffset.y > low + 0.5
    }
}

extension UISlider {
    /// The thumb's rect in the slider's coordinates.
    fileprivate var thumbFrame: CGRect {
        thumbRect(forBounds: bounds, trackRect: trackRect(forBounds: bounds), value: value)
    }
}

extension UIView {
    /// A view with an enabled pan recognizer of its own (a map, or an app's own drag) owns the drag.
    fileprivate var hasOwnPan: Bool {
        (gestureRecognizers ?? []).contains { $0 is UIPanGestureRecognizer && $0.isEnabled }
    }

    /// The nearest `UIControl` or `UIScrollView` from `self` up to the hosted view's wrapper, `self` included: the view whose own rule
    /// judges a drag that starts on `self` or on something inside it.
    fileprivate var nearestJudge: UIView? {
        var cursor: UIView? = self
        while let view = cursor, !(view is UIKitHostedViewClip) {
            if view is UIControl || view is UIScrollView { return view }
            cursor = view.superview
        }
        return nil
    }

    /// Whether `self` is a hosted view's wrapper or inside one.
    var isInsideHostedClip: Bool {
        var cursor: UIView? = self
        while let view = cursor {
            if view is UIKitHostedViewClip { return true }
            cursor = view.superview
        }
        return false
    }
}

/// The core's side of one finger on a hosted view, with the hosted view's own claim checked first. One per window, made by the first
/// hosted view; both recognizers call it, so whichever sees the touch first asks the core and the other reads the answer.
@MainActor
final class UIKitNativeTouchArbiter {
    var send: (@MainActor (TouchEvent) -> NativeTouchVerdict)?
    private(set) var key: Int?
    private var down = CGPoint.zero
    private weak var touched: UIView?
    /// The coordinate space of the points handed in: the host view's (the container fills it).
    weak var space: UIView?
    private(set) var verdict = NativeTouchVerdict.release
    /// How many touches were sent to the core, how many of them were cancelled for a view's own claim — test observability.
    private(set) var sent = 0
    private(set) var yieldedToTheView = 0

    init(send: (@MainActor (TouchEvent) -> NativeTouchVerdict)? = nil) { self.send = send }

    /// Whether `key` is the finger being tracked.
    func tracks(_ key: Int) -> Bool { self.key == key }

    /// The finger went down on `view` at `point` (host view points). Idempotent for one finger. `release`: the view keeps it now.
    func began(key: Int, at point: CGPoint, time: Double, view: UIView?) -> NativeTouchVerdict {
        if self.key == key { return verdict }
        if self.key != nil { return .release }   // a second finger is the view's
        self.key = key
        down = point
        touched = view
        verdict = forward(.began, point, time)
        if verdict == .release { self.key = nil }
        return verdict
    }

    /// The finger moved. `scroll`: MetalUI's scroller has the touch (the recognizer begins); `release`: the view keeps it for good.
    func moved(key: Int, at point: CGPoint, time: Double) -> NativeTouchVerdict {
        guard self.key == key, verdict != .release else { return .release }
        if verdict == .hold {
            let translation = CGPoint(x: point.x - down.x, y: point.y - down.y)
            if hypot(translation.x, translation.y) > UIKitNativeTouchConstants.slop,
               let touched, UIKitNativeTouchRules.keepsTheDrag(touched, translation: translation, down: down, in: space) {
                _ = forward(.cancelled, point, time)   // drop the core's session: the view's own scroll or control has this drag
                yieldedToTheView += 1
                verdict = .release
                self.key = nil
                return .release
            }
        }
        verdict = forward(.moved, point, time)
        if verdict == .release { self.key = nil }
        return verdict
    }

    /// The finger lifted or the touch was cancelled. Answers what `moved` last did: `scroll` if MetalUI's scroller had it.
    func ended(key: Int, at point: CGPoint, time: Double, cancelled: Bool) -> NativeTouchVerdict {
        guard self.key == key else { return .release }
        let result = verdict == .scroll ? forward(cancelled ? .cancelled : .ended, point, time) : forward(.cancelled, point, time)
        self.key = nil
        verdict = .release
        touched = nil
        return result
    }

    private func forward(_ phase: TouchPhase, _ point: CGPoint, _ time: Double) -> NativeTouchVerdict {
        sent += 1
        let event = TouchEvent(id: key ?? 0, phase: phase, position: Point(x: Pixels(Float(point.x)), y: Pixels(Float(point.y))),
                               timestamp: time)
        return send?(event) ?? .release
    }
}

/// Holds the touch back for `pressDelay` when a MetalUI scroller may take it, and lets it through at once when none can (`UT1`).
/// Never recognizes: it fails at touch-down, at the timer, or when the touch ends, and UIKit then delivers the held touches.
@MainActor
final class UIKitNativeTouchDelayRecognizer: UIGestureRecognizer {
    let arbiter: UIKitNativeTouchArbiter
    private var timer: Timer?
    /// How many times it failed and why — test observability.
    private(set) var failures: [String] = []
    var delay = UIKitNativeTouchConstants.pressDelay

    init(arbiter: UIKitNativeTouchArbiter) {
        self.arbiter = arbiter
        super.init(target: nil, action: nil)
        delaysTouchesBegan = true
        cancelsTouchesInView = false
    }

    /// A finger went down: fail now unless the core holds the touch for a scroller. Called by `touchesBegan`.
    func handleBegan(key: Int, at point: CGPoint, time: Double, view: UIView?) {
        guard timer == nil else { return }
        if arbiter.began(key: key, at: point, time: time, view: view) == .release { fail("outside a scroller"); return }
        timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.fire() } }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    /// The delay passed: the view gets its held touch.
    func fire() { fail("delay") }

    /// A move that the core refused (`release`) or the touch ending ends the wait.
    func handleSettled(_ reason: String) { fail(reason) }

    private func fail(_ reason: String) {
        timer?.invalidate()
        timer = nil
        failures.append(reason)
        if state == .possible { state = .failed }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let container = view, numberOfTouches == 1 else { fail("second finger"); return }
        handleBegan(key: ObjectIdentifier(touch).hashValue, at: touch.location(in: container),
                    time: touch.timestamp, view: touch.view)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, arbiter.tracks(ObjectIdentifier(touch).hashValue) else { return }
        if arbiter.verdict == .release { fail("released") }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { fail("ended") }
    /// UIKit fails a recognizer on an ancestor when one on a view below it begins (measured: a `WKWebView`'s two pans began at the slop
    /// and failed both of ours with no further `touchesMoved`, though they were made to wait for the scroll recognizer). The arbiter
    /// decides who keeps a drag, so a recognizer inside a hosted view never prevents ours.
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        !(preventingGestureRecognizer.view?.isInsideHostedClip ?? false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { fail("cancelled") }
    override func reset() { timer?.invalidate(); timer = nil }
}

/// Takes the touch for MetalUI's scroller once the core says it scrolls (`UT2`): begins, UIKit cancels the hosted view's touch, and the
/// finger drives the scroller. Fails when the core says no, or when the hosted view keeps the drag itself.
@MainActor
final class UIKitNativeTouchScrollRecognizer: UIGestureRecognizer {
    let arbiter: UIKitNativeTouchArbiter
    private var key: Int?
    private var begun = false
    /// Whether the recognizer began: MetalUI's scroller has the finger.
    var isScrolling: Bool { begun }
    /// The last verdict, for tests that read the recognizer without a live touch sequence.
    private(set) var lastVerdict = NativeTouchVerdict.release

    init(arbiter: UIKitNativeTouchArbiter) {
        self.arbiter = arbiter
        super.init(target: nil, action: nil)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
    }

    func handleBegan(key: Int, at point: CGPoint, time: Double, view: UIView?) {
        self.key = key
        lastVerdict = arbiter.began(key: key, at: point, time: time, view: view)
        if lastVerdict == .release { finish() }
    }

    func handleMoved(key: Int, at point: CGPoint, time: Double) {
        guard self.key == key else { return }
        lastVerdict = arbiter.moved(key: key, at: point, time: time)
        switch lastVerdict {
        case .scroll: state = begun ? .changed : .began; begun = true
        case .release: finish()
        case .hold: break
        }
    }

    func handleEnded(key: Int, at point: CGPoint, time: Double, cancelled: Bool) {
        guard self.key == key else { return }
        _ = arbiter.ended(key: key, at: point, time: time, cancelled: cancelled)
        if begun { state = cancelled ? .cancelled : .ended } else if state == .possible { state = .failed }
        self.key = nil
    }

    private func finish() {
        if !begun, state == .possible { state = .failed }
        key = nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard key == nil, numberOfTouches == 1, let touch = touches.first, let container = view else { return }
        handleBegan(key: ObjectIdentifier(touch).hashValue, at: touch.location(in: container), time: touch.timestamp, view: touch.view)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let container = view else { return }
        handleMoved(key: ObjectIdentifier(touch).hashValue, at: touch.location(in: container), time: touch.timestamp)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let container = view else { return }
        handleEnded(key: ObjectIdentifier(touch).hashValue, at: touch.location(in: container), time: touch.timestamp, cancelled: false)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let container = view else { return }
        handleEnded(key: ObjectIdentifier(touch).hashValue, at: touch.location(in: container), time: touch.timestamp, cancelled: true)
    }
    /// UIKit fails a recognizer on an ancestor when one on a view below it begins (measured: a `WKWebView`'s two pans began at the slop
    /// and failed both of ours with no further `touchesMoved`, though they were made to wait for the scroll recognizer). The arbiter
    /// decides who keeps a drag, so a recognizer inside a hosted view never prevents ours.
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        !(preventingGestureRecognizer.view?.isInsideHostedClip ?? false)
    }
    override func reset() { key = nil; begun = false }
}

/// The delegate of both recognizers (`UR-F`): they see only touches whose view is inside a hosted wrapper, run together, and the
/// scroll recognizer goes before every recognizer inside a hosted view (a pan, and a control's own zero-duration long press too), so
/// the hosted view's own scroll and a `UISwitch`'s toggle wait for the core's answer (a drag the view keeps makes the recognizer fail
/// at once and theirs go on). Neither recognizer can be prevented by one inside a hosted view (`canBePrevented(by:)`).
@MainActor
final class UIKitNativeTouchDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var delay: UIGestureRecognizer?
    weak var scroll: UIGestureRecognizer?

    /// Whether a touch on `view` is the recognizers' concern: only a hosted view or something inside it.
    func concerns(_ view: UIView?) -> Bool { view?.isInsideHostedClip ?? false }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { concerns(touch.view) }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        (gestureRecognizer === delay && other === scroll) || (gestureRecognizer === scroll && other === delay)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === scroll && (other.view?.isInsideHostedClip ?? false)
    }
}

/// The host view's two-finger scroll over a hosted view (spec §8.1): declined, so the hosted view's own scroll view takes the trackpad
/// and a scroll it does not use never chains to a MetalUI scroller (divergence 1147 on iOS).
@MainActor
final class UIKitNativeTrackpadDelegate: NSObject, UIGestureRecognizerDelegate {
    var nativeHitTest: (@MainActor (Point<Pixels>) -> NativeViewToken?)?

    /// Whether a hosted view is under `point` (host view points) by MetalUI's order.
    func declinesScroll(at point: CGPoint) -> Bool {
        nativeHitTest?(Point(x: Pixels(Float(point.x)), y: Pixels(Float(point.y)))) != nil
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let view = gestureRecognizer.view else { return true }
        return !declinesScroll(at: gestureRecognizer.location(in: view))
    }
}

extension UIView {
    /// Hands this view's own gesture recognizers to the window's gesture environment again (`UR-F`). The host view exists before
    /// `UIApplicationMain` (`App.openWindow` makes the window inside `main`), so the recognizers it makes in `init` are made while UIKit has
    /// no application: they are never registered, and moving into a window does not register them. They are ours, so re-adding them once
    /// the view has a window is safe. Nothing else is: no hosted view and no recognizer inside one is made before the application
    /// exists, because `UIKitLayerSurface` declines every frame until then.
    func registerGestureRecognizersWithTheWindow() {
        for recognizer in gestureRecognizers ?? [] {
            removeGestureRecognizer(recognizer)
            addGestureRecognizer(recognizer)
        }
    }
}

extension UIKitWindow: NativeTouchHosting {
    var onNativeTouch: (@MainActor (TouchEvent) -> NativeTouchVerdict)? {
        get { nativeViews.onNativeTouch }
        set { nativeViews.onNativeTouch = newValue }
    }
    var isNativeViewInsideScroller: (@MainActor (NativeViewToken) -> Bool)? {
        get { nativeViews.isNativeViewInsideScroller }
        set { nativeViews.isNativeViewInsideScroller = newValue }
    }

    /// Called by the first `attachNativeView`: the two recognizers on the container, and the trackpad delegate on the host view's
    /// two-finger scroll. A window that hosts no view never gets here.
    func installNativeTouchRecognizers() {
        guard let container = nativeViews.container, nativeViews.touchArbiter == nil else { return }
        let arbiter = UIKitNativeTouchArbiter()
        arbiter.space = container
        arbiter.send = { [weak self] touch in self?.nativeViews.onNativeTouch?(touch) ?? .release }
        let delay = UIKitNativeTouchDelayRecognizer(arbiter: arbiter)
        let scroll = UIKitNativeTouchScrollRecognizer(arbiter: arbiter)
        let delegate = UIKitNativeTouchDelegate()
        delegate.delay = delay
        delegate.scroll = scroll
        delay.delegate = delegate
        scroll.delegate = delegate
        container.addGestureRecognizer(delay)
        container.addGestureRecognizer(scroll)
        nativeViews.touchArbiter = arbiter
        nativeViews.touchHandler = delegate
        nativeViews.delayRecognizer = delay
        nativeViews.scrollRecognizer = scroll
        let trackpad = UIKitNativeTrackpadDelegate()
        trackpad.nativeHitTest = { [weak self] point in self?.nativeViews.nativeHitTest?(point) }
        hostView.scrollRecognizer?.delegate = trackpad
        nativeViews.trackpadHandler = trackpad
    }
}
#endif
