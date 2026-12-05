import MetalUICore
import MetalUIPath
import MetalUIScene

/// The checkbox checkmark's raster (`BY-Q`, record 466): the stroke SwiftUI draws, rasterized once into a small
/// texture and drawn as one image quad, so a checked box costs a dictionary probe per frame instead of building and
/// keying a path (measured: 60 allocations a box on a rebuilt frame as a `Path`, a few as this).
///
/// The stroke is probe `swiftui-checkbox-checkmark.swift`'s fit on SwiftUI's 16-point box, (4.05, 8.73), (6.81, 11.99),
/// (11.69, 4.82), width 2.13, round caps and joins, scaled to the box's device size and mirrored for right-to-left.
/// The texture is made at the window's scale, so under a `scaleEffect` it is resampled like any image.
///
/// **Bounded:** at most `limit` textures (about 3 KB each at 2x) are held, keyed by scale, colour and direction; one more
/// clears them all. A window uses two or three (key, not key, disabled), so the clear is a theme-and-scale-churn guard.
@MainActor
enum CheckmarkImage {
    /// A checkmark's texture and where it sits in the box, in device pixels from the box's top left.
    struct Entry {
        let texture: ImageTexture
        let x: Int, y: Int, width: Int, height: Int
    }

    private struct Key: Hashable {
        var side: Int
        var h: UInt32, s: UInt32, l: UInt32, a: UInt32
        var mirrored: Bool
    }

    /// The most textures held at once.
    static let limit = 16
    private static var entries: [Key: Entry] = [:]
    /// Textures rasterized since the process began: the cost test's counter (a repeat frame makes none).
    private(set) static var rasterizations = 0

    /// The box's measure: the 16-point box the numbers were taken on.
    private static let reference: Double = 16

    /// The checkmark for a `side`-point box at `scale`, in `color`; `nil` when the box is too small to show one.
    static func entry(side: Float, scale: Float, color: Hsla, mirrored: Bool) -> Entry? {
        let device = Int((side * scale).rounded())
        guard device >= 2 else { return nil }
        let key = Key(side: device, h: color.h.bitPattern, s: color.s.bitPattern, l: color.l.bitPattern,
                      a: color.a.bitPattern, mirrored: mirrored)
        if let held = entries[key] { return held }
        let unit = Double(device) / reference
        func point(_ x: Double, _ y: Double) -> Point<Pixels> {
            Point(x: Pixels(Float(mirrored ? reference - x : x)), y: Pixels(Float(y)))
        }
        let path = Path { path in
            path.move(to: point(4.05, 8.73))
            path.addLine(to: point(6.81, 11.99))
            path.addLine(to: point(11.69, 4.82))
        }
        let style = StrokeStyle(lineWidth: Pixels(Float(2.13)), lineCap: .round, lineJoin: .round)
        var rasterizer = CoverageRasterizer()
        let mask = PathRaster.stroke(path.storage, style: style.parameters,
                                     transform: PathAffine(a: unit, b: 0, c: 0, d: unit, tx: 0, ty: 0),
                                     clip: RasterRect(x: 0, y: 0, width: device, height: device), rasterizer: &rasterizer)
        guard !mask.rect.isEmpty else { return nil }
        if entries.count >= limit { entries.removeAll(keepingCapacity: true) }
        rasterizations += 1
        let made = Entry(texture: RasterCache.tint(mask, color: color), x: mask.rect.x, y: mask.rect.y,
                         width: mask.rect.width, height: mask.rect.height)
        entries[key] = made
        return made
    }

    /// The textures held (test hook).
    static var held: Int { entries.count }
}
