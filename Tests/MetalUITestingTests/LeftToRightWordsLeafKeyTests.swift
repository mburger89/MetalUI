@testable import MetalUI
import MetalUITesting
import Observation
import Testing

// The leaf keys cover `leftToRightWords` (`TE-BA`): a string whose override the option neutralises can measure a
// different width (the portable system kerns a right-to-left run in its drawn order), and a leaf the layout memo would
// reuse is measured again.

@MainActor @Observable private final class OrderKnob { var on = false }

private let overridden = "rm \u{202E}r. y, F. P, T. r, Y. A\" 'J 7. 1. L' r- -T"

private struct Leaves: Component {
    let knob: OrderKnob
    let keyedRuns: Bool
    var content: some ElementGroup {
        let content = TextContent.runs([TextRunRequest(string: overridden), TextRunRequest(string: " Wa", kerning: 1)])
        return VStack(alignment: .leading, spacing: Pixels(0)) {
            if keyedRuns {
                ProposalText(content: content).keyingRichLayout().id("t").leftToRightWords(knob.on)
            } else {
                ProposalText(overridden).id("t").leftToRightWords(knob.on)
            }
        }
    }
}

/// **Mutations:** `leftToRightWords` dropped from `TextLeafKey`, or from `RichTextLeafKey`.
@Test(.enabled(if: !layoutMemoVerifying), arguments: [false, true]) @MainActor
func aLeafIsMeasuredAgainWhenTheWordOrderChanges(_ keyedRuns: Bool) throws {
    let knob = OrderKnob()
    func width(_ window: TestWindow) throws -> Float { try window.frame(ofID: "t").size.width.value }
    func window() throws -> TestWindow {
        let window = try harnessWindow(size: sz(2000, 300)) {
            VStack(spacing: Pixels(0)) { Leaves(knob: knob, keyedRuns: keyedRuns) }.font(.system(size: 40))
        }
        for _ in 0..<3 { window.window.setNeedsRedraw(); window.tick() }
        return window
    }
    knob.on = true
    let ordered = try width(window())
    knob.on = false
    let live = try window()
    #expect(try width(live) != ordered, "the string must measure differently, or this shows nothing")
    knob.on = true
    live.window.setNeedsRedraw()
    live.tick()
    #expect(try width(live) == ordered)
}
