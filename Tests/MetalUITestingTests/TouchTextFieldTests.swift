import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// `UC-G`: on a touch window a text field takes SwiftUI's iOS chrome (spec §3.5; probe `swiftui-ios-controls.swift` `IOS-F1`..`F5`,
// `IOS-K13`). The harness draws text in Noto Sans, so heights are compared with the font's own line height. Each test names
// the mutation that reddens it.

@MainActor private func window<Content: ElementGroup>(
    _ traits: PlatformInterfaceTraits = .touch, @ElementBuilder _ content: @escaping @MainActor () -> Content
) throws -> TestWindow {
    let w = try harnessWindow(options: .init(interfaceTraits: traits)) {
        VStack(alignment: .leading, spacing: Pixels(10)) { content() }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func desktop<Content: ElementGroup>(@ElementBuilder _ content: @escaping @MainActor () -> Content) throws -> TestWindow {
    let w = try harnessWindow { VStack(alignment: .leading, spacing: Pixels(10)) { content() } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func frame(_ w: TestWindow, _ id: String) throws -> Bounds<Pixels> { try w.element(identifier: id).frame }

@MainActor private func rgba(_ color: Color, in w: TestWindow, scheme: ColorScheme = .light) -> Rgba {
    color.resolved(theme: w.window.theme, scheme: scheme).toRgba()
}

private func near(_ a: Rgba, _ b: Rgba, _ tolerance: Float = 0.012) -> Bool {
    abs(a.r - b.r) < tolerance && abs(a.g - b.g) < tolerance && abs(a.b - b.b) < tolerance && abs(a.a - b.a) < tolerance
}

private func rgba(_ m: MUIHsla) -> Rgba { Hsla(h: m.h, s: m.s, l: m.l, a: m.a).toRgba() }

/// The rects drawn at `id`'s frame: the chrome (a fill with a radius).
@MainActor private func chrome(_ w: TestWindow, _ id: String) throws -> [MUIRect] {
    let f = try frame(w, id)
    return w.allRects.filter {
        $0.background.a > 0 && abs($0.bounds.origin.x - f.origin.x.value) < 0.6 && abs($0.bounds.origin.y - f.origin.y.value) < 0.6
            && abs($0.bounds.size.width - f.size.width.value) < 0.6 && abs($0.bounds.size.height - f.size.height.value) < 0.6
    }
}

/// A body line's height in the harness font, in a touch window.
@MainActor private func bodyLine() throws -> Float {
    let w = try window { Text("Hello").font(.body).accessibilityIdentifier("t") }
    return try frame(w, "t").size.height.value
}

private let rounded = TextFieldStyle.roundedBorder

/// **Automatic is the bare text** (`IOS-F1`): the line's height, the text at the field's left edge, no fill. A desktop field
/// keeps its chrome. Mutation: `resolvedStyle` leaves `.automatic` alone on touch.
@Test @MainActor func anAutomaticFieldHasNoChromeAndNoInsets() throws {
    let w = try window { TextField("P", text: .constant("Hello")).accessibilityIdentifier("f") }
    let f = try frame(w, "f")
    let line = try bodyLine(), fills = try chrome(w, "f")
    #expect(abs(f.size.height.value - line) < 0.6, "one line tall: \(f.size.height.value)")
    #expect(fills.isEmpty, "no fill")
    let d = try desktop { TextField("P", text: .constant("Hello")).accessibilityIdentifier("f") }
    let desktopChrome = try chrome(d, "f")
    #expect(!desktopChrome.isEmpty)
}

/// **A rounded-border field is the line plus 13.5** (`IOS-F2`: 34 at iOS's 20.5-point body line; the harness font's line is its
/// own) at every control size. Mutation: touch insets of 4 vertically (the desktop's).
@Test @MainActor func aRoundedBorderFieldIs34TallAtBody() throws {
    let line = try bodyLine()
    for size in [ControlSize.mini, .small, .regular, .large] {
        let w = try window { TextField("P", text: .constant("Hello")).textFieldStyle(rounded).controlSize(size).accessibilityIdentifier("f") }
        let height = try frame(w, "f").size.height.value
        let expected = (try? { () throws -> Float in
            let t = try window { Text("Hello").font(.body).controlSize(size).accessibilityIdentifier("t") }
            return try frame(t, "t").size.height.value
        }()) ?? line
        #expect(abs(height - (expected + 13.5)) < 0.6, "\(size): \(height) against \(expected) + 13.5")
    }
}

/// **Radius 5, text inset 7, a 0.5 border in the probe's colour** (`IOS-F2`, `IOS-K13`). Mutation: the desktop's radius 6, the
/// 1-point border, or an inset of 6.
@Test @MainActor func itsRadiusIsFiveAndItsTextIsInsetSeven() throws {
    let w = try window { TextField("P", text: .constant("Hello")).textFieldStyle(rounded).accessibilityIdentifier("f") }
    let rect = try #require(try chrome(w, "f").first)
    #expect(rect.cornerRadii.topLeft == 5 && rect.cornerRadii.bottomRight == 5, "radius \(rect.cornerRadii)")
    #expect(rect.borderWidths.top == 0.5 && rect.borderWidths.left == 0.5, "border \(rect.borderWidths)")
    #expect(near(rgba(rect.borderColor), Color(hex: 0xCCCCCC).resolved(theme: w.window.theme, scheme: .light).toRgba(), 0.02),
            "edge \(rgba(rect.borderColor))")
    // Where a press lands: the caret of an empty-left press sits 7 inside the field.
    let f = try frame(w, "f")
    w.tap(at: Point(x: Pixels(f.origin.x.value + 2), y: Pixels(f.origin.y.value + 17)))
    w.tick()
    let area = try #require(w.platformWindow.textInputAreas.last ?? nil)
    #expect(abs(area.origin.x.value - (f.origin.x.value + 7)) < 0.6, "caret at \(area.origin.x.value) in a field at \(f.origin.x.value)")
    let dark = try harnessWindow(colorScheme: .dark, options: .init(interfaceTraits: .touch)) {
        TextField("P", text: .constant("Hello")).textFieldStyle(rounded).accessibilityIdentifier("f")
    }
    dark.tick()
    let darkRect = try #require(try chrome(dark, "f").first)
    #expect(near(rgba(darkRect.borderColor), Rgba(r: 0.2, g: 0.2, b: 0.2, a: 1), 0.02), "dark edge \(rgba(darkRect.borderColor))")
}

/// **No focus ring on touch; a desktop field draws one.** Mutation: draw the ring whatever the idiom.
@Test @MainActor func aFocusedFieldDrawsNoRing() throws {
    func ringRects(_ w: TestWindow) throws -> Int {
        try w.click(w.element(identifier: "f"))
        w.tick()
        let f = try frame(w, "f")
        return w.allRects.filter {
            $0.background.a == 0 && $0.borderWidths.top > 0 && abs($0.bounds.size.width - f.size.width.value) < 0.6
        }.count
    }
    let touch = try window { TextField("P", text: .constant("Hello")).textFieldStyle(rounded).accessibilityIdentifier("f") }
    let desk = try desktop { TextField("P", text: .constant("Hello")).textFieldStyle(rounded).accessibilityIdentifier("f") }
    let deskRings = try ringRects(desk), touchRings = try ringRects(touch)
    #expect(deskRings >= 1, "a desktop field draws its ring")
    #expect(touchRings == 0, "a touch field draws none")
    let focused = try touch.focusedElement
    #expect(focused != nil, "and it is focused")
}

/// **A secure field matches** (`IOS-F3`): the same height and chrome as the text field; automatic is bare. Mutation: resolve
/// the secure field's style from the environment alone.
@Test @MainActor func aSecureFieldMatches() throws {
    let w = try window {
        TextField("P", text: .constant("Hello")).textFieldStyle(rounded).accessibilityIdentifier("t")
        SecureField("P", text: .constant("Hello")).textFieldStyle(rounded).accessibilityIdentifier("s")
        SecureField("P", text: .constant("Hello")).accessibilityIdentifier("a")
    }
    let secureHeight = try frame(w, "s").size.height, textHeight = try frame(w, "t").size.height
    #expect(abs(secureHeight.value - textHeight.value) <= 1.5, "the bullets' line differs by a point at most: \(secureHeight) against \(textHeight)")
    let rect = try #require(try chrome(w, "s").first)
    #expect(rect.cornerRadii.topLeft == 5)
    let line = try bodyLine(), bare = try chrome(w, "a").isEmpty, height = try frame(w, "a").size.height.value
    #expect(bare && abs(height - line) < 0.6, "automatic is bare")
}

/// **A vertical field grows without chrome** (`IOS-F1`'s style, `VT-B`): automatic and vertical is bare and one line tall,
/// two lines taller by a line. Mutation: leave `.automatic` bordered on touch.
@Test @MainActor func aVerticalFieldGrowsWithoutChrome() throws {
    let line = try bodyLine()
    let w = try window {
        TextField("P", text: .constant("one"), axis: .vertical).accessibilityIdentifier("a")
        TextField("P", text: .constant("one\ntwo"), axis: .vertical).accessibilityIdentifier("b")
    }
    let one = try frame(w, "a").size.height.value
    #expect(abs(one - line) < 0.6)
    let two = try frame(w, "b").size.height.value
    #expect(abs(two - 2 * line) < 1.2, "\(two)")
    let bareA = try chrome(w, "a").isEmpty, bareB = try chrome(w, "b").isEmpty
    #expect(bareA && bareB)
}

/// **A caller's border survives**: a `.border` and a `.background` written on a bare touch field are drawn, the field adding
/// none of its own. Mutation: `paintFieldChrome` called for a touch automatic field.
@Test @MainActor func aCallersBorderSurvives() throws {
    let w = try window {
        TextField("P", text: .constant("Hello")).background(Color.red).border(Color.green, width: 2).accessibilityIdentifier("f")
    }
    let f = try frame(w, "f")
    let atFrame = w.allRects.filter {
        abs($0.bounds.origin.x - f.origin.x.value) < 0.6 && abs($0.bounds.size.width - f.size.width.value) < 0.6
    }
    #expect(atFrame.contains { near(rgba($0.background), rgba(Color.red, in: w)) }, "the caller's background: \(atFrame.map { rgba($0.background) })")
    #expect(atFrame.contains { $0.borderWidths.top == 2 }, "the caller's border")
    #expect(atFrame.count == 2, "and nothing of the field's own: \(atFrame.count)")
}

/// **A tap at the drawn text puts the caret there**: the text starts 7 in, so a tap at the end of the text lands at its end,
/// where the bare field's own text ends. Mutation: hit-test with insets of 0.
@Test @MainActor func aTapAtTheDrawnTextPutsTheCaretThere() throws {
    let w = try window {
        TextField("P", text: .constant("Hello")).accessibilityIdentifier("bare")
        TextField("P", text: .constant("Hello")).textFieldStyle(rounded).accessibilityIdentifier("box")
    }
    let bare = try frame(w, "bare"), box = try frame(w, "box")
    w.tap(at: Point(x: Pixels(bare.origin.x.value + bare.size.width.value - 2), y: Pixels(bare.origin.y.value + 8)))
    w.tick()
    let end = try #require(w.platformWindow.textInputAreas.last ?? nil).origin.x.value - bare.origin.x.value
    #expect(end > 20, "the text is wider than 20: \(end)")
    w.tap(at: Point(x: Pixels(box.origin.x.value + box.size.width.value - 2), y: Pixels(box.origin.y.value + 17)))
    w.tick()
    let boxEnd = try #require(w.platformWindow.textInputAreas.last ?? nil).origin.x.value - box.origin.x.value
    #expect(abs(boxEnd - (end + 7)) < 0.6, "\(boxEnd) against \(end) + 7")
    w.tap(at: Point(x: Pixels(box.origin.x.value + 7 + end / 2), y: Pixels(box.origin.y.value + 17)))
    w.tick()
    let mid = try #require(w.platformWindow.textInputAreas.last ?? nil).origin.x.value - box.origin.x.value
    #expect(mid > 7 && mid < boxEnd, "a tap inside the text puts the caret inside it: \(mid)")
}
