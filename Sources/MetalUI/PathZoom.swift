import Foundation
import MetalUICore
import MetalUIPath
import MetalUIPrimitives
import MetalUIScene

// Path zoom (ruling prefix `PZ-`, `docs/superpowers/2026-11-29-path-zoom-decisions.md`, divergence 251): a path or stroke under a
// flattening effect (`scaleEffect`, a uniform scale) is rasterized on the same 2^(1/8) ladder text uses (`TZ-A`) and drawn resampled by
// at most 4.4 %, so a zoom step inside one rung rasterizes and tints nothing. It is applied where the raster is made
// (`Frame.pathImage`, which `insertIntoScene` calls), as text's is. Exact at a rung scale and with no effect.

/// The raster scale ladder of paths (`PZ-A`).
enum PathZoom {
    /// A path's rung under a zoom `f`: the raster is made at `2^(n/8)` and drawn `r = f / k` times its size.
    struct Ladder: Equatable {
        /// The rung, `n` in `2^(n/8)`.
        let n: Int
        /// The raster scale, `2^(n/8)` (the text ladder's `TextZoom.scale(ofRung:)`).
        let k: Double
        /// The resample factor `f / k`, within `2^±(1/16)` of 1.
        let r: Double
    }

    /// How far from 1 a resample factor may be and still take the exact arm: a scale that is a rung up to rounding
    /// (an effect composed from `2` as `2.0000000000000004`) is not a resample.
    static let exactTolerance = 1e-9

    /// `f`, the flattening scale `local` carries over the device scale, when the map is a similarity (`b = c = 0`,
    /// `a = d > 0`) and `f` is not exactly 1; `nil` otherwise. The common no-effect path reads this and stops.
    static func scale(of local: Affine2D, scaleFactor: Double) -> Double? {
        guard scaleFactor > 0, local.b == 0, local.c == 0, local.a == local.d, local.a > 0, local.a.isFinite else { return nil }
        let f = local.a / scaleFactor
        return f == 1 ? nil : f
    }

    /// The ladder for a zoom `f`, or `nil` when `f` sits on a rung (the exact arm draws it, byte for byte as without a ladder).
    static func ladder(f: Double) -> Ladder? {
        let n = TextZoom.rung(f)
        let k = TextZoom.scale(ofRung: n)
        let r = f / k
        return abs(r - 1) < exactTolerance ? nil : Ladder(n: n, k: k, r: r)
    }

    /// The ladder `local` draws on, or `nil` for the exact arm (`PZ-A`).
    static func ladder(for local: Affine2D, scaleFactor: Double) -> Ladder? {
        scale(of: local, scaleFactor: scaleFactor).flatMap { ladder(f: $0) }
    }
}
