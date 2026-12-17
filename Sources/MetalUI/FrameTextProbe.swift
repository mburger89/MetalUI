import MetalUICore
import MetalUITextSystem

// Where a point the paint is placing now lands in the window (`HT-AG`): the harness's `drawnText(in:)` attributes a run by it.
// Read only while a test has a text sink installed; a shipped app never calls it.

extension Frame {
    /// The window-space device-pixel position of the point `(x, y)` a text run places now, **after** the translation in force
    /// (`activeOffset`) and every open effect scope the way ``processScopes(_:from:depth:closing:)`` maps a primitive that reaches the
    /// scene: a flattening effect (a translation with a uniform positive scale: `.offset`, `.scaleEffect`) moves the point on
    /// the CPU, any other (a rotation, a 3D or projective effect) composes onto a transform record the scene applies, which is
    /// applied here. Shadow, blur, composite and fade scopes do not move content; a `Deferred`'s content is not moved by the
    /// effects outside it. `nil` when the map is degenerate or the point lands behind the eye: the run draws nothing.
    func windowPosition(x: Int, y: Int) -> (x: Float, y: Float)? {
        let offset = activeOffset
        var px = Float(x) + offset.x.value * scaleFactor
        var py = Float(y) + offset.y.value * scaleFactor
        var composed: Homography2D?
        var pastBarrier = false
        var index = paintScopes.count
        while index > 0 {
            index -= 1
            let scope = paintScopes[index]
            if scope.suspended { continue }
            if scope.kind == .barrier { pastBarrier = true; continue }
            if pastBarrier, scope.kind == .effect || scope.kind == .shadow || scope.kind == .blur || scope.kind == .composite { continue }
            if scope.kind == .composite || scope.shadow != nil || scope.blur != nil { continue }
            guard !scope.effect.isIdentity else { continue }
            let map = scope.effect.homography
            if composed == nil, scope.flattens {
                let mapped = scope.effect.map(MUIBounds(origin: MUIPoint(x: px, y: py), size: MUISize(width: 0, height: 0)))
                px = mapped.origin.x
                py = mapped.origin.y
            } else {
                composed = composed.map { map.concatenating($0) } ?? map
            }
        }
        guard let composed else { return (px, py) }
        guard let mapped = composed.apply(Double(px), Double(py)) else { return nil }
        return (Float(mapped.x), Float(mapped.y))
    }
}
