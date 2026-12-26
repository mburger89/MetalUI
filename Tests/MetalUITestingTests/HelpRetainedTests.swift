import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITextSystem
#if canImport(Darwin)
import MetalUITestSupport
#endif
import Observation
import Testing

// Record 534 (`RK-AW`): `.help(_:)` costs a retained occurrence nothing while no tooltip is showing or pending. The fixture is
// Bismuth's shape: a lazy transcript of seven `.equatable()` rows anchored at its end, the last row growing every frame (so the six
// rows above it move), each of the six holding a plain icon `Button`. A moved row's help region used to refuse the move
// (`hitboxHandlers`), so every row was redone and requested again. A row with a context menu is still refused.

/// What the rows' buttons carry.
private enum HRKind: Equatable { case plain, help, emptyHelp, menu, provider }

@Observable @MainActor private final class HRModel { var step = 0 }

@MainActor private final class HRLog { var entries: [String] = [] }

/// Off Apple platforms the window needs a text system, and a symbol is a bundled path, which a moved paint record refuses
/// (`unlistedKind:path`) whatever `.help` does: the button's label is a word there.
private struct HRCopyIcon: Component {
    var content: some ElementGroup {
        #if canImport(Darwin)
        Image(systemName: "doc.on.doc")
        #else
        Text("copy")
        #endif
    }
}

#if canImport(Darwin)
@MainActor private let hrTextSystem: (@MainActor () -> any TextSystem)? = nil
#else
@MainActor private let hrTextSystem: (@MainActor () -> any TextSystem)? = { harnessTextSystem() }
#endif

private struct HRButtonRow: Component, @MainActor Equatable {
    let index: Int
    let kind: HRKind
    let log: HRLog
    var content: some ElementGroup {
        let index = self.index, log = self.log
        HStack(spacing: Pixels(4)) {
            Text("row \(index)")
            switch kind {
            case .plain:
                Button {} label: { HRCopyIcon() }.buttonStyle(.plain)
            case .help:
                Button {} label: { HRCopyIcon() }.buttonStyle(.plain).help("Copy code \(index)")
            case .emptyHelp:
                Button {} label: { HRCopyIcon() }.buttonStyle(.plain).help("")
            case .menu:
                Button {} label: { HRCopyIcon() }.buttonStyle(.plain).help("Copy code \(index)")
                    .contextMenu { Button("Delete \(index)") { log.entries.append("delete \(index)") } }
            case .provider:
                Button {} label: { HRCopyIcon() }.buttonStyle(.plain)
                    .help { point in "row \(index) x \(Int(point.x.value.rounded())) y \(Int(point.y.value.rounded()))" }
            }
        }
        .frame(height: Pixels(30))
    }
    static func == (l: HRButtonRow, r: HRButtonRow) -> Bool { l.index == r.index && l.kind == r.kind }
}

private struct HRStreamRow: Component, @MainActor Equatable {
    let step: Int
    var content: some ElementGroup { Text("streaming \(step)").frame(height: Pixels(30 + Float(step) * 4)) }
}

private struct HRTranscript: Component, @MainActor Equatable {
    let step: Int
    let kind: HRKind
    let log: HRLog
    var content: some ElementGroup {
        let kind = self.kind, step = self.step, log = self.log
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Pixels(0)) {
                ForEach(0..<6, id: \.self) { index in HRButtonRow(index: index, kind: kind, log: log).equatable() }
                HRStreamRow(step: step).equatable()
            }
        }
        .defaultScrollAnchor(.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    static func == (l: HRTranscript, r: HRTranscript) -> Bool { l.step == r.step && l.kind == r.kind }
}

/// Reads the model; with `nested`, the whole transcript is itself one retained occurrence around the rows'.
private struct HRRoot: Component {
    let model: HRModel
    let kind: HRKind
    let log: HRLog
    let nested: Bool
    var content: some ElementGroup {
        if nested {
            HRTranscript(step: model.step, kind: kind, log: log).equatable()
        } else {
            HRTranscript(step: model.step, kind: kind, log: log)
        }
    }
}

@MainActor private struct HRSide {
    let window: TestWindow
    let model = HRModel()
    let log = HRLog()

    init(_ kind: HRKind, step: Int = 0, nested: Bool = false) throws {
        let model = self.model, log = self.log
        model.step = step
        window = try TestWindow(size: Size(width: Pixels(400), height: Pixels(160)), textSystem: hrTextSystem) {
            VStack(spacing: Pixels(0)) { HRRoot(model: model, kind: kind, log: log, nested: nested) }
        }
        window.advanceFrames(2)
    }

    /// One streamed delta, one frame.
    @discardableResult func stream() -> FrameWork {
        model.step += 1
        #if !canImport(Darwin)
        window.window.setNeedsRedraw()   // off Apple an observation's invalidation arrives a turn later
        #endif
        window.advanceFrames(1)
        return window.lastFrameWork
    }

    /// The help regions, top to bottom: each help text (`nil` for none) and its bounds.
    var helpRegions: [(help: String?, bounds: Bounds<Pixels>)] {
        window.window.lastHitboxes.compactMap { box in box.handlers.contextual.map { ($0.help, box.bounds) } }
    }

    /// The centre of the lowest help region, on screen.
    func lowestRegion() throws -> (help: String?, centre: Point<Pixels>, bounds: Bounds<Pixels>) {
        let region = try #require(helpRegions.max { $0.bounds.origin.y.value < $1.bounds.origin.y.value })
        let b = region.bounds
        return (region.help, Point(x: Pixels(b.origin.x.value + b.size.width.value / 2), y: Pixels(b.origin.y.value + b.size.height.value / 2)), b)
    }

    var tooltip: VisibleTooltip? { window.window.visibleTooltip }

    /// Hovers `point` and lets the delay pass.
    func rest(at point: Point<Pixels>) {
        window.hover(at: point)
        window.advance(by: 0.1)
        window.advance(by: TooltipPlacement.delay)
    }
}

@MainActor private func hrWarm(_ side: HRSide) { for _ in 0..<12 { side.stream() } }

/// What the nested arm's streamed frame asks, with and without help.
private let hrNestedRequests = 5

private let verifyNote: Comment = "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the counts are not its to read"

// MARK: cost

/// The streamed frame asks the same elements with `.help` and `.help("")` as without (5 for the rows alone, was 41 with six rows of
/// help): the rows alone, and inside a retained transcript. The moved regions stand where a fresh window puts them.
@Test(.enabled(if: !rsVerifying, verifyNote), arguments: [false, true]) @MainActor
func helpOnARetainedRowsButtonCostsNoElementRequest(nested: Bool) throws {
    let plain = try HRSide(.plain, nested: nested), helped = try HRSide(.help, nested: nested)
    let empty = try HRSide(.emptyHelp, nested: nested)
    for side in [plain, helped, empty] { hrWarm(side) }
    var asked: [Int] = []
    for step in 0..<10 {
        let a = plain.stream(), b = helped.stream(), c = empty.stream()
        asked.append(a.elementRequests + a.redoneElementRequests)
        #expect(b.elementRequests + b.redoneElementRequests == asked[step], "step \(step): help \(b.elementRequests) + \(b.redoneElementRequests) against \(asked[step])")
        #expect(c.elementRequests + c.redoneElementRequests == asked[step], "step \(step): empty help \(c.elementRequests) + \(c.redoneElementRequests)")
        #expect(b.retainedRedos == 0 && c.retainedRedos == 0, "step \(step)")
    }
    print("HR requests nested \(nested) \(asked)")
    #expect(asked == Array(repeating: nested ? hrNestedRequests : 5, count: 10), "\(asked)")
    let fresh = try HRSide(.help, step: helped.model.step, nested: nested)
    #expect(!helped.helpRegions.isEmpty)
    #expect(helped.helpRegions.map(\.bounds) == fresh.helpRegions.map(\.bounds))
    #expect(helped.helpRegions.map(\.help) == fresh.helpRegions.map(\.help))
    // A frame with nothing changed.
    for side in [plain, helped] { side.window.window.setNeedsRedraw(); side.window.tick() }
    #expect(helped.window.lastFrameWork.elementRequests == plain.window.lastFrameWork.elementRequests)
}

/// A wheel step that moves the rows asks no more with `.help`, and the tooltip then shows over the scrolled region.
@Test(.enabled(if: !rsVerifying, verifyNote)) @MainActor func aScrolledRowWithHelpReplaysAndShowsItsTooltip() throws {
    let plain = try HRSide(.plain), helped = try HRSide(.help)
    for side in [plain, helped] { hrWarm(side) }
    let away = Point(x: Pixels(390), y: Pixels(100))
    let before = helped.helpRegions.map(\.bounds)
    for step in 0..<3 {
        for side in [plain, helped] { side.window.scroll(at: away, byDeltaX: 0, deltaY: 12) }
        let a = plain.window.lastFrameWork, b = helped.window.lastFrameWork
        #expect(b.elementRequests + b.redoneElementRequests == a.elementRequests + a.redoneElementRequests,
                "step \(step): help \(b.elementRequests) + \(b.redoneElementRequests) against \(a.elementRequests)")
    }
    #expect(helped.helpRegions.map(\.bounds) != before, "set up: the rows moved")
    let target = try helped.lowestRegion()
    helped.rest(at: target.centre)
    #expect(target.help != nil)
    #expect(helped.tooltip?.text == target.help)
}

#if canImport(Darwin)
/// The allocations `.help` adds to a streamed frame: the six regions' registrations are replayed, not rebuilt (37 here, about six a
/// row; it was 809).
@Test(.enabled(if: !rsVerifying, verifyNote)) @MainActor func helpOnARetainedRowsButtonCostsFewAllocations() throws {
    let plain = try HRSide(.plain), helped = try HRSide(.help)
    for side in [plain, helped] { hrWarm(side) }
    var plainLeast = Int.max, helpLeast = Int.max
    for _ in 0..<8 {
        if let n = countAllocations({ plain.stream() }) { plainLeast = min(plainLeast, n) }
        if let n = countAllocations({ helped.stream() }) { helpLeast = min(helpLeast, n) }
    }
    print("HR allocations plain \(plainLeast) help \(helpLeast)")
    #expect(helpLeast - plainLeast <= 40, "plain \(plainLeast), help \(helpLeast)")
}
#endif

// MARK: the tooltip over a replayed, moved row

/// After the row moved by replay, the tooltip shows for the region under the pointer, with its own text, below the pointer, stays
/// through further streaming and hides on a press; a press elsewhere after it shows nothing.
@Test(.enabled(if: !rsVerifying, verifyNote)) @MainActor func theTooltipShowsOverAMovedRowAndHidesAsBefore() throws {
    let side = try HRSide(.help)
    hrWarm(side)
    let target = try side.lowestRegion()
    #expect(target.help == "Copy code 5", "set up: \(target.help ?? "nil")")
    #expect(side.window.lastFrameWork.elementRequests == 5, "set up: the frame before replayed")
    side.rest(at: target.centre)
    let tooltip = try #require(side.tooltip, "no tooltip")
    #expect(tooltip.text == "Copy code 5")
    #expect(tooltip.frame.origin.y.value == target.centre.y.value + TooltipPlacement.below
        || tooltip.frame.origin.y.value + tooltip.frame.size.height.value == target.centre.y.value - TooltipPlacement.aboveGap,
        "beside the pointer: \(tooltip.frame)")
    let work = side.stream()
    #expect(work.elementRequests == 5 && work.redoneElementRequests == 0, "a shown tooltip costs no request: \(work.elementRequests)")
    #expect(side.tooltip?.text == "Copy code 5")
    side.window.send(.mouseDown(MouseEvent(position: target.centre)))
    side.window.tick()
    #expect(side.tooltip == nil, "a press hides it")
}

/// The pointer rests while the rows move under it: entering another row's region by the next pointer event shows that row's text at
/// its moved place; leaving hides it.
@Test(.enabled(if: !rsVerifying, verifyNote)) @MainActor func theTooltipFollowsTheMovedRegionUnderARestingPointer() throws {
    let side = try HRSide(.help)
    hrWarm(side)
    let row3 = try #require(side.helpRegions.first { $0.help == "Copy code 3" }).bounds
    let point = Point(x: Pixels(row3.origin.x.value + row3.size.width.value / 2), y: Pixels(row3.origin.y.value + row3.size.height.value / 2))
    side.rest(at: point)
    #expect(side.tooltip?.text == "Copy code 3")
    for _ in 0..<15 { side.stream() }
    let under = try #require(side.helpRegions.first { $0.bounds.contains(point) }?.help ?? nil, "a region under the pointer")
    #expect(under == "Copy code 5", "set up: the rows moved two rows: \(under)")
    side.rest(at: Point(x: point.x, y: Pixels(point.y.value + 1)))
    #expect(side.tooltip?.text == under)
    side.window.hover(at: Point(x: Pixels(390), y: Pixels(5)))
    side.window.tick()
    #expect(side.tooltip == nil, "left")
}

/// A model-driven help is asked with the point local to the moved region.
@Test(.enabled(if: !rsVerifying, verifyNote)) @MainActor func aHelpProviderIsAskedInTheMovedRegionsSpace() throws {
    let side = try HRSide(.provider)
    hrWarm(side)
    #expect(side.window.lastFrameWork.elementRequests == 5, "set up: replayed")
    let box = try #require(side.window.window.lastHitboxes.filter { $0.handlers.contextual?.helpProvider != nil }
        .max { $0.bounds.origin.y.value < $1.bounds.origin.y.value })
    let point = Point(x: Pixels(box.origin.x.value + 3), y: Pixels(box.origin.y.value + 4))
    side.rest(at: point)
    #expect(side.tooltip?.text == "row 5 x 3 y 4")
}

// MARK: a context menu is still refused

/// A row with a context menu is not moved: it is requested again, and its menu opens at the row's place and runs its item.
@Test(.enabled(if: !rsVerifying, verifyNote)) @MainActor func aRowWithAContextMenuIsStillRefusedAndItsMenuWorks() throws {
    let side = try HRSide(.menu)
    var lines: [String] = []
    RetainedTrace.sink = { lines.append($0) }
    defer { RetainedTrace.sink = nil }
    hrWarm(side)
    var requests = 0
    for _ in 0..<4 { let work = side.stream(); requests = max(requests, work.elementRequests + work.redoneElementRequests) }
    RetainedTrace.sink = nil
    #expect(requests > 5, "a context menu row is not moved: \(requests)")
    #expect(lines.contains { $0.contains("contextMenus") }, "refused by name: \(lines.filter { $0.contains("refused") || $0.contains("translation") || $0.contains("redo") || $0.contains("miss") }.prefix(8).joined(separator: "\n"))")
    let target = try side.lowestRegion()
    side.window.send(.rightMouseDown(MouseEvent(position: target.centre)))
    side.window.tick()
    try side.window.chooseMenuItem("Delete 5")
    #expect(side.log.entries == ["delete 5"])
}

/// The regions after twenty streamed and wheeled frames equal a fresh window's, for every kind (run under verify mode too).
@Test @MainActor func theRowsRegionsEqualAFreshWindowsAfterStreaming() throws {
    for kind in [HRKind.help, .emptyHelp, .menu, .provider] {
        let side = try HRSide(kind)
        for _ in 0..<20 { side.stream() }
        let fresh = try HRSide(kind, step: side.model.step)
        #expect(side.helpRegions.map(\.bounds) == fresh.helpRegions.map(\.bounds), "\(kind)")
        #expect(side.helpRegions.map(\.help) == fresh.helpRegions.map(\.help), "\(kind)")
    }
}
