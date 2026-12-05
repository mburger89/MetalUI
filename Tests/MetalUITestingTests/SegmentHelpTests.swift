@testable import MetalUI
import MetalUICore
import MetalUITestSupport
import MetalUITesting
import Testing

// `SE-C`: `.help` written on one option of a segmented `Picker` is that segment's tooltip and
// accessibility help; `.disabled` on one option is ignored as in SwiftUI (probe
// `swiftui-segment-disabled-help.swift` D1/H1/DH/SD); the whole-Picker `.disabled` disables every segment.
// `@testable` for `Window.visibleTooltip`; the headless window, nothing sleeps.

private enum Variant { case help, disabledOption, whole }

private struct HelpPicker: Component {
    @State var mode = 0
    let variant: Variant
    var content: some ElementGroup {
        switch variant {
        case .help:
            Picker("Mode", selection: $mode) {
                Text("A").tag(0); Text("B").help("Widen the pane").tag(1); Text("C").tag(2)
            }.pickerStyle(.segmented)
        case .disabledOption:
            Picker("Mode", selection: $mode) {
                Text("A").tag(0); Text("B").disabled(true).help("Widen the pane").tag(1); Text("C").tag(2)
            }.pickerStyle(.segmented)
        case .whole:
            Picker("Mode", selection: $mode) { Text("A").tag(0); Text("B").tag(1); Text("C").tag(2) }
                .pickerStyle(.segmented).disabled(true)
        }
    }
}

private struct PlainPicker: Component {
    @State var mode = 0
    var content: some ElementGroup {
        Picker("Mode", selection: $mode) { Text("A").tag(0); Text("B").tag(1); Text("C").tag(2) }.pickerStyle(.segmented)
    }
}

@MainActor private func window(_ variant: Variant) throws -> TestWindow {
    try harnessWindow { VStack(spacing: 0) { HelpPicker(variant: variant) } }
}

/// SE-C 1. The option's help is its segment's accessibility help only. Mutation: drop the `axNode`
/// hint line in `makeChrome` (reddens).
@Test @MainActor func aSegmentsHelpIsItsAccessibilityHelpAndOnlyItsOwn() throws {
    let segments = try window(.help).elements(role: .radioButton)
    try #require(segments.count == 3)
    #expect(segments.map(\.hint) == [nil, "Widen the pane", nil])
}

/// SE-C 2. The tooltip shows over the whole segment, its padding included (the content's text is 9 points
/// wide in a 33-point segment), and over no other. Mutation: drop the `contextual` line in `makeChrome`
/// (the padding arms redden).
@Test @MainActor func aSegmentsHelpShowsOverItsWholeHitAreaAndNoOtherSegments() throws {
    let w = try window(.help)
    let segments = try w.elements(role: .radioButton)
    func tooltip(at point: Point<Pixels>) -> String? {
        w.hover(at: Point(x: Pixels(-5), y: Pixels(-5)))
        w.advance(by: 2)
        w.hover(at: point)
        w.advance(by: 2)
        return w.window.visibleTooltip?.text
    }
    let b = segments[1].frame
    let y = b.origin.y + b.size.height / 2
    #expect(tooltip(at: Point(x: b.origin.x + Pixels(3), y: y)) == "Widen the pane", "the padding left of the label")
    #expect(tooltip(at: Point(x: b.origin.x + b.size.width - Pixels(3), y: y)) == "Widen the pane", "the padding right of it")
    #expect(tooltip(at: Point(x: b.origin.x + b.size.width / 2, y: y)) == "Widen the pane", "over the label")
    for other in [segments[0], segments[2]] {
        let f = other.frame
        #expect(tooltip(at: Point(x: f.origin.x + Pixels(3), y: f.origin.y + f.size.height / 2)) == nil)
    }
}

/// SE-C 3. `.disabled` on one option is ignored, as SwiftUI's (probe D1, DH, SD): every segment is
/// enabled and a click on that segment selects it, its help still on.
@Test @MainActor func aDisabledOptionIsStillEnabledAndSelectable() throws {
    let w = try window(.disabledOption)
    let segments = try w.elements(role: .radioButton)
    let enabled = segments.map(\.isEnabled)
    #expect(enabled == [true, true, true])
    try w.click(segments[1])
    let after = try w.elements(role: .radioButton)
    #expect(after.map(\.isSelected) == [false, true, false])
    #expect(after[1].hint == "Widen the pane")
}

/// SE-C 4. `.disabled` on the whole Picker disables every segment and a click selects nothing (probe WD).
@Test @MainActor func aDisabledPickerDisablesEverySegment() throws {
    let w = try window(.whole)
    let segments = try w.elements(role: .radioButton)
    let enabled = segments.map(\.isEnabled)
    #expect(enabled == [false, false, false])
    try w.click(segments[2])
    let selected = try w.elements(role: .radioButton).map(\.isSelected)
    #expect(selected == [true, false, false])
}

#if canImport(Darwin)  // `countAllocations` exists only on Darwin (`PA-J`)
/// `Element.tag` spelled through a generic helper, so the option takes the plain overload (no help read).
@MainActor private func plainTag<E: Element>(_ element: E, _ value: Int) -> TaggedElement<E> { element.tag(value) }

private struct ControlPicker: Component {
    @State var mode = 0
    var content: some ElementGroup {
        Picker("Mode", selection: $mode) {
            plainTag(Text("A"), 0); plainTag(Text("B"), 1); plainTag(Text("C"), 2)
        }.pickerStyle(.segmented)
    }
}

/// SE-C 5. A segmented picker with no per-option help costs what the plain `Element.tag` path costs, in the same
/// process: 12 element requests idle and after a selection change, and the same allocations (on master
/// `b8fc6144`, 2236 and 2201 alone; a full run's warm process counts differently, so the control is in-process).
/// Mutation: a dynamic `as? any StyledElement` read in `Element.tag` (reddens the allocation arms).
@Test @MainActor func aPickerWithoutOptionHelpCostsWhatItDid() throws {
    func measure<C: Component>(_ make: @escaping @MainActor () -> C) throws -> (idle: Int, changed: Int) {
        let w = try harnessWindow { VStack(spacing: 0) { make() } }
        w.window.setNeedsRedraw(); w.tick(); w.tick()
        let idle = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
        #expect(w.lastFrameWork.elementRequests == 12)
        let segments = try w.elements(role: .radioButton)
        try w.click(segments[2])
        let changed = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
        #expect(w.lastFrameWork.elementRequests == 12)
        return (idle, changed)
    }
    _ = try measure { PlainPicker() }   // warm the process
    let control = try measure { ControlPicker() }
    let plain = try measure { PlainPicker() }
    #expect(plain.idle == control.idle, "idle \(plain.idle) against \(control.idle)")
    #expect(plain.changed == control.changed, "after a selection change \(plain.changed) against \(control.changed)")
}
#endif
