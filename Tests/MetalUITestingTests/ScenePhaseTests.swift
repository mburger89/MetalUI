import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// Record (Task 3), `UK-C`: `EnvironmentValues.scenePhase`. SwiftUI's `ScenePhase` is `.background < .inactive < .active`; a window's
// phase comes from its platform window (`PlatformWindow.scenePhase`, `.active` by default, as every desktop window is) and the
// window stamps it into the root environment only while it is not `.active`, so a desktop frame does no new work.

private final class PhaseLog {
    var phases: [ScenePhase] = []
    var changes: [String] = []
    func note(_ phase: ScenePhase) -> ScenePhase { phases.append(phase); return phase }
}

private struct PhaseReader: Component {
    @Environment(\.scenePhase) var phase
    let log: PhaseLog
    var content: some ElementGroup {
        Text("phase=\(log.note(phase))")
            .onChange(of: phase) { old, new in log.changes.append("\(old)→\(new)") }
    }
}

/// **The phase is `.active` by default** (a bare value, a desktop window), and `ScenePhase` orders as SwiftUI's does.
/// Mutation: the key's default `.background` (the view reads `.background`).
@Test @MainActor func theScenePhaseIsActiveByDefault() throws {
    let log = PhaseLog()
    let w = try harnessWindow { VStack(spacing: 0) { PhaseReader(log: log) } }
    _ = try w.element(label: "phase=active")
    #expect(EnvironmentValues().scenePhase == .active)
    #expect(ScenePhase.background < .inactive && ScenePhase.inactive < .active)
    #expect(w.platformWindow.scenePhase == .active)
}

/// **A phase change reaches the environment and `onChange` fires once with `(.active, .background)`; the way back is
/// reported too.** Mutation: drop `Window`'s `onScenePhaseChange` install (the view keeps reading `.active`), or the
/// stamp in `buildAndAdoptFrame` (the same).
@Test @MainActor func aPhaseChangeReachesTheEnvironmentAndOnChange() throws {
    let log = PhaseLog()
    let w = try harnessWindow { VStack(spacing: 0) { PhaseReader(log: log) } }
    w.setScenePhase(.background)
    _ = try w.element(label: "phase=background")
    #expect(log.changes == ["active→background"])
    w.setScenePhase(.inactive)
    _ = try w.element(label: "phase=inactive")
    w.setScenePhase(.active)
    _ = try w.element(label: "phase=active")
    #expect(log.changes == ["active→background", "background→inactive", "inactive→active"])
}

/// **A report of the phase the window already has does not repaint (`controlActiveState`'s reason).** Mutation: drop the
/// `didSet` guard on `Window.scenePhase`.
@Test @MainActor func aRepeatedPhaseDoesNotRepaint() throws {
    let w = try harnessWindow { VStack(spacing: 0) { Text("x") } }
    w.platformWindow.simulateScenePhase(.active)
    #expect(!w.window.needsRedraw)
    w.platformWindow.simulateScenePhase(.inactive)
    #expect(w.window.needsRedraw)
}

private struct SPCostFixture: Component {
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: 4) {
            Text("Scene phase")
            Button("One") {}
            Menu("Mode") { Button("One") {}; Button("Two") {} }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

/// **A desktop frame costs what it cost before the scene phase existed** (`.active` stamps nothing): an idle frame of this
/// fixture, one warm window first, asked 10 element requests and allocated 1415 before the change (measured on
/// `acbf99fd`, this branch's parent). Mutation: an allocating line at the stamp site run on every frame (1424 allocations against the pin). Stamping the default value unconditionally is free: an environment write allocates nothing, so the guard is for the work, not the bytes.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func aDesktopFrameCostsWhatItDidWithScenePhase() throws {
    func make() throws -> TestWindow {
        let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: 0) { SPCostFixture() } }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        return w
    }
    _ = try make()
    let w = try make()
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    #else
    w.window.setNeedsRedraw(); w.tick()
    #endif
    #expect(w.lastFrameWork.elementRequests == 10, "requests \(w.lastFrameWork.elementRequests)")
    #if canImport(Darwin)
    #expect(allocations <= 1415, "allocations \(allocations)")
    #endif
}
