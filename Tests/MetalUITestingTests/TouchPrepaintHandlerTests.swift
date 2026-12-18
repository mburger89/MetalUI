@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import Testing

// `UC-F`'s touch buttons are the custom-style path, whose `Box` takes `Button.handlers` at layout; `Menu` writes its click and
// role in prepaint, so `Button.prepaint` hands the body the handlers again (`UC-K` item 5). These pin that for the handlers a
// caller's modifiers put on a `Menu` (not a picker), and that the wrappers writing their handlers before prepaint still work.

@MainActor private final class PrepaintLog {
    var toggled = false
    var pasted = 0
}

private struct IdentifiedMenu: Component {
    var content: some ElementGroup {
        VStack(spacing: 0) {
            Menu("Actions") { Button("Copy") {} }
                .accessibilityIdentifier("actions-menu")
                .frame(width: Pixels(120), height: Pixels(30))
            Spacer()
        }
    }
}

private struct Disclosure: Component {
    let log: PrepaintLog
    var content: some ElementGroup {
        VStack(spacing: 0) {
            DisclosureGroup("More", isExpanded: Binding(get: { log.toggled }, set: { log.toggled = $0 })) { Text("Inside") }
            Spacer()
        }
    }
}

@MainActor private func touchWindow<C: Component>(_ content: @escaping @MainActor () -> C) throws -> TestWindow {
    let w = try harnessWindow(size: Size(width: Pixels(300), height: Pixels(300)),
                              options: .init(interfaceTraits: .touch)) { VStack(spacing: 0) { content() } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

private func middle(_ frame: Bounds<Pixels>) -> Point<Pixels> {
    Point(x: Pixels(frame.origin.x.value + frame.size.width.value / 2), y: Pixels(frame.origin.y.value + frame.size.height.value / 2))
}

/// **A touch `Menu` keeps what its modifiers and its own prepaint put on its handlers**: the identifier a caller declared, the
/// pop-up role, and the click that opens the menu. Mutation: `Button.prepaint` not refreshing a touch body's handlers (the
/// identifier is lost, the role is a plain button, a tap opens nothing).
@Test @MainActor func aTouchMenuKeepsItsModifiersAndItsOwnHandlers() throws {
    let w = try touchWindow { IdentifiedMenu() }
    let menu = try w.element(identifier: "actions-menu")
    #expect(menu.role == .menuButton, "\(menu.role)")
    w.tap(at: middle(menu.frame))
    #expect(w.platformWindow.presentedMenus.count == 1, "\(w.platformWindow.presentedMenus.count)")
}

/// **A `DisclosureGroup`'s header sets its role, value and action before layout, so a touch window needs no refresh for it.**
/// Regression pin: a tap toggles and the value follows. Mutation: the header button's action not running (`toggle()` dropped
/// from `DisclosureGroupBody.header`).
@Test @MainActor func aTouchDisclosureHeaderStillToggles() throws {
    let log = PrepaintLog()
    let w = try touchWindow { Disclosure(log: log) }
    let header = try w.element(label: "More")
    #expect(header.role == .disclosureTriangle && header.value == "0", "\(header.role) \(String(describing: header.value))")
    w.tap(at: middle(header.frame))
    #expect(log.toggled, "the tap toggled the group")
}
