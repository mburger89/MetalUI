import Testing
import MetalUICore
@testable import MetalUI
import MetalUITesting

// GPU backpressure (`FP-X`, record 499): a renderer that declines a frame because the GPU is too far behind makes `beginFrame()`
// answer `nil` without blocking, so the window takes its ordinary "no drawable" path (dirty, link ticking, retry) and the skips
// are counted on the next recorded sample. The Metal gate itself is `DrawableBackpressureRendererTests`.

@MainActor private func backpressureWindow(_ timing: FrameTiming?) throws -> TestWindow {
    let window = try harnessWindow { Box().frame(width: Pixels(40), height: Pixels(40)).background(.accent) }
    window.window.frameTiming = timing
    window.window.setNeedsRedraw()
    window.tick()   // the first recorded frame, so the timing is bound
    return window
}

/// **BP-1.** A frame the renderer skips for backpressure leaves the window dirty and drawing nothing, the display link is not
/// paused (it keeps ticking until a frame is drawn), and the first tick after the GPU catches up draws. Mutations: the skip
/// path pausing the link (the pause arm); the window clearing `needsRedraw` on a nil `beginFrame` (the dirty arm).
@Test @MainActor func aSkippedFrameStaysDirtyKeepsTheLinkTickingAndDrawsWhenTheGPUCatchesUp() throws {
    let window = try backpressureWindow(nil)
    let renderer = window.platformWindow.headlessRenderer
    window.window.setNeedsRedraw()
    renderer.isBackpressured = true
    let drawn = window.framesDrawn
    let pauses = window.window.pausesEntered
    for _ in 0..<5 { window.tick() }
    #expect(window.framesDrawn == drawn, "nothing drawn while the GPU is behind")
    #expect(window.window.needsRedraw, "the window stays dirty")
    #expect(window.window.pausesEntered == pauses, "the link is never paused while a frame is owed")
    #expect(renderer.drawableSkips == 5)
    renderer.isBackpressured = false
    window.tick()
    #expect(window.framesDrawn == drawn + 1 && !window.window.needsRedraw, "the next tick draws the latest state")
}

/// **BP-2.** The skips land on the next recorded sample (`FrameTimingSample.drawableSkips`), once: a frame after them reads 0, a
/// window that never skipped reads 0, and a skip before the recorder was attached is not its. The trace line names a nonzero
/// count (`skips=3`) and none otherwise. Mutations: the count never reset after a sample (the second arm); the count read from
/// the renderer's total instead of its change since the last sample (the third arm); the trailer dropped (the last arm).
@Test @MainActor func skipsLandOnTheNextRecordedSampleOnce() throws {
    let timing = FrameTiming(capacity: 16)
    let window = try backpressureWindow(nil)   // a skip before any recorder exists
    let renderer = window.platformWindow.headlessRenderer
    renderer.isBackpressured = true
    window.window.setNeedsRedraw()
    window.tick()
    renderer.isBackpressured = false
    window.window.frameTiming = timing
    window.window.setNeedsRedraw()
    window.tick()
    #expect(timing.last?.drawableSkips == 0, "a skip before recording is not the recorder's: \(String(describing: timing.last?.drawableSkips))")
    renderer.isBackpressured = true
    for _ in 0..<3 { window.window.setNeedsRedraw(); window.tick() }
    renderer.isBackpressured = false
    window.tick()
    #expect(timing.last?.drawableSkips == 3, "\(String(describing: timing.last?.drawableSkips))")
    window.window.setNeedsRedraw()
    window.tick()
    #expect(timing.last?.drawableSkips == 0, "counted once")
    var sample = FrameTimingSample(frameIndex: 0, start: 1_000)
    #expect(!FrameTiming.traceLine(for: sample, interval: nil).contains("skips="), "none when nothing skipped")
    sample.drawableSkips = 3
    #expect(FrameTiming.traceLine(for: sample, interval: nil).contains(" skips=3"))
}
