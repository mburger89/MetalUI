import Foundation
import Testing
import Observation
import MetalUICore
import MetalUILayout
import MetalUIScene
import MetalUITesting
@testable import MetalUI

// Record 545: a record made while a nested occurrence replayed inside a crossing clip is a fallback record (`FS-Z`); the
// verify run paints the nested one afresh and records the canonical form. The comparison reads what both hold, and still
// traps when the drawing differs.

@Observable @MainActor private final class TitleModel { var width: Float = 30 }

/// Not observed: a write changes what a fresh paint draws and invalidates nothing.
@MainActor private final class Tint { var blue = false }

private struct TintedBar: Element {
    let width: Float
    let tint: Tint
    var elementID: ElementID? { nil }

    func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (LayoutNodeID, Void) {
        let width = Double(width)
        return (pass.requestNativeLeaf { _ in LayoutMeasurement(size: SizeD(width: width, height: 30)) }.layoutNodeID, ())
    }

    func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Void, pass: inout PrepaintPass) {}

    func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Void, prepaint: inout Void, pass: inout PaintPass) {
        pass.fill(bounds, color: Hsla(h: tint.blue ? 0.6 : 0, s: 1, l: 0.5, a: 1))
    }
}

private struct LabelledField: Component, @MainActor Equatable {
    let kind: Int
    var content: some ElementGroup {
        HStack(spacing: 0) {
            switch kind {
            case 0: Text(verbatim: "Goal")
            case 1: TextField("Goal", text: Binding(get: { "Ship" }, set: { _ in })).frame(width: Pixels(60))
            case 2: Button("Go") {}
            default: Box().frame(width: Pixels(20), height: Pixels(10)).background(Color.blue).clipped().cornerRadius(Pixels(3))
            }
            Box().frame(width: Pixels(10), height: Pixels(10)).background(Color.blue)
        }
    }
    static func == (l: LabelledField, r: LabelledField) -> Bool { l.kind == r.kind }
}

private struct RoundedCard: Component, @MainActor Equatable {
    let model: TitleModel
    let tint: Tint
    let kind: Int
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: 0) {
            TintedBar(width: model.width, tint: tint)
            // A clip over the card's bottom corners: it crosses them, and the child paints inside its scope.
            VStack(alignment: .leading, spacing: 0) { LabelledField(kind: kind).equatable() }
                .frame(width: Pixels(100), height: Pixels(30), alignment: .topLeading)
                .clipped()
        }
        .frame(width: Pixels(100), height: Pixels(60), alignment: .topLeading)
        .cornerRadius(Pixels(18))
    }
    static func == (l: RoundedCard, r: RoundedCard) -> Bool { l.model === r.model && l.kind == r.kind }
}

/// Settles the card, writes what it read (the child replays inside the card's clip), and redraws. `true` when the card
/// was left with a fallback record.
@MainActor private func drawCard(kind: Int, tint: Tint, change: @MainActor () -> Void = {}) async -> Bool {
    let model = TitleModel()
    guard let window = try? TestWindow(size: Size(width: Pixels(100), height: Pixels(60)), content: {
        VStack(spacing: 0) { RoundedCard(model: model, tint: tint, kind: kind).equatable() }
    }) else { return false }
    for _ in 0..<4 { window.window.setNeedsRedraw(); window.tick() }
    model.width = 50
    for _ in 0..<4 { await Task.yield() }
    window.tick()
    for _ in 0..<3 { window.window.setNeedsRedraw(); window.tick() }
    let fallback = window.window.stateTable.contentMemos.allEntries.contains { $0.record?.fallback == true }
    change()
    window.window.setNeedsRedraw()
    window.tick()
    return fallback
}

@Test @MainActor func aRecordMadeOverAReplayedChildInsideACrossingClipVerifies() async {
    await #expect(processExitsWith: .success) {
        setenv("METALUI_VERIFY_RETAINED", "1", 1)
        await MainActor.run {}
        for kind in 0..<4 {
            let fallback = await drawCard(kind: kind, tint: Tint())
            precondition(kind != 0 || fallback, "kind \(kind) left no fallback record")
        }
    }
}

@Test @MainActor func aFallbackRecordThatDiffersStillTraps() async {
    let result = await #expect(processExitsWith: .failure, observing: [\.standardErrorContent]) {
        setenv("METALUI_VERIFY_RETAINED", "1", 1)
        let tint = await Tint()
        let fallback = await drawCard(kind: 0, tint: tint, change: { tint.blue = true })
        print("no trap, fallback \(fallback)")
    }
    let stderr = String(decoding: result?.standardErrorContent ?? [], as: UTF8.self)
    #expect(stderr.contains("replay differs from a fresh run") && stderr.contains("final primitive"), "\(stderr.suffix(600))")
}
