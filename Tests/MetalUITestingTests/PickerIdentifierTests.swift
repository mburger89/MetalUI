import Foundation
import MetalUI
import MetalUITestSupport
import MetalUITesting
import Testing

// Record 498 (probe `swiftui-picker-identifier.swift`): where `.accessibilityIdentifier(_:)` written on a titled `Picker` lands.
// SwiftUI: on the control alone, never on the title's static text, whichever style, whether the modifier is written before or
// after `.pickerStyle`, with `.labelsHidden()` and inside a `Form` (`M1`..`M6`, `S1`, `R1`); a Toggle, TextField and Slider
// publish the control only (`T1`, `F1`, `L1`). A container still overwrites its children (`X1`, DA-A).

private struct Options: Component {
    @State var v = 1
    let style: Int   // 0 menu, 1 menu with the modifier first, 2 menu labelsHidden, 3 segmented, 4 radioGroup, 5 none declared
    var content: some ElementGroup {
        switch style {
        case 0: Picker("Permission", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }
            .pickerStyle(.menu).accessibilityIdentifier("c")
        case 1: Picker("Permission", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }
            .accessibilityIdentifier("c").pickerStyle(.menu)
        case 2: Picker("Permission", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }
            .pickerStyle(.menu).labelsHidden().accessibilityIdentifier("c")
        case 3: Picker("Permission", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }
            .pickerStyle(.segmented).accessibilityIdentifier("c")
        case 4: Picker("Permission", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }
            .pickerStyle(.radioGroup).accessibilityIdentifier("c")
        default: Picker("Permission", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu)
        }
    }
}

private struct Container: Component {
    @State var v = 1
    var content: some ElementGroup {
        HStack {
            Text("Permission")
            Picker("Permission", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu).labelsHidden()
        }.accessibilityIdentifier("c")
    }
}

@MainActor private func tree<Root: Component>(_ root: Root) throws -> TestWindow {
    let window = try harnessWindow(options: .init(accessibilityClientActive: true)) { VStack { root } }
    window.window.setNeedsRedraw(); window.tick()
    return window
}

/// `M1`/`M2`/`M5`: a menu Picker's identifier is the pop-up button's alone, before or after `.pickerStyle`; the title keeps its text.
/// Mutation: drop the box-handler strip in `Picker.prepaint` (the generic box distributes it over the title again).
@Test(arguments: [0, 1]) @MainActor func aMenuPickersIdentifierNamesThePopUpButtonAlone(style: Int) throws {
    let window = try tree(Options(style: style))
    let matches = try window.elements(where: { $0.identifier == "c" })
    #expect(matches.count == 1, "matches \(matches.map { "\($0.role) \($0.label ?? "-")" })")
    #expect(matches.first?.role == AccessibilityRole.popUpButton)
    #expect(matches.first?.label == "Permission")
    let title = try window.elements(where: { $0.role == AccessibilityRole.staticText })
    #expect(title.count == 1 && title[0].value == "Permission" && title[0].identifier == nil)
}

/// `M3`: `.labelsHidden()` is one element, the pop-up button, labelled by the title. Mutation: lose the identifier on the button.
@Test @MainActor func aLabelsHiddenMenuPickerKeepsItsIdentifierOnTheButton() throws {
    let window = try tree(Options(style: 2))
    let all = try window.elements(where: { _ in true })
    #expect(all.count == 1)
    #expect(all.first?.role == AccessibilityRole.popUpButton && all.first?.identifier == "c" && all.first?.label == "Permission")
}

/// `S1`/`R1`: the segmented and radio-group pickers name the group once (the title folds into its label, divergence 82).
@Test(arguments: [3, 4]) @MainActor func aSegmentedOrRadioPickersIdentifierNamesTheGroupOnly(style: Int) throws {
    let window = try tree(Options(style: style))
    let named = try window.elements(where: { $0.identifier == "c" })
    #expect(named.count == 1 && named.first?.role == AccessibilityRole.radioGroup)
    #expect(try window.elements(where: { $0.role == AccessibilityRole.staticText && $0.identifier != nil }).isEmpty)
}

/// The Bismuth query: exactly one element carries the id, whatever the style.
@Test(arguments: [0, 1, 2, 3, 4]) @MainActor func theIdentifierMatchesExactlyOneElement(style: Int) throws {
    #expect(try tree(Options(style: style)).elements(where: { $0.identifier == "c" }).count == 1)
}

/// `X1`: a container's identifier still overwrites its children (DA-A). Mutation: strip the identifier from distribution generally.
@Test @MainActor func aContainersIdentifierStillOverwritesTheTitleAndTheButton() throws {
    let window = try tree(Container())
    #expect(try window.elements(where: { $0.identifier == "c" }).count == 2)
}

/// A Toggle, TextField and Slider publish one control carrying the id (`T1`, `F1`, `L1`).
@Test @MainActor func aToggleATextFieldAndASliderPublishTheControlWithTheIdentifier() throws {
    struct Controls: Component {
        @State var on = false
        @State var text = "x"
        @State var amount = 0.5
        var content: some ElementGroup {
            VStack {
                Toggle("Label", isOn: $on).accessibilityIdentifier("t")
                TextField("Title", text: $text).accessibilityIdentifier("f")
                Slider(value: $amount).accessibilityIdentifier("s")
            }
        }
    }
    let window = try tree(Controls())
    for id in ["t", "f", "s"] { #expect(try window.elements(where: { $0.identifier == id }).count == 1, "\(id)") }
}

// MARK: - Cost

#if canImport(Darwin)
/// **DA-F, the cost rule.** A menu Picker with and without an identifier, with and without an accessibility client, costs
/// master's element requests exactly and no more allocations than master's, measured at this fixture under
/// `SWIFT_DETERMINISTIC_HASHING=1` (`<=`: a few differ between machines). Nothing is added per frame without a client.
@Test(arguments: [5, 0], [false, true]) @MainActor func aMenuPickerCostsWhatItDid(style: Int, client: Bool) throws {
    let window = try harnessWindow(options: .init(accessibilityClientActive: client)) { VStack { Options(style: style) } }
    for _ in 0..<3 { window.window.setNeedsRedraw(); window.tick() }
    window.resetFrameWork()
    window.window.setNeedsRedraw(); window.tick()
    let requests = window.lastFrameWork.elementRequests
    let allocations = try #require(countAllocations { window.window.setNeedsRedraw(); window.tick() })
    // Master's, measured at this fixture on `f00e1dea`: no id 1241 / 1381 (client), with an id 1251 / 1428.
    let ceiling = switch (style, client) { case (5, false): 1241; case (5, true): 1381; case (_, false): 1251; default: 1428 }
    #expect(requests == 9, "requests \(requests)")
    #expect(allocations <= ceiling, "allocations \(allocations) against master's \(ceiling)")
}
#endif
