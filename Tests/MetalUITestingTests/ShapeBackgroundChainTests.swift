import Foundation
@testable import MetalUI
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Testing

// A shape background on a legacy element keeps the chain open (ruling `TE-AY`, record 506; MetalFlow gap): after
// `Text(..).padding(..).background(color, in: Capsule())` every modifier SwiftUI allows follows. Cause: `BackgroundModifier`
// over a legacy primary was an `Element` of neither vocabulary. The fix is `StyledElement.background(_:in:)`, which adopts
// the receiver as `LegacyContent`. Mutations: the six forms removed from `ClipShape.swift` (the file stops compiling at
// the guards and every test goes red); `LegacyContent(self)` replaced by `self`-based forms (same).

private let warn = Color(red: 0.8, green: 0.6, blue: 0.1)
private let muted = Color(red: 0.5, green: 0.5, blue: 0.5)
private let red = Color(red: 1, green: 0, blue: 0)

private enum Palette {
    static let text = Color(red: 0.9, green: 0.9, blue: 0.9)
    static let body = Color(red: 0.7, green: 0.7, blue: 0.7)
    static let ok = Color(red: 0.2, green: 0.8, blue: 0.2)
    static let warn = Color(red: 0.8, green: 0.6, blue: 0.1)
    static let muted = Color(red: 0.5, green: 0.5, blue: 0.5)
}

@MainActor
private final class Taps { var count = 0 }

/// Every shape and fill form, then every kind of modifier after it: the compile guard (`MetalFlow`'s chains).
@MainActor
private struct ChainGuards {
    @ElementBuilder var forms: some ElementGroup {
        Text("a").padding(.horizontal, Pixels(6)).background(Palette.warn, in: Capsule()).accessibilityIdentifier("x")
        Text("b").padding(Pixels(6)).background(Palette.warn, in: RoundedRectangle(cornerRadius: Pixels(4))).onTapGesture {}
        Text("c").padding(Pixels(6)).background(Palette.warn, in: Circle()).overlay { Box() }
        Text("d").background(warn, in: Capsule()).padding(Pixels(2)).opacity(0.5).clipShape(Capsule())
        Text("e").background(.accent, in: Capsule()).accessibilityLabel("l").help("h").onHover { _ in }
        Text("f").background(in: Capsule()).id("q")
        Text("g").background(LinearGradient(colors: [warn, muted], startPoint: .top, endPoint: .bottom), in: Capsule())
            .onTapGesture {}
        Text("h").background(.regularMaterial, in: Capsule()).accessibilityIdentifier("m")
        Text("i").padding(Pixels(6)).background(warn, in: Capsule()).background(muted, in: Circle()).frame(width: Pixels(40))
        Box().background(warn, in: Capsule()).accessibilityIdentifier("x").onTapGesture {}
        Text("j").background(warn, in: Capsule()).accessibilityIdentifier("x").onTapGesture {}.overlay { Box() }
    }

    /// Item 4: MetalFlow's ternaries, in the shapes `CandidateCard` and `DiffViewer` write them.
    @ElementBuilder func ternaries(_ index: Int, _ selected: Int, _ outcome: Int) -> some ElementGroup {
        Row {
            Text(verbatim: "path").font(.system(size: 12))
                .foregroundColor(index == selected ? Palette.text : Palette.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "+1").font(.system(size: 12)).foregroundColor(Palette.ok)
            Text("o").foregroundColor(outcome == 1 ? Palette.ok : outcome == 2 ? Palette.muted : Palette.warn)
            Text("p").foregroundStyle(index == selected ? Palette.text : Palette.body)
        }
    }
}

@MainActor
private func window(_ taps: Taps, chained: Bool) throws -> TestWindow {
    let size = Size(width: Pixels(300), height: Pixels(200))
    return try TestWindow(size: size, textSystem: harnessTextSystem) {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            if chained {
                Text("Needs you 3").padding(.horizontal, Pixels(8))
                    .background(warn, in: Capsule())
                    .accessibilityIdentifier("pill")
                    .onTapGesture { taps.count += 1 }
                    .overlay(alignment: .topLeading) { red.frame(width: Pixels(5), height: Pixels(5)) }
            } else {
                Text("Needs you 3").padding(.horizontal, Pixels(8))
                    .background(warn, in: Capsule())
            }
        }
    }
}

@MainActor private func fills(_ w: TestWindow, _ color: Color) -> [MUIRect] {
    w.allRects.filter { abs($0.background.a - 1) < 0.01 && $0.background.s > 0.3 && $0.background.h > 0.05 && $0.background.h < 0.2 }
}

@MainActor
struct ShapeBackgroundChainTests {
    @Test func theChainsCompileAndBuild() {
        let g = ChainGuards()
        _ = g.forms
        _ = g.ternaries(0, 0, 1)
    }

    /// The tap, the identifier and the overlay take effect after the shape background, and the capsule still draws under
    /// the text at the same place as without the chain.
    @Test func theTapTheIdentifierAndTheOverlayTakeEffectAndTheBackgroundStillDraws() throws {
        let taps = Taps()
        let plain = try window(Taps(), chained: false)
        let chained = try window(taps, chained: true)
        for w in [plain, chained] { for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() } }

        let pill = try chained.element(identifier: "pill")
        try chained.click(pill)
        #expect(taps.count == 1, "the tap after the shape background")

        let a = fills(plain, warn), b = fills(chained, warn)
        #expect(a.count == 1 && b.count == 1, "one capsule fill each: \(a.count), \(b.count)")
        if let x = a.first, let y = b.first {
            #expect(x.bounds.origin.x == y.bounds.origin.x && x.bounds.origin.y == y.bounds.origin.y)
            #expect(x.bounds.size.width == y.bounds.size.width && x.bounds.size.height == y.bounds.size.height)
        }
        let reds = chained.allRects.filter { $0.background.s > 0.9 && $0.background.a > 0.3 && $0.background.h < 0.02 }
        #expect(reds.count == 1, "the overlay's red square: \(reds.count)")
        #expect(!plain.allRects.contains { $0.background.s > 0.9 && $0.background.h < 0.02 })
    }
}

// MARK: - The cost of a legacy shape background (record 506)
//
// Every legacy `.background(c, in: shape)` now resolves to the `StyledElement` form and goes through `LegacyContent`. The control
// is the same tree written with `.background { shape.fill(c) }`, which is the unchanged `ElementGroup` path (the old return type
// `BackgroundModifier<Self, ShapeView<S>>`), in the same process; master's numbers for the control's shape are in the record.

private let costRed = Color(red: 1, green: 0, blue: 0)

private struct ShapeBackgroundCostApp: Component {
    @State var n = 0
    let control: Bool

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(2)) {
            Button("t\(n)") { n += 1 }
            ForEach(0..<5, id: \.self) { i in
                if control {
                    Text("x\(i)").padding(Pixels(4)).background { Capsule().fill(costRed) }
                    Box().frame(width: Pixels(40), height: Pixels(20)).background { RoundedRectangle(cornerRadius: Pixels(4)).fill(costRed) }
                } else {
                    Text("x\(i)").padding(Pixels(4)).background(costRed, in: Capsule())
                    Box().frame(width: Pixels(40), height: Pixels(20)).background(costRed, in: RoundedRectangle(cornerRadius: Pixels(4)))
                }
            }
        }
    }
}

#if canImport(Darwin)
@MainActor
private func costNumbers(control: Bool) throws -> (idleRequests: Int, idle: Int, changedRequests: Int, changed: Int) {
    let w = try TestWindow(size: Size(width: Pixels(300), height: Pixels(400)), textSystem: harnessTextSystem) {
        VStack { ShapeBackgroundCostApp(control: control) }
    }
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    w.window.setNeedsRedraw()
    let idle = try #require(countAllocations { w.tick() })
    let idleRequests = w.lastFrameWork.elementRequests
    w.click(at: Point(x: Pixels(10), y: Pixels(10)))
    w.window.setNeedsRedraw()
    let changed = try #require(countAllocations { w.tick() })
    return (idleRequests, idle, w.lastFrameWork.elementRequests, changed)
}

extension ShapeBackgroundChainTests {
    /// **Cost.** Five legacy `Text` capsules and five `Box` rounded rectangles in a `VStack`: an idle frame and a frame after a
    /// state change cost the element requests of the unchanged `ElementGroup` form exactly and no more allocations.
    @Test func aLegacyShapeBackgroundCostsWhatTheElementGroupFormCosts() throws {
        let new = try costNumbers(control: false)
        let old = try costNumbers(control: true)
        print("SBC new \(new) control \(old)")
        #expect(new.idleRequests == old.idleRequests && new.changedRequests == old.changedRequests, "\(new) against \(old)")
        #expect(new.idle <= old.idle && new.changed <= old.changed, "\(new) against \(old)")
        // Master `90fa8285`'s numbers, measured in a detached worktree under `SWIFT_DETERMINISTIC_HASHING=1`: 44 requests and 2911 / 2916 allocations.
        // Allocations are compared with the same-process control only: CI's runner counts differently (record 501).
        #expect(new.idleRequests == 44 && new.changedRequests == 44, "\(new)")
    }
}
#endif
