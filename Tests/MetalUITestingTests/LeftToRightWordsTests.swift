import Foundation
@testable import MetalUI
import MetalUIPlatform
import MetalUITesting
import Observation
import Testing
#if canImport(CoreText)
import MetalUIText
#endif

// `.leftToRightWords(_:)` through a window (ruling TE-BA, record 536): it changes where words are drawn and nothing a
// person can take out of the window — the copied string, the selection and the accessibility tree are the same.

private let command = "rm א /b ב 12"
private let controlled = "rm \u{202E}abc א \u{2068}12"

@MainActor @Observable private final class OrderModel { var on = false }

@MainActor private func window(_ string: String, on: Bool) throws -> TestWindow {
    try harnessWindow(size: sz(400, 300), scaleFactor: 2) {
        Column {
            Text(string).textSelection(.enabled).leftToRightWords(on)
        }
    }
}

@MainActor private func press(_ w: TestWindow) async throws -> SelectableTextGeometry {
    let region = try #require(w.window.lastSelectableRegions.first)
    let box = w.window.lastHitboxes[region.hitbox].bounds
    w.click(at: pt(box.origin.x.value + 1, box.origin.y.value + 8))
    try await w.runUntilIdle()
    w.tick()
    return try #require(w.window.textSelectionSession?.geometry)
}

/// The window point of grapheme boundary `boundary` of the pressed one-line `Text`.
@MainActor private func point(_ w: TestWindow, _ boundary: Int) throws -> Point<Pixels> {
    let region = try #require(w.window.lastSelectableRegions.first)
    let box = w.window.lastHitboxes[region.hitbox].bounds
    let line = try #require(w.window.textSelectionSession?.geometry?.lines.first)
    return pt(box.origin.x.value + Float(line.originX + line.offsets[boundary]),
              box.origin.y.value + Float(line.top + line.height / 2))
}

/// 1 — a drag over a range and ⌘A copy the same bytes, and leave the same selection indices, with the option on and off:
/// the string is never edited. **Mutation:** the element handing the shaped copy to the selection.
@Test(arguments: [command, controlled]) @MainActor
private func copyAndSelectionAreTheStringsBytesEitherWay(_ string: String) async throws {
    var copies: [[[UInt8]]] = [], ranges: [[Range<Int>]] = []
    for on in [false, true] {
        let w = try window(string, on: on)
        _ = try await press(w)
        var copied: [[UInt8]] = [], selected: [Range<Int>] = []
        for (lower, upper) in [(0, 2), (0, string.count), (string.count - 2, string.count)] {
            w.drag(from: try point(w, lower), to: try point(w, upper))
            try await w.runUntilIdle()
            selected.append(try #require(w.window.textSelectionSession).selection)
            w.platformWindow.clipboard = nil
            w.typeKey("c", modifierFlags: .primary)
            copied.append(Array((w.platformWindow.clipboard ?? "").utf8))
        }
        w.typeKey("a", modifierFlags: .primary)
        w.platformWindow.clipboard = nil
        w.typeKey("c", modifierFlags: .primary)
        #expect(Array((w.platformWindow.clipboard ?? "").utf8) == Array(string.utf8), "select all, option \(on)")
        copies.append(copied)
        ranges.append(selected)
    }
    #expect(copies[0] == copies[1], "\(copies)")
    #expect(ranges[0] == ranges[1], "\(ranges)")
    #expect(!copies[0].contains([]), "every drag selected something: \(copies[0])")
}

/// 2 — the accessibility tree, strings and frames, is the same. **Mutation:** as 1, for the record's label.
@Test(arguments: [command, controlled]) @MainActor
private func theAccessibilityTreeIsTheSameEitherWay(_ string: String) async throws {
    var trees: [AccessibilityTree] = []
    for on in [false, true] {
        let w = try harnessWindow(size: sz(400, 300), options: .init(accessibilityClientActive: true)) {
            Column { Text(string).accessibilityIdentifier("command").leftToRightWords(on) }
        }
        try await w.runUntilIdle()
        trees.append(try w.accessibilityTree)
    }
    #expect(trees[0] == trees[1])
    let node = try #require(trees[1].nodes.values.first { $0.identifier == "command" })
    let text = [node.label, node.value].compactMap { $0 }.joined()
    #expect(Array(text.utf8) == Array(string.utf8), "\(text.debugDescription)")
}

/// The x of each drawn glyph of the window's last frame, in draw order.
@MainActor private func glyphXs(_ w: TestWindow) -> [Float] {
    w.scene.glyphs.map(\.bounds.origin.x)
}

@MainActor private func moves(_ name: String, _ make: @escaping @MainActor (Bool) -> some Element) async throws {
    let model = OrderModel()
    let w = try harnessWindow(size: sz(400, 300)) { make(model.on) }
    try await w.runUntilIdle()
    let off = glyphXs(w)
    model.on = true
    try await w.runUntilIdle()
    #expect(glyphXs(w) != off, "\(name)")
    model.on = false
    try await w.runUntilIdle()
    #expect(glyphXs(w) == off, "\(name): back")
}

/// 3 — the value reaches the drawing: a plain, a concatenated and a proposal text each move when it is written, a change
/// redraws, and the nearest writer wins. **Mutations:** `resolveTextStyle`, the rich path's options or the leaf key
/// dropping the value.
@Test @MainActor func theValueReachesEveryTextAndAChangeRedraws() async throws {
    try await moves("Text") { on in Column { Text(command) }.leftToRightWords(on) }
    try await moves("concatenated") { on in Column { Text("rm א ").bold() + Text("/b ב 12") }.leftToRightWords(on) }
    try await moves("ProposalText") { on in VStack { ProposalText(command) }.leftToRightWords(on) }
    try await moves("wrapped") { on in Column { Text("אאאא בב ג דדדדדד ה ווו").frame(width: Pixels(90)) }.leftToRightWords(on) }
    let outer = try harnessWindow { Column { Text(command).leftToRightWords(false) }.leftToRightWords() }
    let none = try harnessWindow { Column { Text(command) } }
    try await outer.runUntilIdle()
    try await none.runUntilIdle()
    #expect(glyphXs(outer) == glyphXs(none), "the nearest writer wins")
}

#if canImport(CoreText)
/// 4 — a selection's highlight uses the drawn words' carets: with CoreText, whose caret offsets follow the drawing,
/// the geometry moves with the option. (The portable system's carets are logical sums, ruling TI-E, which under the
/// option are the drawn positions already.) **Mutation:** the selection measuring without the option.
@Test @MainActor func theSelectionGeometryFollowsTheDrawnWords() async throws {
    var offsets: [[Double]] = []
    for on in [false, true] {
        let w = try TestWindow(size: sz(400, 300), textSystem: { CoreTextTextSystem() }) {
            Column { Text(command).textSelection(.enabled).leftToRightWords(on) }
        }
        offsets.append(try await press(w).lines[0].offsets)
    }
    #expect(offsets[0] != offsets[1])
    #expect(offsets[1][3] < offsets[1][5] && offsets[1][8] < offsets[1][10], "\(offsets[1])")
}
#endif
