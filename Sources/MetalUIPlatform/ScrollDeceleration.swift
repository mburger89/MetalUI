import Foundation

/// A glide that slows by a fixed fraction every millisecond: UIKit's scroll deceleration, the model a backend
/// without a system momentum stream (iOS and iPadOS, ruling `UK-G`) runs itself after the fingers lift.
///
/// With `rate` the fraction of velocity kept per millisecond, the velocity at `t` seconds is
/// `v * rate^(t * 1000)` and the distance travelled is `v / 1000 * (rate^(t * 1000) - 1) / ln(rate)`,
/// so the glide covers `-v / 1000 / ln(rate)` in all. One axis; a backend runs one value per axis.
public struct ScrollDeceleration: Sendable, Equatable {
    /// The velocity the glide starts at, in points per second (signed).
    public var velocity: Double
    /// The fraction of velocity kept per millisecond: 0.998 is UIKit's `UIScrollView.DecelerationRate.normal`.
    public var rate: Double

    /// A glide that starts at `velocity` points per second and keeps `rate` of it each millisecond.
    public init(velocity: Double, rate: Double) {
        self.velocity = velocity
        self.rate = rate
    }

    /// The speed, in points per second, below which a glide is finished: one point a second, where the distance
    /// left to travel is half a point at UIKit's rate.
    public static let finishedBelow: Double = 1

    /// The distance travelled `time` seconds after the glide began, in points, signed like `velocity`.
    public func offset(at time: Double) -> Double {
        let time = max(time, 0)
        guard velocity != 0, rate > 0 else { return 0 }
        if rate == 1 { return velocity * time }   // no deceleration: a straight line
        guard rate < 1 else { return 0 }
        if time.isInfinite { return -velocity / 1000 / log(rate) }
        return velocity / 1000 * (pow(rate, time * 1000) - 1) / log(rate)
    }

    /// The velocity `time` seconds after the glide began, in points per second.
    public func velocity(at time: Double) -> Double {
        guard rate > 0, rate <= 1 else { return 0 }
        return velocity * pow(rate, max(time, 0) * 1000)
    }

    /// Whether the glide has slowed below `finishedBelow` (1 point per second) at `time`.
    public func isFinished(at time: Double) -> Bool {
        abs(velocity(at: time)) < Self.finishedBelow
    }
}

/// How far a drag past the end of the content moves it: UIKit's rubber band. The result grows with `excess`
/// but stays below `dimension`, and is signed like `excess`; `coefficient` 0.55 is UIKit's.
///
/// `(1 - 1 / (excess * coefficient / dimension + 1)) * dimension` for a positive excess.
public func rubberBand(_ excess: Double, dimension: Double, coefficient: Double = 0.55) -> Double {
    guard excess != 0, dimension > 0 else { return 0 }
    let magnitude = abs(excess)
    let banded = (1 - 1 / (magnitude * coefficient / dimension + 1)) * dimension
    return excess < 0 ? -banded : banded
}
