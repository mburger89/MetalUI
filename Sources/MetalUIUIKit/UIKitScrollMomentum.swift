import MetalUICore
import MetalUIPlatform

/// The glide after a two-finger scroll lifts (ruling `UK-G`): iPadOS reports no momentum events for a
/// trackpad's pan, so the backend runs UIKit's deceleration itself and emits the deltas as
/// `ScrollEvent`s with `momentumPhase` `began`/`changed`/`ended`, as AppKit's momentum stream is.
///
/// Pure of UIKit: the host view calls `start` when the pan ends and `step` from a display link, and
/// tests call both with synthetic times.
@MainActor
final class UIKitScrollMomentum {
    /// UIKit's `UIScrollView.DecelerationRate.normal`: the fraction of velocity kept per millisecond.
    /// The `IOS-S1` probe confirms it (ruling `UK-G`).
    static let normalRate = 0.998
    /// The speed below which the glide stops, in points per second. Below `ScrollDeceleration`'s 15 so the
    /// distance emitted stays within a point of the glide's whole distance (record `UK-G`).
    static let stopBelow = 1.0

    private let emit: (ScrollEvent) -> Void
    private var x = ScrollDeceleration(velocity: 0, rate: normalRate)
    private var y = ScrollDeceleration(velocity: 0, rate: normalRate)
    private var startTime = 0.0
    private var emitted = Point<Double>(x: 0, y: 0)
    private var position = Point<Pixels>(x: Pixels(0), y: Pixels(0))
    private var modifiers: Modifiers = []
    private(set) var isRunning = false
    private var began = false

    init(emit: @escaping (ScrollEvent) -> Void) { self.emit = emit }

    /// Starts gliding from `velocity` (points per second) at `time`. A velocity too slow to glide starts nothing.
    func start(velocity: Point<Double>, at position: Point<Pixels>, modifiers: Modifiers,
               time: Double, rate: Double = normalRate) {
        stop(at: time)
        guard max(abs(velocity.x), abs(velocity.y)) >= Self.stopBelow else { return }
        x = ScrollDeceleration(velocity: velocity.x, rate: rate)
        y = ScrollDeceleration(velocity: velocity.y, rate: rate)
        startTime = time
        emitted = Point(x: 0, y: 0)
        self.position = position
        self.modifiers = modifiers
        isRunning = true
        began = false
    }

    /// Emits the distance travelled since the last step; ends the glide when both axes are slow.
    func step(at time: Double) {
        guard isRunning else { return }
        let t = max(time - startTime, 0)
        let ox = x.offset(at: t), oy = y.offset(at: t)
        let dx = ox - emitted.x, dy = oy - emitted.y
        emitted = Point(x: ox, y: oy)
        let finished = abs(x.velocity(at: t)) < Self.stopBelow && abs(y.velocity(at: t)) < Self.stopBelow
        if dx != 0 || dy != 0 {
            send(delta: Point(x: Pixels(Float(dx)), y: Pixels(Float(dy))), phase: began ? .changed : .began, time: time)
            began = true
        }
        if finished { stop(at: time) }
    }

    /// Ends the glide now (a new gesture, a click or a finished glide), with a zero-delta `ended`.
    func stop(at time: Double) {
        guard isRunning else { return }
        isRunning = false
        if began { send(delta: Point(x: Pixels(0), y: Pixels(0)), phase: .ended, time: time) }
        began = false
    }

    private func send(delta: Point<Pixels>, phase: InputPhase, time: Double) {
        emit(ScrollEvent(position: position, delta: delta, modifiers: modifiers, phase: .none,
                         momentumPhase: phase, isPrecise: true, timestamp: time))
    }
}
