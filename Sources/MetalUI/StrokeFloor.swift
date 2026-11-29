// The minimum on-screen line width (ruling `PZ-E`, record 450): MetalUI's own, not SwiftUI's.

extension ElementGroup {
    /// Keeps the strokes of paths below at least `width` points wide on screen, whatever scale they are drawn at.
    ///
    /// A stroke's width is in path units, so `scaleEffect(0.5)` halves it; a hairline that must stay visible would
    /// vanish. With a minimum set, a stroke draws `max(width * scale, width)` wide: its authored width times its scale,
    /// raised to this floor. **It is a floor, not a non-scaling stroke**: a stroke wider than the minimum scales as in
    /// SwiftUI. A stroke under a zoom is rasterized on the path ladder (`PZ-A`) and the floor is resolved at the rung's
    /// scale, so it holds to within the ladder's 4.4 % resample and a stroke hits its raster throughout a rung. A path
    /// stroked under a minimum is always rasterized on the CPU (a built-in shape's SDF band has no floor). 0, the default,
    /// leaves every stroke as without the modifier. MetalUI-only (SwiftUI has no way for a shape to know its scale;
    /// SVG's `vector-effect` is the precedent).
    public func minimumScreenLineWidth(_ width: Pixels) -> EnvironmentScope<Self> {
        environment(\.minimumScreenLineWidth, width)
    }
}
