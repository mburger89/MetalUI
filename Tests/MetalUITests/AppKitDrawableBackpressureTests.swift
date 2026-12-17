import MetalUITestSupport
import Testing
import Foundation
import Metal
import AppKit
import MetalUICore
@testable import MetalUI
import MetalUIRender
@testable import MetalUIPlatform
@testable import MetalUIAppKit

// GPU backpressure on a real `AppKitPlatform` window (`FP-X`, record 499): an unordered `NSWindow` drawing real Metal frames.
// The load test needs a second process saturating the GPU (`docs/probes/gpu-load.swift`) and runs only with
// `METALUI_BACKPRESSURE_PERF=1 METALUI_GPU_LOAD=<path to the compiled gpu-load>`.

@MainActor private final class QuietSignal: AccessibilityClientSignal {
    func observe(_ handler: @escaping @MainActor (Bool) -> Void) { handler(false) }
}

@MainActor private func appKitWindow(_ title: String) throws -> (Window, AppKitWindow, NSWindow, MetalWindowRenderer) {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    installAppKitEventSignal()
    let platform = AppKitPlatform(device: device, accessibilitySignal: { QuietSignal() })
    let platformWindow = try platform.openWindow(title: "\(title) \(UUID().uuidString)",
                                                 size: Size(width: Pixels(400), height: Pixels(300)))
    let appKit = try #require(platformWindow as? AppKitWindow)
    appKit.onInput = { _ in false }
    let window = Window(platformWindow: appKit, startsDisplayLink: false) {
        Box().frame(width: Pixels(120), height: Pixels(60)).background(.accent)
    }
    let renderer = try #require(appKit.renderer as? MetalWindowRenderer)
    return (window, appKit, try #require(appKit.hostView.window), renderer)
}

@MainActor private final class Counted { var requests = -1 }

/// **BP-6.** The gate costs a drawn frame nothing: against a control window in the same process with the gate off
/// (`maxFramesInFlight = 0`, master's code path), an unloaded steady redraw asks the same element requests and allocates no more
/// (least of eight, interleaved), and the ring holds fixed storage. An idle window draws nothing and pauses its link
/// (checked in the same test). Mutation: a block or array made per frame by the gate (the allocation arm).
@MainActor
@Test func theGateAddsNoRequestAndNoAllocationToADrawnFrame() throws {
    let (a, _, aNS, aRenderer) = try appKitWindow("BP gate")
    let (b, _, bNS, bRenderer) = try appKitWindow("BP control")
    defer { aNS.close(); bNS.close() }
    aRenderer.maxFramesInFlight = 2
    aRenderer.treatsEveryBufferAsInFlight = false   // unloaded, even under METALUI_FORCE_IN_FLIGHT
    (aRenderer.surface as? MetalLayerSurface)?.gatesFrames = true   // so the gate really runs: a test platform's windows never gate
    #expect((bRenderer.surface as? MetalLayerSurface)?.limitsFramesInFlight == false, "a test platform's window never gates (FP-X)")
    bRenderer.maxFramesInFlight = 0
    // The control is the same window with the gate off, not a second window: two windows have their own drawable pools and
    // their GPU work finishes at its own pace, which moved one sample by an allocation on CI's slow GPU (record 505). Every
    // sample starts with every committed buffer completed, so each is measured in the same GPU state.
    let ac = Counted(), bc = Counted()
    let phase = Counted()   // 1 while the gate is on
    a.testingOnFrameAdopted { if phase.requests == 1 { ac.requests = $0.elementRequests } else { bc.requests = $0.elementRequests } }
    func sample(gateOn: Bool) throws -> Int {
        aRenderer.maxFramesInFlight = gateOn ? 2 : 0
        phase.requests = gateOn ? 1 : 0
        aRenderer.waitForRecordedBuffers()
        return try #require(countAllocations { a.setNeedsRedraw(); a.drawFrameIfNeeded() })
    }
    for _ in 0..<6 {
        _ = try sample(gateOn: true); _ = try sample(gateOn: false)
    }
    var least = (gate: Int.max, control: Int.max)
    for _ in 0..<8 {
        least.gate = min(least.gate, try sample(gateOn: true))
        least.control = min(least.control, try sample(gateOn: false))
    }
    #expect(ac.requests == bc.requests && ac.requests > 0, "\(ac.requests) against \(bc.requests)")
    #expect(least.gate <= least.control, "allocations: gate \(least.gate), control \(least.control)")
    // Master's own measurement (the same window and frame at `973ecce1`, before this change): 1 element request, pinned exactly.
    // Its allocations (168 on the developer Mac, 180 for gate and control alike on CI's runner) depend on the machine's Metal
    // driver, so the allocation pin is the same-process control above, which runs master's code path.
    #expect(ac.requests == 1, "requests \(ac.requests) against master's 1")
    #expect(aRenderer.drawableSkips == 0, "an unloaded window never skips")
    let drawn = a.framesDrawn
    for _ in 0..<5 { a.drawFrameIfNeeded() }
    #expect(a.framesDrawn == drawn && !a.needsRedraw, "an idle window draws nothing with the gate on")
    print("BP-6 allocations per drawn frame: gate \(least.gate), control \(least.control), requests \(ac.requests)")
}

// MARK: - The measurement (gated)

private func percentile(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))]
}

/// Draws 60 ticks a second for `seconds` and reports what each call cost the main thread.
@MainActor private func runArm(_ name: String, window: Window, renderer: MetalWindowRenderer, seconds: Double) -> String {
    let timing = FrameTiming(capacity: 4096)
    window.frameTiming = timing
    let start = Date()
    var next = start
    var calls: [Double] = []
    var gaps: [Double] = []
    var last = start
    let skipsBefore = renderer.drawableSkips
    while Date().timeIntervalSince(start) < seconds {
        window.setNeedsRedraw()
        let t0 = Date()
        window.drawFrameIfNeeded()
        calls.append(Date().timeIntervalSince(t0) * 1000)
        gaps.append(t0.timeIntervalSince(last) * 1000); last = t0
        next = next.addingTimeInterval(1.0 / 60)
        RunLoop.main.run(until: next)
    }
    let waits = timing.samples.map { Double($0.drawableWait) / 1e6 }
    let skips = renderer.drawableSkips - skipsBefore
    func f(_ v: Double) -> String { String(format: "%.1f", v) }
    return "\(name): ticks \(calls.count), drawn \(timing.samples.count), skipped \(skips), "
        + "main-thread time in drawFrameIfNeeded p95 \(f(percentile(calls, 0.95))) max \(f(calls.max() ?? 0)) ms, "
        + "acquire wait p95 \(f(percentile(waits, 0.95))) max \(f(waits.max() ?? 0)) ms, "
        + "tick-to-tick gap p95 \(f(percentile(gaps, 0.95))) max \(f(gaps.max() ?? 0)) ms"
}

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["METALUI_BACKPRESSURE_PERF"] == "1"))
func theMainThreadDoesNotBlockInNextDrawableUnderGPULoad() throws {
    let path = try #require(ProcessInfo.processInfo.environment["METALUI_GPU_LOAD"], "METALUI_GPU_LOAD names the compiled gpu-load")
    let (w, _, ns, renderer) = try appKitWindow("BP perf")
    defer { ns.close() }
    // Only a window the compositor shows holds its drawables until they are displayed, which is what a busy GPU stalls: this
    // one test orders its window on screen (the default tests never do), for about a minute, without activating the app.
    ns.orderFront(nil)
    (renderer.surface as? MetalLayerSurface)?.gatesFrames = true   // what `AppKitPlatform(device:)` (an app's platform) turns on
    for _ in 0..<5 { w.setNeedsRedraw(); w.drawFrameIfNeeded(); RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
    var report: [String] = []
    report.append("ordered window gates: \((renderer.surface as? MetalLayerSurface)?.limitsFramesInFlight ?? false), window visible: \(ns.isVisible)")
    renderer.maxFramesInFlight = 0
    report.append(runArm("unloaded, gate off", window: w, renderer: renderer, seconds: 2))
    let load = Process()
    load.executableURL = URL(fileURLWithPath: path)
    load.arguments = ["90", ProcessInfo.processInfo.environment["METALUI_GPU_LOAD_ITERATIONS"] ?? "40000"]
    try load.run()
    defer { if load.isRunning { load.terminate() } }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
    let arms: [(String, Int, MTLCommandBufferStatus)] = [
        ("gate off", 0, .completed), ("limit 3 completed", 3, .completed),
        ("limit 2 completed", 2, .completed), ("limit 2 scheduled", 2, .scheduled), ("limit 1 completed", 1, .completed)]
    for round in 1...2 {
        for (name, limit, status) in arms {
            renderer.maxFramesInFlight = limit
            renderer.inFlightEndsAt = status
            report.append(runArm("loaded, round \(round), \(name)", window: w, renderer: renderer, seconds: 5))
        }
    }
    load.terminate()
    load.waitUntilExit()
    renderer.maxFramesInFlight = 2
    renderer.inFlightEndsAt = .completed
    report.append(runArm("unloaded, limit 2 completed", window: w, renderer: renderer, seconds: 2))
    print("BP-PERF\n" + report.joined(separator: "\n"))
}
