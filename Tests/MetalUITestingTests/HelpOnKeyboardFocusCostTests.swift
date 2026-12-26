import Foundation
@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 530 (`MN-AY`): what a window that does not opt in pays. Element requests are pinned at master `ffde1707`'s
// (measured there with the same trees); allocations are compared with a **same-process control** whose help regions
// carry no static text (`help { _ in }` beside `accessibilityHint`), which no line of the feature ever reads. No
// absolute allocation pin: those differ by host.

private struct HelpRows: Component {
    var content: some ElementGroup {
        VStack(spacing: Pixels(4)) {
            ForEach(0..<12, id: \.self) { Button("Row \($0)") {}.help("Help \($0)") }
        }
    }
}

private struct ProvidedRows: Component {
    var content: some ElementGroup {
        VStack(spacing: Pixels(4)) {
            ForEach(0..<12, id: \.self) { row in
                Button("Row \(row)") {}.help { _ in "Help \(row)" }.accessibilityHint("Help \(row)")
            }
        }
    }
}

private struct OptedInRows: Component {
    var content: some ElementGroup { HelpRows().helpOnKeyboardFocus() }
}

struct KeyboardHelpCost: CustomStringConvertible {
    var idleRequests = 0, idle = Int.max, tabRequests = 0, tab = Int.max
    var description: String { "idle \(idleRequests) requests \(idle) allocations, tab \(tabRequests) requests \(tab) allocations" }
}

#if canImport(Darwin)
/// The least allocations of three fresh windows: a settled redraw, and a Tab's twelve-row cycle with its frames.
@MainActor private func cost<Page: ElementGroup>(_ page: @escaping @MainActor () -> Page) async throws -> KeyboardHelpCost {
    var least = KeyboardHelpCost()
    for _ in 0..<3 {
        let w = try harnessWindow(size: sz(300, 500)) { VStack(spacing: Pixels(0)) { page() } }
        try await w.runUntilIdle()
        for _ in 0..<24 { w.typeKey(.tab) }
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        w.window.setNeedsRedraw()
        least.idle = min(least.idle, try #require(countAllocations { w.tick() }))
        least.idleRequests = w.lastFrameWork.elementRequests
        least.tab = min(least.tab, try #require(countAllocations { for _ in 0..<12 { w.typeKey(.tab) } }))
        least.tabRequests = w.lastFrameWork.elementRequests
    }
    return least
}
#endif

/// Without the modifier a Tab and an idle frame cost what they did: master's element requests, and no more allocations
/// than the control. With it, the same requests. **Mutations:** the environment read for every contextual region, the
/// attachment copied without the opt-in, or the opted-in check before the walk removed; the copy made twice (the opted-in
/// bound).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func aWindowWithoutTheModifierCostsWhatItDid() async throws {
    #if canImport(Darwin)
    _ = try await cost { ProvidedRows() }  // warm the process's one-time caches
    _ = try await cost { HelpRows() }
    let control = try await cost { ProvidedRows() }
    let plain = try await cost { HelpRows() }
    let optedIn = try await cost { OptedInRows() }
    print("MN-AY cost: control \(control), plain \(plain), opted in \(optedIn)")
    #expect(plain.idleRequests == masterIdleRequests && plain.tabRequests == masterTabRequests, "\(plain)")
    #expect(plain.idle <= control.idle, "idle: \(plain.idle) against \(control.idle)")
    #expect(plain.tab <= control.tab, "Tab: \(plain.tab) against \(control.tab)")
    #expect(optedIn.idleRequests == plain.idleRequests && optedIn.tabRequests == plain.tabRequests, "\(optedIn)")
    // The opt-in's own allocations, over the same tree without it in the same process: the measured difference, a bound.
    #expect(optedIn.idle <= plain.idle + optedInIdleExtra, "opted in idle: \(optedIn.idle) against \(plain.idle)")
    #expect(optedIn.tab <= plain.tab + optedInTabExtra, "opted in Tab: \(optedIn.tab) against \(plain.tab)")
    #endif
    #expect(MemoryLayout<Hitbox>.stride == 736)
}

private let masterIdleRequests = 37, masterTabRequests = 37
/// What opting in adds for twelve rows: the region's copy at each registration, and a Tab's schedule and tooltip.
private let optedInIdleExtra = 21, optedInTabExtra = 900
