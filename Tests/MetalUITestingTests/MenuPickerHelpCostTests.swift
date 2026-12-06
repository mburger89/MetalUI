import Foundation
@testable import MetalUI
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 474, `SE-D`. A `.menu` Picker whose options are plain `Text` (no `.help`, no wrapper) costs what it cost on master:
// the same element requests idle and with the menu open (11, measured on master `b70544ee`), and no more allocations (master: 1420 idle,
// 1859 open, this fixture). Allocations are Darwin only.

private struct PlainOptionsFixture: Component {
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: 4) {
            Picker("P", selection: .constant(1)) { Text("One").tag(1); Text("Two").tag(2); Text("Three").tag(3) }.pickerStyle(.menu)
        }.frame(width: Pixels(200), height: Pixels(120))
    }
}

@MainActor private func plainWindow() throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 120), options: .init(presentsMenusNatively: false)) { VStack(spacing: 0) { PlainOptionsFixture() } }
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func measure(_ w: TestWindow, _ body: () -> Void) throws -> (requests: Int, allocations: Int) {
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { body() })
    #else
    body()
    #endif
    return (w.lastFrameWork.elementRequests, allocations)
}

/// Mutation: record the option's title through the reflection lookup the alert uses (`AlertButtons.title(ofLabel:)`) for every
/// option (the allocations exceed master's).
@Test(.enabled(if: !rsVerifying)) @MainActor func aMenuPickerOfPlainTextCostsWhatItCostOnMaster() throws {
    _ = try plainWindow()   // warms the process-wide caches
    let w = try plainWindow()
    let idle = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
    try w.click(try w.elements(role: .popUpButton)[0])
    w.tick()
    let open = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
    #expect(w.window.menuSession != nil, "the menu is open")
    #expect(idle.requests == 11, "idle requests \(idle.requests)")
    #expect(open.requests == 11, "open requests \(open.requests)")
    #if canImport(Darwin)
    #expect(idle.allocations <= 1420, "idle allocations \(idle.allocations)")
    #expect(open.allocations <= 1859, "open allocations \(open.allocations)")
    #endif
}
