import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// `UC-F`: on a touch window a `Button` takes the look of SwiftUI's iOS button (spec §3.4; probes `swiftui-ios-controls.swift`
// `IOS-B`, `IOS-K` and `swiftui-ios-label-colours.swift`). The harness draws text in Noto Sans, so a size is compared with the
// label's own, never with the iOS font's numbers. Each test names the mutation that reddens it.

private let accent = Color(.accent)
private let green = Color(hex: 0x34C759)
private let red = Color(hex: 0xFF0000)

@MainActor private func touchWindow<Content: ElementGroup>(
    _ traits: PlatformInterfaceTraits = .touch, @ElementBuilder _ content: @escaping @MainActor () -> Content
) throws -> TestWindow {
    let w = try harnessWindow(options: .init(interfaceTraits: traits)) {
        VStack(alignment: .leading, spacing: Pixels(10)) { content() }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func desktopWindow<Content: ElementGroup>(@ElementBuilder _ content: @escaping @MainActor () -> Content) throws -> TestWindow {
    let w = try harnessWindow { VStack(alignment: .leading, spacing: Pixels(10)) { content() } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func size(_ w: TestWindow, _ id: String) throws -> Size<Pixels> { try w.element(identifier: id).frame.size }

@MainActor private func softSize(_ w: TestWindow, _ id: String) -> String { (try? "\(size(w, id))") ?? "?" }
@MainActor private func softText(_ w: TestWindow, _ id: String) -> String { (try? "\(text(w, id))") ?? "?" }
@MainActor private func softLabelSize(_ text: String = "Go") -> String { (try? "\(labelSize(text))") ?? "?" }

private func wh(_ size: Size<Pixels>) -> [Float] { [size.width.value, size.height.value] }

/// The label's own size at a font, in a touch window: what a button of nothing but its label measures.
@MainActor private func labelSize(_ text: String = "Go", font: Font? = nil) throws -> Size<Pixels> {
    let w = try touchWindow { Text(text).font(font ?? .body).accessibilityIdentifier("t") }
    return try size(w, "t")
}

@MainActor private func rgba(_ m: MUIHsla) -> Rgba { Hsla(h: m.h, s: m.s, l: m.l, a: m.a).toRgba() }

@MainActor private func rgba(_ color: Color, in w: TestWindow, scheme: ColorScheme = .light) -> Rgba {
    color.resolved(theme: w.window.theme, scheme: scheme).toRgba()
}

@MainActor private func near(_ a: Rgba, _ b: Rgba, _ tolerance: Float = 0.012) -> Bool {
    abs(a.r - b.r) < tolerance && abs(a.g - b.g) < tolerance && abs(a.b - b.b) < tolerance && abs(a.a - b.a) < tolerance
}

@MainActor private func text(_ w: TestWindow, _ id: String) throws -> [Rgba] {
    try w.drawnTextColors(in: w.element(identifier: id)).map { $0.toRgba() }
}

/// The fill rects that cover `id`'s frame (a button's capsule), as drawn.
@MainActor private func fills(_ w: TestWindow, _ id: String) throws -> [MUIRect] {
    let frame = try w.element(identifier: id).frame
    return w.allRects.filter {
        $0.background.a > 0 && abs($0.bounds.origin.x - frame.origin.x.value) < 0.6 && abs($0.bounds.origin.y - frame.origin.y.value) < 0.6
            && abs($0.bounds.size.width - frame.size.width.value) < 0.6 && abs($0.bounds.size.height - frame.size.height.value) < 0.6
    }
}

@MainActor private func theFill(_ w: TestWindow, _ id: String) throws -> MUIRect {
    let found = try fills(w, id)
    return try #require(found.first, "no fill over \(id)")
}

/// **An automatic button is its label**: no padding, no fill (`IOS-B1`). Mutation: resolve `.automatic` to `.bordered` on touch.
@Test @MainActor func anAutomaticButtonIsItsLabel() throws {
    let w = try touchWindow { Button("Go") {}.accessibilityIdentifier("go") }
    #expect(wh(try size(w, "go")) == wh(try labelSize()), "\(softSize(w, "go")) against \(softLabelSize())")
    #expect(try fills(w, "go").isEmpty, "no fill")
    let colours = try text(w, "go")
    #expect(colours.count == 1 && near(colours[0], rgba(accent, in: w)), "the label is the accent: \(colours)")
    let desktop = try desktopWindow { Button("Go") {}.accessibilityIdentifier("go"); Text("Go").accessibilityIdentifier("t") }
    #expect(try size(desktop, "go").width.value - size(desktop, "t").width.value == 24, "a desktop button keeps its padding: \(softSize(desktop, "go"))")
}

/// **The bordered sizes are the measured paddings** (`IOS-B2`..`B4`): 10 by 5 for mini and small with the 15-point label, 12 by
/// 7 regular, 20 by 15 large and extra large. Mutation: `TouchPalette.borderedMetrics` gives `.regular` a vertical 8.
@Test @MainActor func theBorderedSizesAreMeasured() throws {
    let expected: [(ControlSize, Float, Float, Bool)] = [
        (.mini, 10, 5, true), (.small, 10, 5, true), (.regular, 12, 7, false), (.large, 20, 15, false), (.extraLarge, 20, 15, false)
    ]
    for (controlSize, horizontal, vertical, small) in expected {
        let w = try touchWindow { Button("Go") {}.buttonStyle(.bordered).controlSize(controlSize).accessibilityIdentifier("go") }
        let label = try labelSize(font: small ? .subheadline : .body)
        let got = try size(w, "go")
        #expect(wh(got) == [label.width.value + 2 * horizontal, label.height.value + 2 * vertical], "\(controlSize): \(got) round \(label)")
    }
}

/// **A bordered or prominent button is a capsule unless told otherwise** (`IOS-B`; `.buttonBorderShape` still decides).
/// Mutation: draw a rounded rectangle of radius 5.
@Test @MainActor func theShapeIsACapsuleUnlessTold() throws {
    let w = try touchWindow {
        Button("Go") {}.buttonStyle(.bordered).accessibilityIdentifier("a")
        Button("Go") {}.buttonStyle(.borderedProminent).accessibilityIdentifier("b")
        Button("Go") {}.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 8)).accessibilityIdentifier("c")
    }
    for id in ["a", "b"] {
        let fill = try theFill(w, id)
        #expect(fill.cornerRadii.topLeft == fill.bounds.size.height / 2, "\(id): \(fill.cornerRadii)")
    }
    #expect(try theFill(w, "c").cornerRadii.topLeft == 8)
}

/// **`role: .destructive` colours the label red, and the fill of a prominent button; `.plain` is unchanged** (`UC-F`). Mutation:
/// ignore the role.
@Test @MainActor func aDestructiveButtonIsRedAndAPlainOneIsNot() throws {
    let w = try touchWindow {
        Button("Go", role: .destructive) {}.accessibilityIdentifier("auto")
        Button("Go", role: .destructive) {}.buttonStyle(.bordered).accessibilityIdentifier("bordered")
        Button("Go", role: .destructive) {}.buttonStyle(.borderedProminent).accessibilityIdentifier("prominent")
        Button("Go", role: .destructive) {}.buttonStyle(.plain).accessibilityIdentifier("plain")
        Button("Go") {}.accessibilityIdentifier("normal")
    }
    let destructive = rgba(TouchPalette.destructive, in: w)
    for id in ["auto", "bordered"] {
        let colours = try text(w, id)
        #expect(colours.count == 1 && near(colours[0], destructive), "\(id): \(colours)")
    }
    let prominentFill = try theFill(w, "prominent")
    #expect(near(rgba(prominentFill.background), destructive), "the fill is red: \(rgba(prominentFill.background))")
    #expect(near(try text(w, "prominent")[0], rgba(.white, in: w)), "and the label white")
    let plain = try text(w, "plain")
    #expect(plain.count == 1 && !near(plain[0], destructive), "a plain button's role changes nothing: \(plain)")
    #expect(near(try text(w, "normal")[0], rgba(accent, in: w)))
}

/// **The nearest foreground style wins** over the button's own look, the role and the tint, and on a prominent button it
/// replaces the white (`swiftui-ios-label-colours.swift` `A-*-LB`, `BC`, `TF`, `DF`). Mutation: the style's colour is written
/// over the label whatever the environment says.
@Test @MainActor func theNearestForegroundStyleWins() throws {
    let w = try touchWindow {
        Button { } label: { Text("Go").foregroundStyle(green) }.accessibilityIdentifier("label")
        Button("Go") {}.foregroundStyle(green).accessibilityIdentifier("button")
        VStack(alignment: .leading, spacing: Pixels(0)) { Button("Go") {}.foregroundStyle(green).accessibilityIdentifier("nearer") }
            .foregroundStyle(red)
        VStack(alignment: .leading, spacing: Pixels(0)) { Button("Go") {}.accessibilityIdentifier("container") }.foregroundStyle(red)
        Button("Go") {}.buttonStyle(.borderedProminent).foregroundStyle(green).accessibilityIdentifier("prominent")
        Button("Go", role: .destructive) {}.foregroundStyle(green).accessibilityIdentifier("role")
        Button("Go") {}.buttonStyle(.bordered).foregroundStyle(red).tint(green).accessibilityIdentifier("tint")
    }
    for id in ["label", "button", "nearer", "prominent", "role"] {
        let colours = try text(w, id)
        #expect(colours.count == 1 && near(colours[0], rgba(green, in: w)), "\(id): \(colours)")
    }
    #expect(near(try text(w, "container")[0], rgba(red, in: w)))
    #expect(near(try text(w, "tint")[0], rgba(red, in: w)), "a tint does not touch a label that was given a foreground style")
    #expect(near(try rgba(theFill(w, "prominent").background), rgba(accent, in: w)), "the fill stays the accent")
}

/// **Disabled**: with no style written the label takes `disabledLabel` and a bordered fill stays; with an explicit style the
/// automatic label keeps its colour and a bordered or prominent one draws it at 0.75 (`IOS-K5`, `K7`). Mutation: dim by 0.5.
@Test @MainActor func aDisabledExplicitColourKeepsOrDims() throws {
    let w = try touchWindow {
        Button("Go") {}.disabled(true).accessibilityIdentifier("auto")
        Button("Go") {}.buttonStyle(.bordered).disabled(true).accessibilityIdentifier("bordered")
        Button("Go") {}.buttonStyle(.borderedProminent).disabled(true).accessibilityIdentifier("prominent")
        Button("Go") {}.foregroundStyle(red).disabled(true).accessibilityIdentifier("autoRed")
        Button("Go") {}.buttonStyle(.bordered).foregroundStyle(red).disabled(true).accessibilityIdentifier("borderedRed")
        Button("Go") {}.buttonStyle(.borderedProminent).foregroundStyle(red).disabled(true).accessibilityIdentifier("prominentRed")
    }
    let dimmed = rgba(TouchPalette.disabledLabel, in: w)
    for id in ["auto", "bordered", "prominent"] {
        let colours = try text(w, id)
        #expect(colours.count == 1 && near(colours[0], dimmed), "\(id): \(colours)")
    }
    #expect(near(try rgba(theFill(w, "bordered").background), rgba(TouchPalette.controlFill, in: w)), "a bordered fill stays")
    #expect(near(try rgba(theFill(w, "prominent").background), rgba(TouchPalette.controlFill, in: w)), "a prominent fill becomes controlFill")
    #expect(near(try text(w, "autoRed")[0], rgba(red, in: w)), "automatic keeps the full colour")
    var faded = rgba(red, in: w); faded.a = 0.75
    #expect(near(try text(w, "borderedRed")[0], faded), "\(softText(w, "borderedRed"))")
    #expect(near(try text(w, "prominentRed")[0], faded))
}

/// **A caller's font beats the small label of `.mini` and `.small`, and the padding does not change with it** (`IOS-N`).
/// Mutation: set the small font whatever the environment.
@Test @MainActor func aCallersFontKeepsThePadding() throws {
    let font = Font.system(size: 13)
    let w = try touchWindow {
        Button("Go") {}.buttonStyle(.bordered).controlSize(.mini).accessibilityIdentifier("mini")
        VStack(alignment: .leading, spacing: Pixels(0)) { Button("Go") {}.buttonStyle(.bordered).controlSize(.mini).accessibilityIdentifier("container") }
            .font(font)
        Button { } label: { Text("Go").font(font) }.buttonStyle(.bordered).controlSize(.mini).accessibilityIdentifier("label")
    }
    let sub = try labelSize(font: .subheadline), small = try labelSize(font: font)
    #expect(wh(try size(w, "mini")) == [sub.width.value + 20, sub.height.value + 10])
    // A padded text measures a point narrower than the same text alone (Noto at 13 points: 17 against 18).
    let containerSize = try size(w, "container")
    #expect(abs(containerSize.width.value - (small.width.value + 20)) <= 1 && containerSize.height.value == small.height.value + 10, "container \(containerSize) small \(small) sub \(sub)")
    let labelSize = try size(w, "label")
    #expect(abs(labelSize.width.value - (small.width.value + 20)) <= 1 && labelSize.height.value == small.height.value + 10, "label \(labelSize) small \(small) sub \(sub)")
}

/// **A tint colours the label and the bordered fill; a prominent fill is the tint and its label stays white** (`IOS-K8`).
/// Mutation: ignore the tint in `fill`.
@Test @MainActor func aTintColoursTheFillAndTheLabel() throws {
    let w = try touchWindow {
        Button("Go") {}.buttonStyle(.bordered).tint(green).accessibilityIdentifier("bordered")
        Button("Go") {}.buttonStyle(.borderedProminent).tint(green).accessibilityIdentifier("prominent")
        Button("Go") {}.tint(green).accessibilityIdentifier("auto")
    }
    #expect(near(try text(w, "bordered")[0], rgba(green, in: w)))
    #expect(near(try rgba(theFill(w, "bordered").background), rgba(TouchPalette.tintedFill(green), in: w)))
    #expect(near(try rgba(theFill(w, "prominent").background), rgba(green, in: w)))
    #expect(near(try text(w, "prominent")[0], rgba(.white, in: w)))
    #expect(near(try text(w, "auto")[0], rgba(green, in: w)))
}

private struct Dim: ButtonStyle {
    func makeBody(configuration: Configuration) -> some ElementGroup {
        configuration.label.padding(6).background(Color(hex: 0x123456))
    }
}

/// **A disabled touch button does not fade, a caller's custom style still does** (the 0.5 fade is the desktop's). Mutation:
/// fade every custom body.
@Test @MainActor func aDisabledButtonKeepsItsFillAndDoesNotFade() throws {
    let w = try touchWindow {
        Button("Go") {}.buttonStyle(.bordered).accessibilityIdentifier("on")
        Button("Go") {}.buttonStyle(.bordered).disabled(true).accessibilityIdentifier("off")
        Button("Go") {}.buttonStyle(Dim()).accessibilityIdentifier("customOn")
        Button("Go") {}.buttonStyle(Dim()).disabled(true).accessibilityIdentifier("customOff")
    }
    #expect(try theFill(w, "off").background.a == (try theFill(w, "on").background.a), "the bordered fill is not faded")
    let custom = try theFill(w, "customOn").background.a, customOff = try theFill(w, "customOff").background.a
    #expect(abs(customOff - custom * 0.5) < 0.01, "a custom style fades by half: \(custom) then \(customOff)")
}

/// **An explicit style is not replaced by the automatic one**: `.plain` is the inherited label colour, `.bordered` pads, a custom
/// style is its own body (`UC-F`). Mutation: resolve every look to the touch automatic.
@Test @MainActor func anExplicitStyleWins() throws {
    let w = try touchWindow {
        Button("Go") {}.buttonStyle(.plain).accessibilityIdentifier("plain")
        Button("Go") {}.buttonStyle(.link).accessibilityIdentifier("link")
        Button("Go") {}.buttonStyle(.borderless).accessibilityIdentifier("borderless")
        Button("Go") {}.buttonStyle(Dim()).accessibilityIdentifier("custom")
    }
    let label = try labelSize()
    #expect(wh(try size(w, "plain")) == wh(label))
    #expect(wh(try size(w, "custom")) == [label.width.value + 12, label.height.value + 12])
    let plain = try text(w, "plain")
    #expect(plain.count == 1 && !near(plain[0], rgba(accent, in: w)), "plain keeps the inherited colour: \(plain)")
    #expect(near(try text(w, "link")[0], rgba(accent, in: w)))
    #expect(near(try text(w, "borderless")[0], rgba(accent, in: w)))
}

/// **A caller's own background and radius survive** on the touch path (`BY-A`'s custom layout carries the button's decoration).
/// Mutation: drop the button's decoration in `layOutCustom`'s touch arm.
@Test @MainActor func aCallersBackgroundSurvives() throws {
    let w = try touchWindow { Button("Go") {}.background(Color(hex: 0xAA1122)).cornerRadius(Pixels(9)).accessibilityIdentifier("go") }
    let rect = try theFill(w, "go")
    #expect(near(rgba(rect.background), rgba(Color(hex: 0xAA1122), in: w)) && rect.cornerRadii.topLeft == 9, "\(rect.cornerRadii)")
}

@MainActor private final class Taps { var count = 0 }

/// **The custom path keeps the handlers**: a tap fires once, Space and Return fire a focused button, a shortcut fires without
/// focus. Mutation: register no click in `composedHandlers` for the touch path.
@Test @MainActor func aTapPressesAndFires() throws {
    let taps = Taps()
    let w = try touchWindow {
        Button("Go") { taps.count += 1 }.accessibilityIdentifier("go")
    }
    try w.click(w.element(identifier: "go"))
    #expect(taps.count == 1)
    w.typeKey(.tab)
    w.typeKey(.space)
    #expect(taps.count == 2, "Space on the focused button: \(taps.count)")
    // Return activates a focused button only where `ControlKeys.activatesButton` says so (not on macOS, where this runs).
}

@Test @MainActor func theShortcutStillFires() throws {
    let taps = Taps()
    let w = try touchWindow {
        Button("Go") { taps.count += 1 }.keyboardShortcut("k", modifiers: .command).accessibilityIdentifier("go")
        Button("Other") {}
    }
    w.typeKey(KeyEquivalent("k"), modifierFlags: .command)
    #expect(taps.count == 1)
}

/// **A `Menu`'s label has no chevron on touch, and is the label in the accent colour** (`IOS-M1`). Mutation: leave
/// `menuIndicatorText` alone.
@Test @MainActor func aMenuLabelHasNoIndicator() throws {
    let w = try touchWindow { Menu("Actions") { Button("One") {} } }
    let menu = try w.element(label: "Actions").frame.size   // the width is the button's: its height is the node's, a column
    #expect(menu.width == (try labelSize("Actions")).width, "\(menu) against \(softLabelSize("Actions"))")
    var environment = EnvironmentValues()
    #expect(environment.menuIndicatorText == " \u{2304}")
    environment.stampInterfaceTraits(.touch)
    #expect(environment.menuIndicatorText.isEmpty)
}

/// **`.glass` is unchanged on touch**: the same size as on a desktop window. Mutation: send glass to the touch style.
@Test @MainActor func glassIsUnchanged() throws {
    let touch = try touchWindow { Button("Go") {}.buttonStyle(.glass).accessibilityIdentifier("go"); Text("Go").accessibilityIdentifier("t") }
    let desktop = try desktopWindow { Button("Go") {}.buttonStyle(.glass).accessibilityIdentifier("go"); Text("Go").accessibilityIdentifier("t") }
    let onTouch = try size(touch, "go").width.value - size(touch, "t").width.value
    let onDesktop = try size(desktop, "go").width.value - size(desktop, "t").width.value
    #expect(onTouch == onDesktop && onDesktop > 0, "the glass padding is the same: \(onTouch) against \(onDesktop)")
}
