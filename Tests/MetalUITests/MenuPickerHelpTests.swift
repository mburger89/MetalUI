import Testing
import Foundation
import Metal
import MetalUICore
import MetalUIPlatform
@testable import MetalUI

// Record 474, `SE-D`: a `.menu` Picker option written `Text("Side by side").help("Widen").tag(x)` keeps its `Text`
// string as the menu item's title through the modifier wrappers around it, and its `.help` is the item's tooltip
// (`PlatformMenuItem.help`, the drawn row's hint and tooltip). SwiftUI's side is
// `docs/probes/swiftui-menu-picker-help.swift` `T0`..`T9`: the title is the Text's string whatever wraps it, the help
// is the item's `toolTip` (also on a `.disabled` option, which stays enabled), a `Label` option's help too.

@MainActor private final class MPHChoice {
    var value = 1
    var binding: Binding<Int> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

private let pickerButtonID = controlID([0, 0, 1])

@MainActor private func mphMenu<P: ElementGroup>(native: Bool = true, _ picker: @escaping @MainActor (Binding<Int>) -> P) throws
    -> (items: [PlatformMenuItem], window: Window, platform: FakePlatformWindow) {
    let model = MPHChoice()
    let (window, platform) = try controlWindow {
        controlRoot(width: 400, height: 400) { picker(model.binding) }
    }
    platform.presentsMenusNatively = native
    controlRedraw(window)
    controlClick(platform, at: controlCentre(try #require(window.lastElementBounds[pickerButtonID])))
    if native {
        return (try #require(platform.presentedMenus.last).menu.items, window, platform)
    }
    return ([], window, platform)
}

/// **Alloy's shape.** `Text("Side by side").help("Widen the pane").tag(1)` titles its item "Side by side" and gives it the
/// help; the plain neighbour has none. Mutation: `optionTitle` back to `(content as? Text)` with `help` not recorded
/// (the help arm reddens), and the title read from the tag (the title arm reddens).
@MainActor @Test func aHelpedOptionKeepsItsTitleAndCarriesItsHelpOnTheNativeItem() throws {
    let (items, window, _) = try mphMenu { b in
        Picker("Flavor", selection: b) {
            Text("Side by side").help("Widen the pane").tag(1)
            Text("Stacked").tag(2)
        }.pickerStyle(.menu)
    }
    #expect(items.map(\.title) == ["Side by side", "Stacked"])
    #expect(items.map(\.help) == ["Widen the pane", nil])
    withExtendedLifetime(window) {}
}

/// **Other wrappers keep the title** (probe `T2`..`T6`): `.foregroundStyle` and `.disabled` wrap the `Text` in an
/// environment scope, `.font`, `.accessibilityLabel` and `.help` return the `Text`. A `.disabled` option stays enabled and
/// keeps its help (`T5`, `T6`). Mutation: `EnvironmentScope`'s `OptionTextCarrying` conformance removed (the scope arms
/// fall back to the tag's description).
@MainActor @Test func everyWrapperAroundAnOptionsTextKeepsItsTitle() throws {
    let (items, window, _) = try mphMenu { b in
        Picker("Flavor", selection: b) {
            Text("Colored").foregroundStyle(.red).tag(1)
            Text("Large").font(family: nil, size: 20).tag(2)
            Text("Labelled").accessibilityLabel("Split").tag(3)
            Text("Off").disabled(true).tag(4)
            Text("Off helped").help("Why").disabled(true).tag(5)
        }.pickerStyle(.menu)
    }
    #expect(items.map(\.title) == ["Colored", "Large", "Labelled", "Off", "Off helped"])
    #expect(items.map(\.help) == [nil, nil, nil, nil, "Why"])
    #expect(items.allSatisfy { $0.isEnabled }, "a disabled option stays enabled, as in SwiftUI (probe T5, T6)")
    withExtendedLifetime(window) {}
}

/// **An option with no `Text` still takes the tag's description**, and carries no help. Mutation: the fallback returns "".
@MainActor @Test func anOptionWithNoTextFallsBackToTheTagDescription() throws {
    let (items, window, _) = try mphMenu { b in
        Picker("Flavor", selection: b) {
            Text("Plain").tag(0)
            Rectangle().frame(width: controlPx(10), height: controlPx(10)).tag(42)
        }.pickerStyle(.menu)
    }
    #expect(items.map(\.title) == ["Plain", "42"])
    #expect(items.map(\.help) == [nil, nil])
    withExtendedLifetime(window) {}
}

@MainActor private func drawnPicker() throws -> (window: Window, platform: FakePlatformWindow) {
    let model = MPHChoice()
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    let (window, platform) = try makeFakeWindow(device: device, size: 400, startsDisplayLink: true) {
        controlRoot(width: 400, height: 400) {
            Picker("Flavor", selection: model.binding) {
                Text("Side by side").help("Widen the pane").tag(1)
                Text("Stacked").tag(2)
            }.pickerStyle(.menu)
        }
    }
    window.recordsElementBounds = true
    platform.presentsMenusNatively = false
    window.drawFrameIfNeeded()
    controlRedraw(window)
    controlClick(platform, at: controlCentre(try #require(window.lastElementBounds[pickerButtonID])))
    return (window, platform)
}

/// **The drawn menu's row publishes the help as its accessibility hint** (as `MN-AL`'s). Mutation: drop
/// `help: option.help` in `PickerMenuOptions`.
@MainActor @Test func aDrawnMenuPickerRowPublishesTheOptionsHelp() throws {
    let (window, platform) = try drawnPicker()
    platform.simulateAccessibilityRequest(.activate)
    window.setNeedsRedraw()
    window.drawFrameIfNeeded()
    let tree = try #require(platform.publishedAccessibilityTrees.last)
    let rows = tree.nodes.values.filter { $0.role == .menuItem || $0.role == .menuItemCheckBox }
    #expect(rows.first { $0.label == "Side by side" }?.hint == "Widen the pane")
    #expect(rows.first { $0.label == "Stacked" }?.hint == nil)
}

/// **Resting on the drawn row shows the help as the usual tooltip**; the row with none shows none. Same mutation.
@MainActor @Test func aDrawnMenuPickerRowShowsTheOptionsHelpAsATooltip() throws {
    let (window, platform) = try drawnPicker()
    let level = try #require(window.menuSession?.levels.first)
    platform.simulateInput(.mouseMoved(MouseEvent(position: controlCentre(level.rowFrame(1)))))
    for stamp in 10...13 { platform.simulateTick(timestamp: Double(stamp)) }
    #expect(window.visibleTooltip == nil, "a row with no help shows none")
    platform.simulateInput(.mouseMoved(MouseEvent(position: controlCentre(level.rowFrame(0)))))
    for stamp in 14...17 { platform.simulateTick(timestamp: Double(stamp)) }
    #expect(window.visibleTooltip?.text == "Widen the pane")
}

/// **A segmented Picker is unchanged**: its help stays on the segment chrome (`SE-C`) and its titles are the content's.
@MainActor @Test func aSegmentedPickerStillTakesItsHelpOnTheSegment() throws {
    let model = MPHChoice()
    let (window, platform) = try controlWindow {
        controlRoot(width: 400, height: 400) {
            Picker("Flavor", selection: model.binding) {
                Text("A").tag(0); Text("B").help("Widen").tag(1)
            }.pickerStyle(.segmented)
        }
    }
    controlRedraw(window)
    let tree = try controlTree(window, platform)
    let segments = tree.nodes.values.filter { $0.role == .radioButton }
    #expect(segments.count == 2)
    #expect(segments.filter { $0.hint == "Widen" }.count == 1)
}
