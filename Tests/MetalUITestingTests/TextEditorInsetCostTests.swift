import Foundation
import MetalUICore
@testable import MetalUI
import MetalUITesting
import Testing
#if canImport(Darwin)
import MetalUITestSupport
#endif

// `MD-AA` (record 468): the line fragment padding is arithmetic on the text rect, so a `TextEditor`'s steady frame and a
// typing frame cost what they cost before. The literals are master's (`b8fc6144`), measured with this file's
// body on the unchanged `TextEditor.swift` (idle 0 requests, 1 prepaint, 560 allocations; typing 1480, 1479 in the full run: the
// allocation counts are ceilings at master's highest).

@MainActor private final class Model {
    var text = "alpha beta\ngamma" { didSet { redraw?() } }
    var redraw: (@MainActor () -> Void)?
}

@MainActor private func editorWindow(_ model: Model) throws -> TestWindow {
    let w = try harnessWindow(size: sz(300, 200), options: .init(accessibilityClientActive: false)) {
        TextEditor("Notes", text: Binding(get: { model.text }, set: { model.text = $0 }))
    }
    model.redraw = { [weak w] in w?.window.setNeedsRedraw() }
    return w
}

/// **Mutation:** a per-frame allocation in `textBounds` (an array built there) raises both allocation counts.
@Test @MainActor func anEditorsIdleAndTypingFramesCostWhatTheyDid() async throws {
    let model = Model()
    let w = try editorWindow(model)
    try await w.runUntilIdle()
    w.click(at: Point(x: Pixels(50), y: Pixels(20)))
    try await w.runUntilIdle()
    for _ in 0..<3 { w.window.setNeedsRedraw(); try await w.runUntilIdle() }
    w.resetFrameWork()
    w.window.setNeedsRedraw()
    try await w.runUntilIdle()
    let idle = totalWork(w)
    #if canImport(Darwin)
    let idleAllocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    #endif
    w.resetFrameWork()
    w.typeText("x")
    try await w.runUntilIdle()
    let typing = totalWork(w)
    #if canImport(Darwin)
    let typingAllocations = try #require(countAllocations { w.typeText("y"); w.tick() })
    #endif
    #expect(idle.elementRequests == 0 && idle.elementPrepaints == 1 && idle.elementPaints == 0,
            "idle \(idle.elementRequests) \(idle.elementPrepaints) \(idle.elementPaints)")
    #expect(typing.elementRequests == 0 && typing.elementPrepaints == 1 && typing.elementPaints == 0 && typing.builds == 1,
            "typing \(typing.elementRequests) \(typing.elementPrepaints) \(typing.elementPaints) \(typing.builds)")
    #if canImport(Darwin)
    #expect(idleAllocations <= 560, "an idle frame allocates \(idleAllocations)")
    #expect(typingAllocations <= 1480, "a typing frame allocates \(typingAllocations)")
    #endif
}
