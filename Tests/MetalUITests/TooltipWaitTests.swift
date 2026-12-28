import Foundation
import Observation
import Testing
import Metal
import MetalUICore
import MetalUIPlatform
@testable import MetalUI

// Record 544 (`MN-BA`): the pointer tooltip's 1.0 s wait draws no frame. The display link keeps ticking for it (as for
// the keyboard tooltip's, `MN-AY`, and a scroll phase's deadline, `SP-R`), and one frame shows it. No test sleeps: the
// tick timestamps and the pacing clock are values the test moves.

private func pt(_ x: Float, _ y: Float) -> Point<Pixels> { Point(x: Pixels(x), y: Pixels(y)) }
private func moved(_ x: Float, _ y: Float) -> InputEvent { .mouseMoved(MouseEvent(position: pt(x, y))) }

@Observable @MainActor private final class BarModel { var wide = false }

/// A 400 × 200 box explaining itself above a bar 10 points wide.
@MainActor private func page(_ model: BarModel) -> some Element {
    Column {
        Box().frame(width: Pixels(400), height: Pixels(200)).help("Explains")
        Box().frame(width: Pixels(model.wide ? 100 : 10), height: Pixels(9)).background(.accent)
    }
}

/// A 400 × 400 window with immediate input, whose pacing clock moves with the ticks.
@MainActor private final class Rig {
    static let step = 1.0 / 60
    let window: Window
    let platform: FakePlatformWindow
    let model = BarModel()
    var timestamp = 100.0
    var pacingClock: UInt64 = 1_000_000_000

    init() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
        let model = model
        (window, platform) = try makeFakeWindow(device: device, size: 400, startsDisplayLink: true) { page(model) }
        window.drawsImmediatelyOnInput = true
        window.immediateInputClock = { [weak self] in self?.pacingClock ?? 0 }
        window.drawFrameIfNeeded()
    }

    /// One tick 1/60 s on; the frames it drew.
    @discardableResult func tick() -> Int {
        timestamp += Self.step
        pacingClock += UInt64(Self.step * 1_000_000_000)
        let before = window.framesDrawn
        platform.simulateTick(timestamp: timestamp)
        return window.framesDrawn - before
    }

    var barWidth: Float {
        guard let bar = window.lastScene.rects.first(where: { abs($0.bounds.size.height - 9 * scale) < 0.01 })
        else { return -1 }
        return bar.bounds.size.width / scale
    }

    var scale: Float { platform.scaleFactor }
}

/// **MN-BA 1.** After the hover move's own frame the wait draws nothing and leaves the link running; the tick 1.0 s
/// after the stamp draws the one frame that shows the tooltip, below the latest pointer. Mutations:
/// `isPending` drawing a frame again; dropped from `awaitsADeadline`; the link paused during the wait.
@MainActor @Test func theTooltipsWaitDrawsNoFrameAndOneShowsIt() throws {
    let rig = try Rig()
    rig.tick()
    rig.platform.simulateInput(moved(100, 100))
    #expect(rig.tick() == 1, "the hover move's own frame, which also stamps the wait")
    let stamped = rig.timestamp
    var drawn = 0
    while rig.timestamp + Rig.step < stamped + 1.0 - 1e-6 {
        drawn += rig.tick()
        #expect(rig.window.visibleTooltip == nil)
        #expect(rig.platform.pauseCalls.last != true, "the link ticks for the wait")
    }
    #expect(drawn == 0, "frames drawn during the wait: \(drawn)")
    var shown = rig.tick()
    if rig.window.visibleTooltip == nil { shown += rig.tick() }   // 60 × 1/60 may fall an ulp short of 1.0
    #expect(shown == 1, "one frame shows it")
    #expect(rig.timestamp - stamped < 1.0 + 1.5 * Rig.step)
    let tooltip = try #require(rig.window.visibleTooltip)
    #expect(tooltip.frame.origin == pt(100, 100 + TooltipPlacement.below))
    #expect(rig.window.lastScene.rects.contains {
        $0.bounds.origin.x == tooltip.frame.origin.x.value * rig.scale
            && $0.bounds.origin.y == tooltip.frame.origin.y.value * rig.scale
    }, "its panel is in that frame")
    #expect(rig.tick() == 0)
    #expect(rig.platform.pauseCalls.last == true, "shown and idle: paused")
}

/// **MN-BA 2** (`AN-AL`). The wait is no timer to immediate input: a key event claimed half way through it draws at
/// once, on the link's time now (an animation it starts runs from there), and the tooltip still shows on time.
/// Mutations: a pending tooltip declining an immediate draw; `frameTimestamp()` answering the last noted
/// tick's timestamp.
@MainActor @Test func aKeyDuringTheWaitDrawsAtOnceAndTheTooltipStillShowsOnTime() throws {
    let rig = try Rig()
    let model = rig.model
    rig.window.onInput = { event in
        guard case .keyUp = event else { return false }
        withAnimation(.linear(duration: 1)) { model.wide = true }
        return true
    }
    rig.tick()
    rig.platform.simulateInput(moved(100, 100))
    rig.tick()
    let stamped = rig.timestamp
    for _ in 0..<29 { rig.tick() }
    let before = rig.window.framesDrawn
    _ = rig.platform.simulateInput(.keyUp(KeyEvent(charactersIgnoringModifiers: "a", characters: "a",
                                                   modifiers: [], timestamp: 0)))
    #expect(rig.window.framesDrawn == before + 1, "drawn at once")
    #expect(abs(rig.barWidth - 10) < 0.01, "the animation's first frame")
    rig.tick()
    #expect(rig.barWidth > 10 && rig.barWidth < 16, "one tick into the animation: \(rig.barWidth)")
    while rig.window.visibleTooltip == nil, rig.timestamp < stamped + 2 { rig.tick() }
    let waited = rig.timestamp - stamped
    #expect(waited > 1.0 - 1e-6 && waited < 1.0 + 1.5 * Rig.step, "shown after \(waited)")
}

/// **MN-BA 3.** An open in-window menu's row waits the same way (`MN-AL`). Mutation: as **MN-BA 1**'s first two.
@MainActor @Test func aMenuRowTooltipsWaitDrawsNoFrame() throws {
    let rig = try Rig()
    rig.platform.presentsMenusNatively = false
    let attachment = ContextualAttachment(menu: { MenuItems([Button("Copy") {}.help("Copies")]) }, help: nil)
    try #require(rig.window.openContextMenu(attachment, isEnabled: true,
                                            declaringID: GlobalElementID(component: .positional(0), parent: nil),
                                            at: pt(100, 250), openingPress: false))
    rig.window.setNeedsRedraw()
    rig.window.drawFrameIfNeeded()
    let panel = try #require(rig.window.menuSession?.levels.first?.frame)
    rig.tick()
    rig.platform.simulateInput(moved(panel.origin.x.value + 20, panel.origin.y.value + panel.size.height.value / 2))
    rig.tick()
    var drawn = 0
    for _ in 0..<55 { drawn += rig.tick() }
    #expect(rig.window.visibleTooltip == nil)
    #expect(drawn == 0, "frames drawn during the wait: \(drawn)")
    for _ in 0..<8 { drawn += rig.tick() }
    #expect(rig.window.visibleTooltip?.text == "Copies")
    #expect(drawn == 1)
}
