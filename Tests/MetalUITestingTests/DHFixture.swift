import Foundation
import MetalUI
#if os(macOS)
import Metal
#endif
import MetalUIPlatform
import MetalUIScene
import MetalUITesting
import Testing

// `FS-AB` (record 453, MetalCreator gap DH-a): the fixture of the effect-clip pins. A canvas: a gray `Color` under an `.overlay(.topLeading)` of
// 40 `.equatable()` layers (stroked shapes under an inner `.offset`, a `Text`, `.opacity(1)`) inside a flattening `.offset(x: 24, y: -16)`, the
// whole `.clipped()`; beside it an inspector of 20-point rows. A **press** (`side.model.n`) gives the inspector one more row and the canvas's frame
// 20 points more height: the clip the effect opens under grows while every layer's rect stays where it was. Counts only (`FrameWork`), never time.

/// What the canvas holds besides the 40 plain layers: each variant separates one refusal or one carry of `FS-AB`.
enum DHKind: String, CaseIterable, CustomStringConvertible, Sendable {
    case plain
    /// Layers hold buttons and the canvas takes hits: hitboxes under the effect, one of them in the strip a growing clip reveals.
    case hit
    /// A spinner just past the old bottom edge: culled by the clip, so its record holds no `activeAnimation` (`FS-AB`'s culling flag).
    case spinner
    /// A `MetalView` just past the old bottom edge: its surface is culled by the clip (`drawSurface`).
    case surface
    /// A disabled control in the canvas: a chrome blocker registered with the clip verbatim.
    case disabled
    /// A `.rotationEffect` around the layers: the outer effect does not flatten.
    case rotated
    /// One more occurrence, as large as the canvas, holding a clip of its own that is exactly the canvas's clip in device pixels (the old entry mask) and a
    /// box taller than it: a leaf read **inside** the occurrence carries a mask equal to the entry's, and must keep it.
    case innerClip
    /// A spinner on a canvas that does not grow, beside one that does: the culling flag only changes what a clip change may carry.
    var description: String { rawValue }
}

struct DHLayer: Component, @MainActor Equatable {
    let k: Int
    let log: HarnessLog
    var kind: DHKind = .plain
    var content: some ElementGroup {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Pixels(4)).stroke(Color(red: 0.2, green: 0.4 + Double(k % 8) * 0.07, blue: 0.8), lineWidth: Pixels(2))
                    .frame(width: Pixels(40), height: Pixels(22))
                Circle().stroke(Color(red: 0.9, green: 0.4, blue: 0.2), lineWidth: Pixels(2)).frame(width: Pixels(14), height: Pixels(14))
            }
            .offset(x: Pixels(2), y: Pixels(2))
            Text("L\(k)").frame(width: Pixels(30), height: Pixels(12)).offset(x: Pixels(4), y: Pixels(26))
            if kind == .hit {
                Button("b\(k)") { log.add("b\(k)") }.accessibilityLabel("b\(k)").frame(width: Pixels(20), height: Pixels(14))
                    .offset(x: Pixels(36), y: Pixels(24))
            }
        }
        .frame(width: Pixels(56), height: Pixels(40), alignment: .topLeading)
        .opacity(1)
    }
    static func == (l: DHLayer, r: DHLayer) -> Bool { l.k == r.k && l.log === r.log && l.kind == r.kind }
}

/// The layer that straddles the old bottom edge (`fixed`: 380 to 410 in the canvas, so 400 to 410 is revealed by one press).
/// An occurrence at the canvas's origin whose own clip is `500 x 400`, the canvas's clip before a press (`DHKind.innerClip`).
struct DHBig: Component, @MainActor Equatable {
    var content: some ElementGroup {
        Box().frame(width: Pixels(500), height: Pixels(430)).background(Color(red: 0.1, green: 0.7, blue: 0.3))
            .frame(width: Pixels(500), height: Pixels(400), alignment: .topLeading).clipped()
    }
    static func == (l: DHBig, r: DHBig) -> Bool { true }
}

/// An occurrence around the edge layer, so a record nested in a record exists (the culling mark must travel outward). `tick` changes it alone.
struct DHShell: Component, @MainActor Equatable {
    let tick: String
    let log: HarnessLog
    var kind: DHKind = .plain
    var content: some ElementGroup { DHEdge(log: log, kind: kind).equatable() }
    static func == (l: DHShell, r: DHShell) -> Bool { l.tick == r.tick && l.log === r.log && l.kind == r.kind }
}

struct DHEdge: Component, @MainActor Equatable {
    let log: HarnessLog
    var kind: DHKind = .plain
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: 0) {
            Box().frame(width: Pixels(60), height: Pixels(20)).background(Color(red: 0.8, green: 0.2, blue: 0.2))
            switch kind {
            case .spinner: ProgressView().frame(width: Pixels(10), height: Pixels(10))
            case .surface:
                #if os(macOS)
                MetalView(redraw: .onDemand) { _ in }.frame(width: Pixels(60), height: Pixels(10))
                #else
                Text("surface").frame(width: Pixels(60), height: Pixels(10))
                #endif
            case .disabled: Button("off") { log.add("off") }.accessibilityLabel("off").disabled(true).frame(width: Pixels(60), height: Pixels(10))
            case .hit: Button("edge") { log.add("edge") }.accessibilityLabel("edge").frame(width: Pixels(60), height: Pixels(10))
            default: Text("edge").frame(width: Pixels(60), height: Pixels(10))
            }
        }
        .frame(width: Pixels(60), height: Pixels(30), alignment: .topLeading)
    }
    static func == (l: DHEdge, r: DHEdge) -> Bool { l.log === r.log && l.kind == r.kind }
}

struct DHCanvas: Component {
    let side: RPSide
    var kind: DHKind = .plain
    /// Whether the layers sit inside a flattening `.offset` (the default) or directly in the clipped canvas (the entry clip of the record is then the window's own).
    var effect = true
    /// No plain layers: only the edge occurrence (and `DHBig` for `.innerClip`), so nothing else refuses a move (`FS-Y`'s zero-move path, the layers' inner `.offset` is an inner scope).
    var bare = false
    var content: some ElementGroup {
        let log = side.log
        let height = Pixels(400 + 20 * Float(side.model.n))
        let layers = ZStack(alignment: .topLeading) {
            if kind == .innerClip { DHBig().equatable() }
            if !bare { VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(0..<5), id: \.self) { r in
                    HStack(spacing: 4) {
                        ForEach(Array(0..<8), id: \.self) { c in DHLayer(k: r * 8 + c, log: log, kind: kind).equatable() }
                    }
                }
            } }
            ZStack(alignment: .topLeading) { DHShell(tick: side.inputs.text, log: log, kind: kind).equatable() }.padding(Edges(top: Pixels(396), right: Pixels(0), bottom: Pixels(0), left: Pixels(8)))
        }
        Color.gray.frame(width: Pixels(500), height: height)
            .overlay(alignment: .topLeading) {
                if kind == .rotated {
                    layers.rotationEffect(.degrees(1), anchor: .topLeading).offset(x: Pixels(24), y: Pixels(-16))
                } else if effect {
                    layers.offset(x: Pixels(24), y: Pixels(-16)).allowsHitTesting(kind == .hit || kind == .disabled)
                } else {
                    layers.allowsHitTesting(kind == .hit || kind == .disabled)
                }
            }
            .clipped()
    }
}

struct DHRoot: Component {
    let side: RPSide
    var kind: DHKind = .plain
    var effect = true
    var bare = false
    var content: some ElementGroup {
        HStack(alignment: .top, spacing: 0) {
            // A sibling to the left whose width is `side.inputs.offset`: the canvas moves with it, its clip with the canvas.
            Box().frame(width: Pixels(side.inputs.offset), height: Pixels(10))
            DHCanvas(side: side, kind: kind, effect: effect, bare: bare)
            VStack(spacing: 0) {
                ForEach(Array(0..<(20 + side.model.n)), id: \.self) { r in
                    Text("row \(r)").frame(width: Pixels(120), height: Pixels(20))
                }
            }
        }
    }
}

@MainActor func dhPair(kind: DHKind = .plain, effect: Bool = true, bare: Bool = false, scale: Float = 2, warm: Int = 6, accessibility: Bool = true,
                       graft: Bool = true, rows: Int = 0) throws -> RPPair<some Element> {
    let pair = try RPPair(size: sz(660, 460), scale: scale, warm: 0, accessibility: accessibility, graft: graft) { side in
        VStack(spacing: 0) { DHRoot(side: side, kind: kind, effect: effect, bare: bare) }.frame(width: Pixels(660), height: Pixels(460), alignment: .topLeading)
    }
    pair.onSide.model.n = rows; pair.offSide.model.n = rows
    for _ in 0..<warm { pair.redraw() }
    for w in [pair.on, pair.off] { w.window.focus(nil) }
    pair.redraw(); pair.redraw()
    pair.frames = []
    pair.work = FrameWork()
    return pair
}

/// Moves the canvas right by `width` points (a sibling to its left), settles and draws one frame on each side.
@MainActor func dhShift(_ pair: RPPair<some Element>, to width: Float) async {
    pair.onSide.inputs.offset = width; pair.offSide.inputs.offset = width
    await rsSettle()
    pair.redraw()
}

/// Gives both sides `rows` presses, settles and draws one frame on each.
@MainActor func dhPress(_ pair: RPPair<some Element>, to rows: Int) async {
    pair.onSide.model.n = rows; pair.offSide.model.n = rows
    await rsSettle()
    pair.redraw()
}
