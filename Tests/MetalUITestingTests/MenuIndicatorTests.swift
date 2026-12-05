import Foundation
@testable import MetalUI
import MetalUICore
import MetalUITesting
import Testing

// Record 465, `MN-AV`: `menuIndicator(_:)`. SwiftUI's side is `docs/probes/swiftui-menu-indicator.swift` (arms `I0`..`I9`, `P0`..`P4`):
// the indicator shows for `.automatic` and `.visible` (text, `Label` and image-only labels alike) and `.hidden` removes it from a `Menu` and
// a `.menu` Picker, through containers, the nearest writer winning. The cost of an app that never writes it is
// `MenuIndicatorCostTests.swift`'s.

/// The laid-out widths, in order, of the pull-down buttons and pop-up buttons of `content`, in a window that draws its menus.
@MainActor private func widths<Root: Element>(_ content: @escaping @MainActor () -> Root) throws -> [Float] {
    let w = try harnessWindow(size: sz(300, 200), options: .init(presentsMenusNatively: false)) { content() }
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    return try w.elements(where: { $0.role == .menuButton || $0.role == .popUpButton || $0.role == .button })
        .sorted { $0.frame.origin.y.value < $1.frame.origin.y.value }.map { $0.frame.size.width.value }
}

@MainActor private func labelOf<Root: Element>(_ content: @escaping @MainActor () -> Root) throws -> String? {
    let w = try harnessWindow(size: sz(300, 200), options: .init(presentsMenusNatively: false)) { content() }
    w.tick()
    return try w.elements(role: .menuButton).first?.label
}

@MainActor private func textMenu() -> some Element { Menu("Mode") { Button("One") {} } }
@MainActor private func iconMenu() -> some Element { Menu { Button("One") {} } label: { Image(systemName: "ellipsis") } }
@MainActor private func labelMenu() -> some Element {
    Menu { Button("One") {} } label: { Label("More", systemImage: "ellipsis") }
}
@MainActor private func pickerMenu() -> some Element {
    Picker("P", selection: .constant(1)) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu)
}

/// **`.automatic` and `.visible` draw the indicator as a menu with no modifier does; `.hidden` removes it and its width, for a text label, an
/// image-only label and a `Label` (probe `I0`..`I8`: 94, 94, 94 against 70 for text; 62 against 38 for the icon; 95 against 71).** A hidden
/// menu is as wide as a plain `Button` with the same label. Mutation: `menuIndicatorText` always returns the chevron (every hidden arm fails).
@Test @MainActor func hiddenRemovesTheIndicatorAndTheOthersKeepIt() throws {
    let text = try widths { textMenu() }, icon = try widths { iconMenu() }, label = try widths { labelMenu() }
    for visibility in [Visibility.automatic, .visible] {
        #expect(try widths { textMenu().menuIndicator(visibility) } == text, "text \(visibility)")
        #expect(try widths { iconMenu().menuIndicator(visibility) } == icon, "icon \(visibility)")
        #expect(try widths { labelMenu().menuIndicator(visibility) } == label, "label \(visibility)")
    }
    let hidden = try widths { textMenu().menuIndicator(.hidden) }
    #expect(hidden[0] < text[0], "text \(hidden) against \(text)")
    #expect(hidden == (try widths { Button("Mode") {} }), "a hidden menu is a button of its label: \(hidden)")
    let hiddenIcon = try widths { iconMenu().menuIndicator(.hidden) }
    #expect(hiddenIcon[0] < icon[0])
    #expect(hiddenIcon == (try widths { Button(action: {}) { Image(systemName: "ellipsis") } }), "\(hiddenIcon)")
    #expect(try widths { labelMenu().menuIndicator(.hidden) }[0] < label[0])
}

/// **A `.menu` Picker hides its indicator the same way (probe `P2`, `P3`: 66 against 90), and the value reaches a `Menu` and a Picker through a
/// container (`P0`, `P1`), the nearest writer winning.** Mutation: `PickerMenuLabel` keeps its literal chevron (the Picker arms fail).
@Test @MainActor func aMenuPickerAndAContainerFollowTheSameValue() throws {
    let picker = try widths { pickerMenu() }
    #expect(try widths { pickerMenu().menuIndicator(.automatic) } == picker)
    #expect(try widths { pickerMenu().menuIndicator(.visible) } == picker)
    let hiddenPicker = try widths { pickerMenu().menuIndicator(.hidden) }
    #expect(hiddenPicker[0] < picker[0], "\(hiddenPicker) against \(picker)")
    let both = try widths { VStack(alignment: .leading, spacing: 4) { textMenu(); pickerMenu() } }
    let hiddenBoth = try widths { VStack(alignment: .leading, spacing: 4) { textMenu(); pickerMenu() }.menuIndicator(.hidden) }
    #expect(hiddenBoth.count == 2 && hiddenBoth[0] < both[0] && hiddenBoth[1] < both[1], "\(hiddenBoth) against \(both)")
    #expect(hiddenBoth[1] == hiddenPicker[0], "the picker's width is the same alone and in the container")
    let nearest = try widths {
        VStack(alignment: .leading, spacing: 4) { textMenu().menuIndicator(.visible); pickerMenu() }.menuIndicator(.hidden)
    }
    // A button's width in a column is rounded by its place (71 against 70 alone): the inner writer's menu keeps its chevron.
    #expect(abs(nearest[0] - both[0]) < 1.5 && nearest[0] > hiddenBoth[0] + 5 && nearest[1] == hiddenBoth[1],
            "the inner writer wins: \(nearest) against \(both) and \(hiddenBoth)")
}

/// **The indicator was never part of the accessibility label, and still is not.** Mutation: the chevron's `accessibilityHidden` dropped.
@Test @MainActor func theAccessibilityLabelIsTheSameWithAndWithoutTheIndicator() throws {
    let shown = try labelOf { textMenu() }
    #expect(shown == "Mode", "\(String(describing: shown))")
    #expect(try labelOf { textMenu().menuIndicator(.hidden) } == shown)
}
