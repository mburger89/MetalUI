import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// `UC-A`: a desktop window pays nothing for the interface-traits seam. The literals were measured on the base commit
// `44ba8dce` (the merge of `mobile` at `8826425a`, before the seam): 37 element requests, 5339 allocations, 584,002 bytes; this
// branch measures the same.

private struct TenControls: Component {
    @State var on = false
    @State var text = "x"
    @State var value = 0.5
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: 4) {
            Text("Ten controls")
            Button("One") {}
            Button("Two") {}.buttonStyle(.borderedProminent)
            Toggle("Switch", isOn: $on)
            TextField("Name", text: $text)
            Slider(value: $value)
            Stepper("Count", value: .constant(1))
            Menu("Mode") { Button("A") {}; Button("B") {} }
            Picker("Pick", selection: .constant(1)) { Text("A").tag(1); Text("B").tag(2) }
            Divider()
        }.frame(width: Pixels(260), height: Pixels(300))
    }
}

/// **A desktop frame of ten controls costs what it cost before the seam.** Mutation: stamp the traits without the
/// `!= .desktop` condition (the idle frame allocates differently from the pin).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func aDesktopFrameCostsWhatItDid() throws {
    func make() throws -> TestWindow {
        let w = try harnessWindow(size: sz(260, 300)) { VStack(spacing: 0) { TenControls() } }
        for _ in 0..<5 { w.window.setNeedsRedraw(); w.tick() }
        return w
    }
    _ = try make()
    let w = try make()
    #if canImport(Darwin)
    let seen = try #require(countAllocatedBytes { w.window.setNeedsRedraw(); w.tick() })
    #expect(seen.allocations == 5339, "allocations \(seen.allocations)")
    #expect(seen.bytes <= 584_002, "bytes \(seen.bytes)")
    #else
    w.window.setNeedsRedraw(); w.tick()
    #endif
    #expect(w.lastFrameWork.elementRequests == 37, "requests \(w.lastFrameWork.elementRequests)")
}
