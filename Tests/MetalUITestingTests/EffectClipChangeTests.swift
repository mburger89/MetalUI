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
/// What is pinned is that the relation is no worse than the code before it, and better where it can be: a **grafted** occurrence cannot run its prepaint, so
/// the refusal is a redo as before (1); one that is not grafted runs its prepaint instead (0), because the prepaint asks the record before it replays.
/// Mutations: the culling flag ignored (the spinner arm: the revealed spinner never draws, the compare differs); the blocker guard dropped (the disabled
/// arm: the blocker rect is the old one, the blocker list differs); the record's question dropped from the prepaint arm (the ungrafted arms redo once).
@Test(.enabled(if: !rsVerifying, ecVerifyingNote), arguments: [DHKind.spinner, DHKind.disabled], [true, false]) @MainActor
func aRecordThatReadTheClipOrAChromeBlockerIsRefusedByNameAndEqualToAFreshFrame(kind: DHKind, grafted: Bool) async throws {
    func press(relation: Bool) async throws -> (pair: RPPair<some Element>, press: FrameWork) {
        let pair = try dhPair(kind: kind, graft: grafted)
        pair.on.window.testingRelatesChangedClip = relation
        pair.redraw()
        await dhPress(pair, to: 1)
        return (pair, try #require(pair.frames.last))
    }
    let off = try await press(relation: false)
    let on = try await press(relation: true)
    #expect(on.press.retainedRedos <= off.press.retainedRedos, "redos \(on.press.retainedRedos) against \(off.press.retainedRedos) with the relation off")
    #expect(on.press.retainedRedos == (grafted ? 1 : 0), "the refusal is \(grafted ? "a redo, as before" : "a prepaint that runs"): \(on.press.retainedRedos)")
    try on.pair.compare("press \(kind)")
    #expect(on.pair.on.window.lastInertChromeBlockers == on.pair.off.window.lastInertChromeBlockers, "blockers \(on.pair.on.window.lastInertChromeBlockers)")
    for frame in 1...3 {
        on.pair.redraw()
        try on.pair.compare("frame \(frame)")
    }
}

/// The kinds that cull by the clip: a surface is a `MetalView`, which the fixture builds only on macOS (`MetalUIRender`), so off Darwin only the spinner does.
#if os(macOS)
private let ecCullingKinds: [DHKind] = [.spinner, .surface]
#else
private let ecCullingKinds: [DHKind] = [.spinner]
#endif

/// The record that culled by the clip says so: a spinner or a surface hidden by the clip marks its record, and the record around it (an `.equatable()`
/// parent that was made again while the child replayed) carries the mark outward; a layer with nothing culled marks none.
/// Mutations: `isVisiblyPainted` not noting the read (spinner arm), `drawSurface` not noting it (surface arm), a replayed record not handing its mark to
/// the recorders around it (the parent is clean after its own change).
@Test(.enabled(if: !rsVerifying, ecVerifyingNote), arguments: ecCullingKinds) @MainActor
func aThingHiddenByTheClipMarksItsRecordAndTheRecordsAroundIt(kind: DHKind) async throws {
    let pair = try dhPair(kind: kind)
    func marked() -> Int { pair.on.window.testingRetainedRecords().filter(\.readsClipForVisibility).count }
    #expect(marked() == 2, "the edge layer and the shell around it: \(marked())")
    // The shell changes alone: it is recorded again around a child that replays, and must still say so.
    pair.onSide.inputs.text = "x"; pair.offSide.inputs.text = "x"
    await rsSettle()
    pair.redraw(); pair.redraw()
    #expect(marked() == 2, "the shell made again still carries it: \(marked())")
    let plain = try dhPair(kind: .plain)
    #expect(plain.on.window.testingRetainedRecords().allSatisfy { !$0.readsClipForVisibility }, "no other record culls by the clip")
}

/// The gap `FS-Y`'s census missed (`FS-AB`): with **no effect**, a clip that grows with the layers where they were (`clippedShift`, a zero move) used to carry
/// a record whose spinner the clip had hidden, so the revealed spinner was never drawn. The record is refused by name (`clipRead`) and the frame equals
/// a fresh one.
/// Mutation: the refusal in `movedPaintRecord` dropped (the revealed spinner is missing from the scene).
@Test(.enabled(if: !rsVerifying, ecVerifyingNote), arguments: ecCullingKinds) @MainActor
func aThingRevealedByAGrowingClipIsDrawnWithNoEffectToo(kind: DHKind) async throws {
    let pair = try dhPair(kind: kind, effect: false, bare: true)
    await dhPress(pair, to: 1)
    let f = try #require(pair.frames.last)
    #expect(f.retainedTranslated == 0, "the record that culled by the clip is not moved: \(f.retainedTranslated)")
    try pair.compare("press")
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

/// After a press the ledgers and the records are made over at the key now in force, so the frames that follow are exact hits and move nothing again: the
/// ledgers hold the grown outer clip and no frame after the press translates a record.
/// Mutation: the ledger left at its old key (its outer clip stays 400 and the next frames replay it moved again); the record's key left (`translated`).
@Test(.enabled(if: !rsVerifying, ecVerifyingNote)) @MainActor
func theLedgersAndRecordsAreMadeOverAtTheKeyNowInForce() async throws {
    let pair = try dhPair()
    await dhPress(pair, to: 1)
    pair.redraw()
    var held = 0, stale = 0
    for record in pair.on.window.testingRetainedRecords() {
        guard let effects = record.prepaint?.key.extras.effects, let last = effects.last else { continue }
        // A record nested in a replayed parent is not visited: its ledger is the parent's to carry (the edge layer inside its shell).
        if last[PrepaintExtras.effectOuterClip + 3] == 420 { held += 1 } else { stale += 1 }
    }
    #expect(held >= 41 && stale <= 1, "the 40 layers' and the shell's ledgers hold the clip now: \(held) held, \(stale) stale")
    for frame in 1...3 {
        pair.redraw()
        let f = try #require(pair.frames.last)
        #expect(f.retainedTranslated == 0, "frame \(frame): translated \(f.retainedTranslated)")
    }
}

/// A leaf read inside the occurrence under a clip of its own that happens to be exactly the old entry mask keeps that clip: the re-mask is by depth, not by
/// the mask's value alone. The grown canvas clip must not show the part of the box the occurrence's own clip hides.
/// Mutation: the depth test dropped from `remaskedLeaf` (the box shows 20 points more, the compare differs).
@Test(.enabled(if: !rsVerifying, ecVerifyingNote)) @MainActor
func aMaskEqualToTheEntryClipButReadDeeperIsKept() async throws {
    let (pair, press) = try await ecPress(kind: .innerClip, relation: true)
    #expect(press.retainedRedos == 0, "redos \(press.retainedRedos)")
    try pair.compare("press")
    pair.redraw()
    try pair.compare("settled")
}

// MARK: - The relation of two keys, and what it refuses

private func ecEnvironment() -> EnvironmentFingerprint { EnvironmentValues().retainedFingerprint }

/// One effect scope as `retainedAmbientKey()` writes it: kind, alpha, entry depth, flattens, six affine numbers, the outer mask (flag, bounds, radii, depth),
/// no shadow, no blur.
private func ecScope(tx: Double = 24, hasOuter: Bool = true, bounds: [Double] = [0, 0, 1000, 800], radii: [Double] = [0, 0, 0, 0], depth: Double = 1,
                     flattens: Double = 1) -> [Double] {
    var v: [Double] = [AmbientKey.effectKind, 1, 1, flattens, 1, 0, 0, 1, tx, -16]
    v += hasOuter ? [1] + bounds + radii + [depth] : [0]
    return v + [0, 0]
}

private func ecAmbient(clip: [Float] = [0, 0, 500, 400], scope: [Double], depths: [Int] = [1, 0, 1, 1]) -> AmbientKey {
    AmbientKey(clip: clip, offset: [0, 0], layerOpacityScale: [1, 1, 2, 660, 460], depths: depths, scopes: [scope], environment: ecEnvironment(),
               snappingTransaction: false, disablesAnimations: false)
}

private func ecKey(_ a: AmbientKey, rects: [Float] = [8, 4, 56, 40]) -> ReplayKey {
    ReplayKey(rects: rects, interior: 1, shapeInterior: 7, nodeCount: 1, ambient: a)
}

/// The outer mask's bounds and radii (words 11 through 18) are the only words a relation lets differ: the flag (10), the depth (19), the affine numbers'
/// own class (the flattening word), a shadow or blur word and a scope that is not an effect each refuse or relate to nothing, and the compare names the
/// refusal of the word that changed. Without `allowingClip` any word at 10 or above refuses as it did.
/// Mutations: the loop accepting word 19 (the depth arm), accepting word 10 (the flag arm), `allowingClip` ignored (the first arm).
@Test @MainActor func onlyTheOuterMasksBoundsAndRadiiMayDiffer() {
    let was = ecAmbient(scope: ecScope())
    func diff(_ scope: [Double], allowing: Bool = true) -> (moved: Bool, refusal: String?, clipChanged: Bool)? {
        guard let d = ecAmbient(scope: scope).effectScopeDiff(against: was, allowingClip: allowing) else { return nil }
        return (d.moved, d.refusal, d.clipChanged)
    }
    let grown = diff(ecScope(bounds: [0, 0, 1000, 840]))
    #expect(grown?.moved == true && grown?.refusal == nil && grown?.clipChanged == true, "grown bounds relate: \(String(describing: grown))")
    #expect(diff(ecScope(radii: [4, 4, 4, 4]))?.refusal == nil, "radii relate")
    #expect(diff(ecScope(bounds: [0, 0, 1000, 840]), allowing: false)?.refusal == "effectClipChanged", "off by default: master's refusal")
    #expect(diff(ecScope(depth: 2))?.refusal == "effectClipChanged", "the depth (word 19) is not a clip change")
    #expect(diff(ecScope(hasOuter: false))?.refusal != nil, "no outer mask against one: another scope")
    #expect(diff(ecScope(tx: 30))?.refusal == nil && diff(ecScope(tx: 30))?.clipChanged == false, "a pan alone is not a clip change")
    #expect(diff(ecScope(flattens: 0))?.refusal == "effectFlatteningChanged")
    var shadow = ecScope(bounds: [0, 0, 1000, 840]); shadow[shadow.count - 2] = 1
    #expect(diff(shadow)?.refusal == "effectClipChanged", "a word after the depth differs: not a clip change")
    var flagged = ecScope(bounds: [0, 0, 1000, 840]); flagged[10] = 0
    #expect(diff(flagged)?.refusal != nil, "the flag differs")
}

/// `reclippedEffects` relates two keys only when the occurrence stood where it stood, every other part but the clip and the scopes' outer masks is equal, the
/// entry clip changed with an outer mask and the entry is the flattening entry; anything else is `nil` (an ordinary miss) or named.
/// Mutations: `rects` not compared (a moved occurrence relates), the flattening-entry guard dropped (its arm names nothing: the guard is defence in depth
/// beside `remaskRefusal`, record 453), `clipChanged` not required (a pan with a changed entry clip relates).
@Test @MainActor func twoKeysRelateOnlyWhereTheOccurrenceStoodAndOnlyTheClipChanged() {
    let old = ecKey(ecAmbient(scope: ecScope()))
    let grown = ecKey(ecAmbient(clip: [0, 0, 500, 420], scope: ecScope(bounds: [0, 0, 1000, 840])))
    #expect(grown.reclippedEffects(from: old) == .related)
    #expect(old.reclippedEffects(from: old) == nil, "equal keys are no change")
    #expect(ecKey(ecAmbient(clip: [0, 0, 500, 420], scope: ecScope(bounds: [0, 0, 1000, 840])), rects: [8, 14, 56, 40]).reclippedEffects(from: old) == nil,
            "a moved occurrence is the layout arm's")
    #expect(ecKey(ecAmbient(clip: [0, 0, 500, 420], scope: ecScope())).reclippedEffects(from: old) == nil, "an entry clip with no outer mask change is `FS-Y`'s, not this")
    #expect(ecKey(ecAmbient(clip: [0, 0, 500, 420], scope: ecScope(bounds: [0, 0, 1000, 840], depth: 2))).reclippedEffects(from: old) == .refused("effectClipChanged"))
    #expect(ecKey(ecAmbient(clip: [0, 0, 500, 420, 4, 4, 4, 4], scope: ecScope(bounds: [0, 0, 1000, 840]))).reclippedEffects(from: old) == nil, "a clip of another count")
    let pushed = ecKey(ecAmbient(clip: [0, 0, 500, 420], scope: ecScope(bounds: [0, 0, 1000, 840]), depths: [2, 0, 1, 1]))
    let pushedOld = ecKey(ecAmbient(scope: ecScope(), depths: [2, 0, 1, 1]))
    #expect(pushed.reclippedEffects(from: pushedOld) == .refused("effectClipChanged"), "a clip was pushed since the effect opened: not the flattening entry")
    var other = ecAmbient(clip: [0, 0, 500, 420], scope: ecScope(bounds: [0, 0, 1000, 840])); other.snappingTransaction = true
    #expect(ecKey(other).reclippedEffects(from: old) == nil, "another ambient field")
    #expect(ecKey(ecAmbient(clip: [0, 0, 500, 420], scope: ecScope(tx: 30))).reclippedEffects(from: old) == nil, "a pan with a changed entry clip but no changed outer mask")
}

#if os(macOS)
/// The compare of two scopes allocates nothing of its own: a scope that differs in its outer mask costs the one copy of the scope array the normalised key
/// needs and the key it hands back, the same as a scope that differs in its pan. (On master the compare built two arrays of the words from 10.)
/// Mutation: the compare as `Array(new[10...]) != Array(was[10...])` (two allocations more).
@Test @MainActor func theOuterMaskCompareBuildsNoArray() throws {
    let was = ecAmbient(scope: ecScope())
    let grown = ecAmbient(clip: [0, 0, 500, 420], scope: ecScope(bounds: [0, 0, 1000, 840]))
    var sink = 0
    _ = grown.effectScopeDiff(against: was, allowingClip: true)   // the first call pays for the statics it reads
    let baseline = try #require(countAllocations {
        var copy = grown
        copy.scopes[0] = was.scopes[0]
        sink &+= copy.scopes.count
    })
    let compare = try #require(countAllocations {
        if let d = grown.effectScopeDiff(against: was, allowingClip: true) { sink &+= d.normalized.scopes.count }
    })
    // One more than the bare copy: the diff hands back its normalised key (a pan costs the same). The two arrays of the old compare were two more.
    let pan = ecAmbient(scope: ecScope(tx: 99))
    let panCost = try #require(countAllocations { if let d = pan.effectScopeDiff(against: was, allowingClip: true) { sink &+= d.normalized.scopes.count } })
    #expect(compare == panCost, "the compare of a clip allocates \(compare), a pan \(panCost)")
    #expect(compare <= baseline + 1, "the compare allocates \(compare) against the copy's \(baseline)")
    #expect(sink > 0)
}
#endif
