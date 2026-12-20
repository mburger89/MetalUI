import Foundation
import MetalUICore
@testable import MetalUI
import MetalUITesting
import Testing
#if canImport(Darwin)
import MetalUITestSupport
#endif

// iOS stage 2, `UT-A` (record 519): a window with no text host costs what it cost before the seam. The literals are the
// numbers measured on `05cc46b7` (`mobile` at `8826425a` merged into `ios/text-input`) with this file's body, before any
// edit of `Window.swift`, `StateTable.swift` or the field sources. The element counts are exact; the allocation counts
// are ceilings at the highest value seen over repeated runs.

private enum Kind: CaseIterable, Hashable { case field, verticalField, editor, code }

@MainActor private final class Model {
    var text = "alpha beta\ngamma" { didSet { redraw?() } }
    var redraw: (@MainActor () -> Void)?
}

@MainActor private func makeWindow(_ kind: Kind, _ model: Model, _ buffer: CodeBuffer) throws -> TestWindow {
    let binding = Binding(get: { model.text }, set: { model.text = $0 })
    let w: TestWindow
    switch kind {
    case .field:
        w = try harnessWindow(size: sz(300, 200), options: .init(accessibilityClientActive: false)) { TextField("Name", text: binding) }
    case .verticalField:
        w = try harnessWindow(size: sz(300, 200), options: .init(accessibilityClientActive: false)) {
            TextField("Name", text: binding, axis: .vertical)
        }
    case .editor:
        w = try harnessWindow(size: sz(300, 200), options: .init(accessibilityClientActive: false)) { TextEditor("Notes", text: binding) }
    case .code:
        w = try harnessWindow(size: sz(300, 200), options: .init(accessibilityClientActive: false)) {
            CodeView(buffer: buffer, decorations: CodeDecorations(buffer: buffer)).font(size: 12).showsLineNumbers(false)
                .codeCaretBlink(.off)
        }
    }
    model.redraw = { [weak w] in w?.window.setNeedsRedraw() }
    return w
}

private struct Cost: CustomStringConvertible {
    var idle: (requests: Int, prepaints: Int, paints: Int)
    var typing: (requests: Int, prepaints: Int, paints: Int, builds: Int)
    var idleAllocations = 0, typingAllocations = 0
    var description: String {
        "idle \(idle) \(idleAllocations) typing \(typing) \(typingAllocations)"
    }
}

@MainActor private func measure(_ kind: Kind) async throws -> Cost {
    let model = Model()
    let buffer = CodeBuffer("alpha beta\ngamma\n")
    let w = try makeWindow(kind, model, buffer)
    try await w.runUntilIdle()
    w.click(at: Point(x: Pixels(150), y: Pixels(100)))   // the middle: a single-line field is centred in the window
    try await w.runUntilIdle()
    #expect(w.window.focusedElement != nil, "\(kind): the click focused the text")
    for _ in 0..<3 { w.window.setNeedsRedraw(); try await w.runUntilIdle() }
    w.resetFrameWork()
    w.window.setNeedsRedraw()
    try await w.runUntilIdle()
    let idle = totalWork(w)
    var cost = Cost(idle: (idle.elementRequests, idle.elementPrepaints, idle.elementPaints), typing: (0, 0, 0, 0))
    #if canImport(Darwin)
    cost.idleAllocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    #endif
    w.resetFrameWork()
    w.typeText("x")
    try await w.runUntilIdle()
    let typing = totalWork(w)
    cost.typing = (typing.elementRequests, typing.elementPrepaints, typing.elementPaints, typing.builds)
    #if canImport(Darwin)
    cost.typingAllocations = try #require(countAllocations { w.typeText("y"); w.tick() })
    #endif
    return cost
}

/// Measured on `05cc46b7` (before any edit of the seam), identical runs: (idle allocations, typing allocations) per kind. The idle frame is 0 element
/// requests and 1 prepaint, a typed letter 0 requests, 1 prepaint and 1 build, for every kind.
private let ceilings: [Kind: (idle: Int, typing: Int)] = [
    .field: (310, 1193), .verticalField: (488, 1396), .editor: (480, 1387), .code: (1186, 1555)
]

/// **Mutation:** a stub that allocates before its `stateTable.textInput` guard (an array or closure built), or a hook that
/// does work on a window with no host, raises an allocation count; an element request added to a field's path raises a literal.
@Test(arguments: Kind.allCases) @MainActor private func aWindowWithoutATextHostCostsWhatItDid(_ kind: Kind) async throws {
    // A first measurement in the process is discarded: whichever kind the runner starts with pays one or two allocations for a
    // process-wide lazy first use (measured: 1397 against 1396, a field 1191 against 1190, order-dependent, with the hash seed and
    // without it), so the counted one is the second, which no ordering moves. The ceilings are unchanged (gap closeout 2).
    _ = try await measure(kind)
    let c = try await measure(kind)
    #expect(c.idle == (0, 1, 0), "\(kind) idle \(c.idle)")
    #if canImport(Darwin)
    #expect(c.typing == (0, 1, 0, 1), "\(kind) typing \(c.typing)")
    #else
    // Off Darwin a `CodeView`'s typed key marks its window dirty through a `Task` hop to the main actor, so the keystroke spans two
    // frames there (CI's Linux run read (0, 2, 0, 2); `aKeystrokeFrameCostsWhatItDidWithOneCaret...` documents the same hop). The
    // cost is still per frame what it is on Apple platforms: no request, no paint, one prepaint and one build a frame.
    let frames = kind == .code ? 1...2 : 1...1
    #expect(c.typing.requests == 0 && c.typing.paints == 0 && c.typing.prepaints == c.typing.builds && frames.contains(c.typing.builds),
            "\(kind) typing \(c.typing)")
    #endif
    #if canImport(Darwin)
    let want = try #require(ceilings[kind])
    #expect(c.idleAllocations <= want.idle, "\(kind) idle frame allocates \(c.idleAllocations)")
    #expect(c.typingAllocations <= want.typing, "\(kind) typing frame allocates \(c.typingAllocations)")
    #endif
}
