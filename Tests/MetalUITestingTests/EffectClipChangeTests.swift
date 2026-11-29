import Foundation
@testable import MetalUI
import MetalUIPlatform
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Testing

// `FS-AB` (record 453): an effect's outer clip that grew or moved is related and the cut re-derived, not refused and redone. The fixture is `DHFixture`.

private let ecVerifyingNote: Comment =
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the redo and replay counts this test pins are not its to read"

/// The work of one frame: what a steady frame at the same state costs is read from a control pair that never had the press.
private struct ECWork: Equatable, CustomStringConvertible {
    var requests: Int, prepaints: Int, grafts: Int
    init(_ f: FrameWork) { requests = f.elementRequests; prepaints = f.elementPrepaints; grafts = f.retainedGrafts }
    var description: String { "requests \(requests), prepaints \(prepaints), grafts \(grafts)" }
}

/// What a press costs and the twelve frames after it, against the idle frame of a control pair that stood at the pressed state all along.
/// Red before the change (`effectClipChanged`, the frame redone, the 40 layers quarantined for eight builds); with `testingRelatesChangedClip` off the
/// code takes master's path.
@Test(.enabled(if: !rsVerifying, ecVerifyingNote), arguments: [Float(1), 1.5, 2]) @MainActor
func theFramesAfterAnEffectClipGrowsCostWhatSteadyFramesCost(scale: Float) async throws {
    let control = try dhPair(scale: scale, rows: 1)
    control.redraw()
    let idle = ECWork(try #require(control.frames.last))
    let pair = try dhPair(scale: scale)
    try pair.compare("warm")
    pair.redraw()
    let before = ECWork(try #require(pair.frames.last))
    await dhPress(pair, to: 1)
    let press = try #require(pair.frames.last)
    var refused = press.retainedTranslationRefusedReasons
    #expect(press.retainedRedos == 0, "the press frame is not redone: \(press.retainedRedos) at \(scale)")
    try pair.compare("press")
    for frame in 1...12 {
        pair.redraw()
        let f = try #require(pair.frames.last)
        refused.merge(f.retainedTranslationRefusedReasons, uniquingKeysWith: +)
        #expect(f.retainedRedos == 0, "frame \(frame): redos \(f.retainedRedos)")
        #expect(ECWork(f) == idle, "frame \(frame): \(ECWork(f)) against idle \(idle)")
        try pair.compare("frame \(frame)")
    }
    #expect(refused["effectClipChanged"] == nil, "the clip change is related, not refused: \(refused)")
    #expect(before.grafts > 0, "the layers graft before the press: \(before)")
}


/// The same press with the relation off (`Window.testingRelatesChangedClip`, the code of master): the frame is redone, `effectClipChanged` is the named
/// refusal, and the 40 layers are quarantined, so the eight frames after it rebuild what an idle frame replays. The instrument of the test above.
@Test(.enabled(if: !rsVerifying, ecVerifyingNote)) @MainActor
func withTheRelationOffAnEffectClipGrowthIsRedoneAndQuarantined() async throws {
    let control = try dhPair(scale: 2, rows: 1)
    control.redraw()
    let idle = ECWork(try #require(control.frames.last))
    let pair = try dhPair(scale: 2)
    pair.on.window.testingRelatesChangedClip = false
    pair.redraw()
    await dhPress(pair, to: 1)
    let press = try #require(pair.frames.last)
    #expect(press.retainedRedos == 1, "the press frame is redone: \(press.retainedRedos)")
    try pair.compare("press")
    var slow = 0
    for frame in 1...12 {
        pair.redraw()
        let f = try #require(pair.frames.last)
        if ECWork(f) != idle { slow += 1 }
        try pair.compare("frame \(frame)")
    }
    #expect(slow >= 8, "the quarantine keeps eight frames off replay: \(slow) of 12 differ from idle \(idle)")
}

/// What a press does with the relation on and off for one variant: the press frame's redos, and whether the frame equals a fresh one.
@MainActor private func ecPress(kind: DHKind, effect: Bool = true, relation: Bool, accessibility: Bool = true, scale: Float = 2, rows: Int = 1,
                                from start: Int = 0) async throws -> (pair: RPPair<some Element>, press: FrameWork) {
    let pair = try dhPair(kind: kind, effect: effect, scale: scale, accessibility: accessibility, rows: start)
    pair.on.window.testingRelatesChangedClip = relation
    pair.redraw()
    await dhPress(pair, to: rows)
    return (pair, try #require(pair.frames.last))
}

/// A clip that shrinks back is related the same way: the layers' masks take the smaller clip, the strip the press revealed is hidden again, the frame
/// equals a fresh one and costs what the steady frame at that state costs.
/// Mutation: the re-mask skipped (`moveOps` not run for the entry clip): the layers keep the grown mask and the compare differs.
@Test(.enabled(if: !rsVerifying, ecVerifyingNote)) @MainActor
func aClipThatShrinksBackIsRelatedToo() async throws {
    let control = try dhPair(rows: 0)
    control.redraw()
    let idle = ECWork(try #require(control.frames.last))
    let pair = try dhPair(rows: 1)
    await dhPress(pair, to: 2)
    try pair.compare("grow")
    await dhPress(pair, to: 0)
    let f = try #require(pair.frames.last)
    #expect(f.retainedRedos == 0, "shrinking is no redo: \(f.retainedRedos)")
    try pair.compare("shrink")
    for frame in 1...3 {
        pair.redraw()
        let f = try #require(pair.frames.last)
        #expect(ECWork(f) == idle, "frame \(frame): \(ECWork(f)) against idle \(idle)")
        try pair.compare("frame \(frame)")
    }
}

/// Accessibility off, and the work equal to a window that never had a client: the pass the records take is not read by anything else.
@Test(.enabled(if: !rsVerifying, ecVerifyingNote), arguments: [false, true]) @MainActor
func theRelationHoldsWithAndWithoutAnAccessibilityClient(accessibility: Bool) async throws {
    let (pair, press) = try await ecPress(kind: .plain, relation: true, accessibility: accessibility)
    #expect(press.retainedRedos == 0, "redos \(press.retainedRedos)")
    try pair.compare("press")
    pair.redraw()
    try pair.compare("settled")
}

/// An outer effect that does not flatten (a rotation): its outer mask is applied live to transform records, so the layers are replayed through it with
/// no record changed, and the frame equals a fresh one.
/// Mutation: the prepaint's relation off for this effect (`allowingClip` false): the press is redone.
@Test(.enabled(if: !rsVerifying, ecVerifyingNote)) @MainActor
func aRotatedOuterEffectIsRelatedToo() async throws {
    let (pair, press) = try await ecPress(kind: .rotated, relation: true)
    #expect(press.retainedRedos == 0, "redos \(press.retainedRedos)")
    try pair.compare("press")
    for frame in 1...3 {
        pair.redraw()
        let f = try #require(pair.frames.last)
        #expect(f.retainedRedos == 0, "frame \(frame)")
        try pair.compare("frame \(frame)")
    }
}

/// A hitbox under the effect takes the outer clip now in force: a click in the strip the press revealed hits the button there, as on a fresh frame, and
/// the same click before the press hit nothing on either.
/// Mutation: the hitbox keeps the outer clip it recorded (`rederived` leaves `outerClip` alone): the retaining window ignores the click.
@Test(.enabled(if: !rsVerifying, ecVerifyingNote)) @MainActor
func aHitboxInTheRevealedStripIsHitWhereItIsDrawn() async throws {
    let pair = try dhPair(kind: .hit)
    let frame = try #require(try pair.on.accessibilityTree.geometry[try pair.on.element(label: "edge").id]?.frame)
    let point = Point(x: Pixels(frame.origin.x.value + frame.size.width.value / 2), y: Pixels(frame.origin.y.value + frame.size.height.value / 2))
    for w in [pair.on, pair.off] { w.click(at: point) }
    try pair.compare("a click below the clip")
    #expect(pair.onSide.log.entries.isEmpty, "the strip is hidden before the press: \(pair.onSide.log.entries)")
    await dhPress(pair, to: 1)
    let f = try #require(pair.frames.last)
    #expect(f.retainedRedos == 0, "redos \(f.retainedRedos)")
    for w in [pair.on, pair.off] { w.hover(at: point); w.click(at: point) }
    try pair.compare("a click in the revealed strip")
    #expect(pair.onSide.log.entries == ["edge"], "the click reached the button: \(pair.onSide.log.entries)")
}

/// A spinner just past the old edge and a disabled control are not carried, each by its name, and the frame equals a fresh one: the spinner's record
/// holds what the old clip let it see (nothing, and no `activeAnimation`), a disabled control's chrome blocker holds the old clip verbatim.
/// What is pinned is that the relation is no worse than the code before it: the same redos, equal frames.
/// Mutations: the culling flag ignored (the spinner arm: the revealed spinner never draws, the compare differs); the blocker guard dropped (the disabled
/// arm: the blocker rect is the old one, the blocker list differs).
@Test(.enabled(if: !rsVerifying, ecVerifyingNote), arguments: [DHKind.spinner, DHKind.disabled]) @MainActor
func aRecordThatReadTheClipOrAChromeBlockerIsRefusedByNameAndEqualToAFreshFrame(kind: DHKind) async throws {
    let off = try await ecPress(kind: kind, relation: false)
    let on = try await ecPress(kind: kind, relation: true)
    #expect(on.press.retainedRedos <= off.press.retainedRedos, "redos \(on.press.retainedRedos) against \(off.press.retainedRedos) with the relation off")
    #expect(on.press.retainedRedos == 1, "the refusal is a redo, as before: \(on.press.retainedRedos)")
    try on.pair.compare("press \(kind)")
    #expect(on.pair.on.window.lastInertChromeBlockers == on.pair.off.window.lastInertChromeBlockers, "blockers \(on.pair.on.window.lastInertChromeBlockers)")
    for frame in 1...3 {
        on.pair.redraw()
        try on.pair.compare("frame \(frame)")
    }
}

/// The record that culled by the clip says so: a spinner hidden by the clip marks its record, a visible one is no record at all (its animation taints
/// it), and a record nested in another carries the mark outward.
/// Mutation: `isVisiblyPainted` not noting the read (the record is clean and a larger clip re-masks it).
@Test(.enabled(if: !rsVerifying, ecVerifyingNote)) @MainActor
func aSpinnerHiddenByTheClipMarksItsRecord() throws {
    let hidden = try dhPair(kind: .spinner)
    let marked = hidden.on.window.testingRetainedRecords().filter(\.readsClipForVisibility)
    #expect(marked.count == 1, "one record culled by the clip: \(marked.count)")
    let plain = try dhPair(kind: .plain)
    #expect(plain.on.window.testingRetainedRecords().allSatisfy { !$0.readsClipForVisibility }, "no other record culls by the clip")
}

/// The gap `FS-Y`'s census missed (`FS-AB`): with **no effect**, a clip that grows with the layers where they were (`clippedShift`, a zero move) used to carry
/// a record whose spinner the clip had hidden, so the revealed spinner was never drawn. The record is refused by name (`clipRead`) and the frame equals
/// a fresh one.
/// Mutation: the refusal in `movedPaintRecord` dropped (the revealed spinner is missing from the scene).
@Test(.enabled(if: !rsVerifying, ecVerifyingNote)) @MainActor
func aSpinnerRevealedByAGrowingClipIsDrawnWithNoEffectToo() async throws {
    let (pair, press) = try await ecPress(kind: .spinner, effect: false, relation: true)
    try pair.compare("press")
    _ = press
    for frame in 1...3 {
        pair.redraw()
        try pair.compare("frame \(frame)")
    }
}

/// The canvas moved by a sibling to its left: its layers translate (rects, glyphs), and the frame equals a fresh one with no refusal the relation did not
/// make before. The strokes are paths, which a move refuses by name, so the number of redos is the code's before this change, not fewer.
@Test(.enabled(if: !rsVerifying, ecVerifyingNote)) @MainActor
func aCanvasMovedByASiblingIsNoWorseThanBefore() async throws {
    var redos: [Bool: Int] = [:]
    for relation in [false, true] {
        let pair = try dhPair()
        pair.on.window.testingRelatesChangedClip = relation
        pair.redraw()
        await dhShift(pair, to: 16)
        redos[relation] = try #require(pair.frames.last).retainedRedos
        try pair.compare("shift, relation \(relation)")
        pair.redraw()
        try pair.compare("settled, relation \(relation)")
    }
    #expect(redos[true, default: 0] <= redos[false, default: 0], "redos \(redos)")
}
