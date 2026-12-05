import Foundation
@testable import MetalUI
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 465, `MN-AV`: `menuIndicator(_:)`. SwiftUI's side is `docs/probes/swiftui-menu-indicator.swift` (arms `I0`..`I9`, `P0`..`P4`):
// the indicator shows for `.automatic` and `.visible` (text, `Label` and image-only labels alike) and `.hidden` removes it from a `Menu` and a
// `.menu` Picker, through containers, the nearest writer winning. Allocations are Darwin only (`countAllocations`).

private let miVerifyingNote: Comment =
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the allocation counts are not its to read"

private struct MenuCostFixture: Component {
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: 4) {
            Menu("Mode") { Button("One") {}; Button("Two") {}; Button("Three") {} }
            Menu { Button("More") {} } label: { Image(systemName: "ellipsis") }
            Picker("P", selection: .constant(1)) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu)
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

@MainActor private func menuCostWindow() throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 200), options: .init(presentsMenusNatively: false)) { VStack(spacing: 0) { MenuCostFixture() } }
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

/// **Menus with no `menuIndicator` cost what they cost on master** (`b8fc6144`, this fixture measured before the change: a text `Menu`, an
/// image-only `Menu` and a `.menu` Picker, one warm window first; 19 element requests and 2965 allocations for an idle frame, 19 and 3425
/// (3421 on a cold first window) for the frame after the text menu opened). With the change the indicator's `Text(String)` is cheaper than
/// the literal's path, 2929 and 3389, so the pins are the branch's exact numbers (a ceiling at master's would let 36 allocations through). Mutation: a per-frame registration for the indicator
/// (the idle allocations exceed master's).
@Test(.enabled(if: !rsVerifying, miVerifyingNote)) @MainActor func menusWithNoIndicatorModifierCostWhatTheyCostOnMaster() throws {
    _ = try menuCostWindow()   // warms the process-wide caches
    let w = try menuCostWindow()
    let idle = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
    #expect(idle.requests == 19, "idle requests \(idle.requests)")
    try w.click(try w.elements(role: .menuButton)[0])
    w.tick()
    let open = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
    #expect(w.window.menuSession != nil, "the menu is open")
    #expect(open.requests == 19, "open requests \(open.requests)")
    #if canImport(Darwin)
    #expect(idle.allocations == 2929, "idle allocations \(idle.allocations)")
    #expect(open.allocations == 3389, "open allocations \(open.allocations)")
    #endif
}
