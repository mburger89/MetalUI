@testable import MetalUI
import MetalUITesting
import Observation
import Testing

// The keyed styled leaf's key covers the line spacing (`TE-AZ`, `BM-R`): a leaf the layout memo would otherwise reuse is
// measured again when the spacing changes.

@MainActor @Observable private final class SpacingKnob { var spacing = 0.0 }

private struct KeyedRuns: Component {
    let knob: SpacingKnob
    var content: some ElementGroup {
        let content = TextContent.runs([TextRunRequest(string: "one\ntwo"), TextRunRequest(string: " tail", kerning: 1)])
        return VStack(alignment: .leading, spacing: Pixels(0)) {
            ProposalText(content: content).keyingRichLayout().id("t").lineSpacing(knob.spacing)
        }
    }
}

/// **Mutation:** `lineSpacing` dropped from `RichTextLeafKey`.
@Test(.enabled(if: !layoutMemoVerifying)) @MainActor func aKeyedStyledLeafIsMeasuredAgainWhenTheSpacingChanges() throws {
    let knob = SpacingKnob()
    let window = try harnessWindow { VStack(spacing: Pixels(0)) { KeyedRuns(knob: knob) } }
    for _ in 0..<3 { window.window.setNeedsRedraw(); window.tick() }
    let plain = try window.frame(ofID: "t").size.height.value
    knob.spacing = 10
    window.window.setNeedsRedraw()
    window.tick()
    #expect(try window.frame(ofID: "t").size.height.value == plain + 10)
}
