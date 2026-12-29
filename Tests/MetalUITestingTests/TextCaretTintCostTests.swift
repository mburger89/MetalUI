import Foundation
import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// What the caret and selection colours of `TI-K` (record 541) cost: nothing. A frame of a focused field, with a caret
// and with a selection, asks master's element requests (literals measured over master's sources) and allocates no more
// with a tint than with `.tint(nil)` in the same process; absolute counts differ between machines (printed).

private let deterministic = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1"

private let counted: Comment = "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice and METALUI_VERIFY_LAYOUT_MEMO=1 recomputes every layout hit"

#if canImport(Darwin)
/// The least of three windows' focused caret frame and focused selection frame, and each one's element requests.
@MainActor private func cost(tint: Color?) throws -> (requests: [Int], caret: Int, selection: Int) {
    var least = (caret: Int.max, selection: Int.max)
    var requests: [Int] = []
    for _ in 0..<3 {
        let window = try harnessWindow(size: sz(300, 300), recordsLayout: false) {
            VStack(spacing: Pixels(4)) {
                TextField("", text: .constant("one two")).frame(width: Pixels(200))
                TextField("", text: .constant("three"), axis: .vertical).frame(width: Pixels(200))
                TextEditor(text: .constant("four\nfive")).frame(width: Pixels(200), height: Pixels(60))
            }.tint(tint)
        }
        window.clearTheFirstDrawSeat()
        window.typeKey(.tab)
        for _ in 0..<6 { window.window.setNeedsRedraw(); window.tick() }
        window.window.setNeedsRedraw()
        least.caret = min(least.caret, try #require(countAllocations { window.tick() }))
        requests = [window.lastFrameWork.elementRequests]
        window.typeKey(.init("a"), modifierFlags: .command)
        for _ in 0..<6 { window.window.setNeedsRedraw(); window.tick() }
        window.window.setNeedsRedraw()
        least.selection = min(least.selection, try #require(countAllocations { window.tick() }))
        requests.append(window.lastFrameWork.elementRequests)
    }
    return (requests, least.caret, least.selection)
}
#endif

@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, counted)) @MainActor
func aFocusedFieldsCaretAndSelectionColoursCostNothing() throws {
    #if canImport(Darwin)
    let plain = try cost(tint: nil), tinted = try cost(tint: Color(red: 0.7, green: 0.5, blue: 0.9))
    print("CARETTINT-COST plain=\(plain) tinted=\(tinted) deterministic=\(deterministic)")
    #expect(plain.requests == [6, 6], "\(plain.requests)")
    #expect(tinted.requests == plain.requests, "\(tinted.requests)")
    if deterministic {
        #expect(tinted.caret <= plain.caret, "caret \(tinted.caret) against \(plain.caret)")
        #expect(tinted.selection <= plain.selection, "selection \(tinted.selection) against \(plain.selection)")
    }
    #endif
}
