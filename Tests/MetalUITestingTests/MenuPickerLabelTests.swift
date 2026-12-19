import Foundation
import MetalUI
import MetalUITestSupport
import MetalUITesting
import Testing

// Record 507 (`DA-G`, probe `swiftui-menu-picker-label.swift`): a titled `.menu` Picker draws its title then the pop-up button, the
// button showing only the selected option (`P1`: static text "Repo" 32 x 16 at x 0, gap 8, pop-up 73 x 24, the title centred on the
// button); `Picker(selection:content:label:)` draws the same with its `Text` (`P3`, "Repo:" 35 wide); `.labelsHidden()` removes the
// title (`P4`, `P5`).

private struct Fixture: Component {
    @State var v = 1
    let kind: Int   // 0 title string, 1 label closure, 2 title + labelsHidden, 3 label closure + labelsHidden, 4 in an HStack, 5 empty title
    var content: some ElementGroup {
        switch kind {
        case 0: Picker("Repo", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu)
        case 1: Picker(selection: $v) { Text("One").tag(1); Text("Two").tag(2) } label: { Text("Repo:") }.pickerStyle(.menu)
        case 2: Picker("Repo", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu).labelsHidden()
        case 3: Picker(selection: $v) { Text("One").tag(1); Text("Two").tag(2) } label: { Text("Repo:") }.pickerStyle(.menu).labelsHidden()
        case 4: HStack { Picker("Repo", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu) }
        default: Picker("", selection: $v) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu)
        }
    }
}

@MainActor private func tree(_ kind: Int) throws -> TestWindow {
    let window = try harnessWindow(options: .init(accessibilityClientActive: true)) {
        VStack(alignment: .leading) { Fixture(kind: kind) }.padding(16)
    }
    window.window.setNeedsRedraw(); window.tick()
    return window
}

@MainActor private func parts(_ kind: Int) throws -> (title: TestElement?, button: TestElement) {
    let w = try tree(kind)
    let titles = try w.elements(where: { $0.role == AccessibilityRole.staticText })
    let buttons = try w.elements(role: .popUpButton)
    #expect(buttons.count == 1 && titles.count <= 1)
    return (titles.first, buttons[0])
}

/// `P1`/`P8`/`P2`: the title string then the pop-up button, 8 apart, the title centred on the button, the button's value only the
/// selected option. Mutation: build the title row with `isSegmented: false` (title and button stack as siblings with no gap).
@Test(arguments: [0, 4]) @MainActor func aTitledMenuPickerDrawsItsTitleBeforeTheButton(kind: Int) throws {
    let (title, button) = try parts(kind)
    let t = try #require(title)
    #expect(t.value == "Repo" && button.value == "One")
    #expect(Double(button.frame.origin.x.value) - Double(t.frame.origin.x.value + t.frame.size.width.value) == 8)
    let titleMid = Double(t.frame.origin.y.value + t.frame.size.height.value / 2)
    let buttonMid = Double(button.frame.origin.y.value + button.frame.size.height.value / 2)
    #expect(abs(titleMid - buttonMid) <= 1, "title mid \(titleMid), button mid \(buttonMid)")
}

/// `P3`: `Picker(selection:content:label:)` draws its `Text` as the title. Mutation: ignore the closure (title empty).
@Test @MainActor func aLabelClosureIsTheTitle() throws {
    let (title, button) = try parts(1)
    #expect(title?.value == "Repo:" && button.value == "One")
    let t = try #require(title)
    #expect(Double(button.frame.origin.x.value) - Double(t.frame.origin.x.value + t.frame.size.width.value) == 8)
}

/// `P4`/`P5`: `.labelsHidden()` removes the title and names the button by it. Mutation: draw the label under `.labelsHidden()`.
@Test(arguments: [(2, "Repo"), (3, "Repo:")]) @MainActor func labelsHiddenRemovesTheTitle(kind: Int, name: String) throws {
    let (title, button) = try parts(kind)
    #expect(title == nil)
    #expect(button.label == name && button.value == "One")
}

/// `P9`: an empty title draws no static text.
@Test @MainActor func anEmptyTitleDrawsNone() throws {
    #expect(try parts(5).title == nil)
}

#if canImport(Darwin)
// Cost (record 507). The change adds an initializer only, so every drawing and measure path is master's. Master's numbers,
// measured on `90fa8285` at this fixture under `SWIFT_DETERMINISTIC_HASHING=1`: 9 / 9 / 8 element requests, 1193 / 1202 / 869
// allocations (title string, label closure, `.labelsHidden()`).
@Test(arguments: [0, 1, 2]) @MainActor func aMenuPickerCostsWhatItDidWithTitleOrLabelsHidden(kind: Int) throws {
    let window = try harnessWindow(options: .init(accessibilityClientActive: false)) { VStack { Fixture(kind: kind) } }
    for _ in 0..<3 { window.window.setNeedsRedraw(); window.tick() }
    window.resetFrameWork()
    window.window.setNeedsRedraw(); window.tick()
    let requests = window.lastFrameWork.elementRequests
    let allocations = try #require(countAllocations { window.window.setNeedsRedraw(); window.tick() })
    let ceiling = [1193, 1202, 869][kind]
    #expect(requests == [9, 9, 8][kind], "requests \(requests)")
    #expect(allocations <= ceiling, "allocations \(allocations) against master's \(ceiling)")
}
#endif
