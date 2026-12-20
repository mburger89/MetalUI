import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// `UC-K`: on a touch window a segmented `Picker` is UIKit's segmented control and a menu `Picker` is the accent-coloured value
// with a double chevron and no title row (spec §3.9; probe `swiftui-ios-controls.swift` `IOS-P1` to `P6`). The harness draws
// text in Noto Sans, so a width is compared with a `Text`'s own, never with the iOS font's numbers. Each test names the
// mutation that reddens it.

private let red = Color(hex: 0xFF0000)
private let green = Color(hex: 0x34C759)

@MainActor private final class Choice {
    var value = 2
    var binding: Binding<Int> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

@MainActor private func pickerWindow<Content: ElementGroup>(
    touch: Bool = true, @ElementBuilder _ content: @escaping @MainActor () -> Content
) throws -> TestWindow {
    let options: HeadlessPlatformWindow.Options = touch ? .init(interfaceTraits: .touch) : .init()
    let w = try harnessWindow(size: sz(400, 300), options: options) {
        VStack(alignment: .leading, spacing: Pixels(10)) { content() }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func rgba(_ color: Color, in w: TestWindow, scheme: ColorScheme = .light) -> Rgba {
    color.resolved(theme: w.window.theme, scheme: scheme).toRgba()
}

@MainActor private func rgba(_ m: MUIHsla) -> Rgba { Hsla(h: m.h, s: m.s, l: m.l, a: m.a).toRgba() }

private func near(_ a: Rgba, _ b: Rgba, _ tolerance: Float = 0.012) -> Bool {
    abs(a.r - b.r) < tolerance && abs(a.g - b.g) < tolerance && abs(a.b - b.b) < tolerance && abs(a.a - b.a) < tolerance
}

private func close(_ a: Float, _ b: Float, _ tolerance: Float = 0.01) -> Bool { abs(a - b) < tolerance }

private func center(_ frame: Bounds<Pixels>) -> Point<Pixels> {
    Point(x: Pixels(frame.origin.x.value + frame.size.width.value / 2), y: Pixels(frame.origin.y.value + frame.size.height.value / 2))
}

@MainActor private func segmentedGroup(_ w: TestWindow) throws -> Bounds<Pixels> { try w.elements(role: .radioGroup)[0].frame }

@MainActor private func threeSegments(_ c: Choice) -> some ElementGroup {
    Picker("Mode", selection: c.binding) { Text("One").tag(1); Text("Two").tag(2); Text("Three").tag(3) }.pickerStyle(.segmented)
}

/// The rects of one fill colour.
@MainActor private func rects(_ w: TestWindow, _ color: Color) -> [MUIRect] {
    w.allRects.filter { near(rgba($0.background), rgba(color, in: w)) }
}

// MARK: segmented

/// **A segmented picker is 31 tall and as wide as the offer** (`IOS-P2`), 48 at `.large` (`IOS-P4`). Mutations: the desktop's
/// 24 on a touch window (height); `fillsOffer` left false (width, which is then the segments' natural widths).
@Test @MainActor func aSegmentedPickerIs31TallAndFillsTheWidth() throws {
    let c = Choice()
    let w = try pickerWindow { threeSegments(c) }
    let group = try segmentedGroup(w)
    #expect(group.size.width.value == 400 && group.size.height.value == 31, "\(group)")
    let large = try pickerWindow { threeSegments(c).controlSize(.large) }
    let largeGroup = try segmentedGroup(large)
    #expect(largeGroup.size.height.value == 48, "\(largeGroup)")
    let desktop = try pickerWindow(touch: false) { threeSegments(c) }
    let desktopGroup = try segmentedGroup(desktop)
    #expect(desktopGroup.size.height.value == 24 && desktopGroup.size.width.value < 400,
            "a desktop picker is 24 tall and hugs its segments: \(desktopGroup)")
}

/// **The thumb is inset 2 inside a track of the segment fill** (`IOS-P2`: 196 by 28 in a 200 by 32), the track a `trackFill`
/// capsule and the thumb `selectedSegment` with no edge. Mutations: `inset` 0 on a touch window (thumb rect); the desktop's
/// `surfaceSecondary` track; the thumb's border left on; the touch track drawn on a desktop window (the desktop arm).
@Test @MainActor func theThumbIsInsetTwo() throws {
    let c = Choice()
    let w = try pickerWindow { threeSegments(c) }
    let group = try segmentedGroup(w)
    let track = try #require(rects(w, TouchPalette.trackFill).first { close($0.bounds.size.width, 400) }, "the track")
    #expect(close(track.bounds.origin.x, group.origin.x.value) && close(track.bounds.size.height, 31), "\(track.bounds)")
    #expect(track.cornerRadii.topLeft >= 15.5, "a capsule: \(track.cornerRadii)")
    let thumb = try #require(rects(w, TouchPalette.selectedSegment).first { $0.bounds.size.height < 31 }, "the thumb")
    let share: Float = (400 - 4) / 3
    #expect(close(thumb.bounds.origin.x, group.origin.x.value + 2 + share), "the second segment: \(thumb.bounds)")
    #expect(close(thumb.bounds.origin.y, group.origin.y.value + 2) && close(thumb.bounds.size.height, 27), "\(thumb.bounds)")
    #expect(close(thumb.bounds.size.width, share), "\(thumb.bounds)")
    #expect(thumb.cornerRadii.topLeft >= 13.5, "\(thumb.cornerRadii)")
    #expect(w.allRects.allSatisfy { $0.borderWidths.top == 0 }, "no edge (the edge is its own rect): \(w.allRects.filter { $0.borderWidths.top > 0 }.map(\.bounds))")
    let desktop = try pickerWindow(touch: false) { threeSegments(c) }
    let edged = try #require(desktop.allRects.first { $0.borderWidths.top > 0 && $0.bounds.size.height < 31 }, "a desktop thumb has its edge")
    #expect(edged.borderWidths.top == 1, "\(edged.borderWidths)")
    #expect(!rects(desktop, Color(.surfaceSecondary)).isEmpty && rects(desktop, TouchPalette.trackFill).isEmpty,
            "a desktop track keeps `surfaceSecondary`")
}

@MainActor private final class FontLog {
    var fonts: [String: Font?] = [:]
}

/// An option whose text records the font it is built under.
@MainActor private func probed(_ name: String, in log: FontLog) -> EnvironmentScope<Text> {
    Text(name).transformEnvironment(\.font) { log.fonts[name] = .some($0) }
}

/// **The selected label is medium and 13 points; the others regular** (`IOS-P2`): each option is built under `.footnote`, the
/// selected one `.footnote` at medium weight (the harness's font draws both weights at one width, so the environment is read);
/// and a one-option picker hugging its label is that label's width plus 12 on each side and the track's 2. Mutations: the
/// selected label left regular; the labels left at the body font (both arms).
@Test @MainActor func theSelectedLabelIsMedium() throws {
    let log = FontLog()
    let c = Choice()
    _ = try pickerWindow {
        Picker("Mode", selection: c.binding) {
            probed("One", in: log).tag(1)
            probed("Two", in: log).tag(2)
        }.pickerStyle(.segmented)
    }
    #expect(log.fonts["Two"] == .some(.some(Font.footnote.weight(.medium))), "selected: \(String(describing: log.fonts["Two"]))")
    #expect(log.fonts["One"] == .some(.some(Font.footnote)), "unselected: \(String(describing: log.fonts["One"]))")
    let desktop = FontLog()
    _ = try pickerWindow(touch: false) {
        Picker("Mode", selection: c.binding) { probed("Two", in: desktop).tag(2) }.pickerStyle(.segmented)
    }
    #expect(desktop.fonts["Two"] == .some(nil), "a desktop segment's font is the environment's: \(String(describing: desktop.fonts["Two"]))")
    let w = try pickerWindow {
        Picker("Mode", selection: .constant(1)) { Text("Mmmmmm").tag(1) }.pickerStyle(.segmented).fixedSize()
        Text("Mmmmmm").font(.footnote).accessibilityIdentifier("reference")
    }
    let reference = try w.element(identifier: "reference").frame.size.width.value
    let group = try segmentedGroup(w)
    #expect(close(group.size.width.value, reference + 28, 0.05), "\(group.size.width.value) against \(reference) + 28")
}

/// **A tap on a segment selects it**, where the equal shares put it. Mutation: `fillsOffer` left false (the third segment's
/// centre is then past the last segment).
@Test @MainActor func aTapSelectsASegment() throws {
    let c = Choice()
    let w = try pickerWindow { threeSegments(c) }
    let group = try segmentedGroup(w)
    let share: Float = (400 - 4) / 3
    w.tap(at: Point(x: Pixels(group.origin.x.value + 2 + share * 2.5), y: Pixels(group.origin.y.value + 15)))
    #expect(c.value == 3, "\(c.value)")
    w.tap(at: Point(x: Pixels(group.origin.x.value + 2 + share * 0.5), y: Pixels(group.origin.y.value + 15)))
    #expect(c.value == 1, "\(c.value)")
}

/// **`.segmentedPickerShape` still wins** (`SD-E`): a rounded rectangle's radius for the track and 2 less for the thumb, a
/// capsule's half the height. Mutation: `segmentRadii` answering the automatic radii for every shape on touch.
@Test @MainActor func segmentedPickerShapeStillWins() throws {
    let c = Choice()
    let rounded = try pickerWindow { threeSegments(c).segmentedPickerShape(.roundedRectangle(radius: 6)) }
    let track = try #require(rects(rounded, TouchPalette.trackFill).first { close($0.bounds.size.width, 400) })
    let thumb = try #require(rects(rounded, TouchPalette.selectedSegment).first { $0.bounds.size.height < 31 })
    #expect(close(track.cornerRadii.topLeft, 6) && close(thumb.cornerRadii.topLeft, 4), "\(track.cornerRadii), \(thumb.cornerRadii)")
    let capsule = try pickerWindow { threeSegments(c).segmentedPickerShape(.capsule) }
    let capsuleTrack = try #require(rects(capsule, TouchPalette.trackFill).first { close($0.bounds.size.width, 400) })
    #expect(close(capsuleTrack.cornerRadii.topLeft, 15.5), "\(capsuleTrack.cornerRadii)")
}

/// **A touch segmented picker draws no title, and keeps it as its label** (`IOS-P2`'s empty title; `UC-K`). Mutation: the title
/// row left on for a segmented picker on touch.
@Test @MainActor func aSegmentedPickerShowsNoTitleButIsStillLabelled() throws {
    let c = Choice()
    let w = try pickerWindow { threeSegments(c) }
    w.recordsDrawnText = true
    let texts = try w.allDrawnText
    #expect(!texts.contains("Mode"), "\(texts)")
    let group = try w.elements(role: .radioGroup)[0]
    #expect(group.label == "Mode")
    let desktop = try pickerWindow(touch: false) { threeSegments(c) }
    desktop.recordsDrawnText = true
    let desktopTexts = try desktop.allDrawnText
    #expect(desktopTexts.contains("Mode"), "a desktop picker keeps its title row: \(desktopTexts)")
}

// MARK: menu

@MainActor private func menuPicker(_ c: Choice) -> some ElementGroup {
    Picker("Colour", selection: c.binding) { Text("Red").tag(1); Text("Green").tag(2) }.pickerStyle(.menu)
}

/// **A menu picker is its value and a double chevron** (`IOS-P1`): the selected title, no title row, 12 of padding each side
/// and 7 above and below, the title box as wide as the widest option, 4.5 points, then a 12 by 15 chevron. Mutations: the
/// title row left on (the drawn text); the chevron's 12 by 15 frame removed (the width); the padding removed (width and height).
@Test @MainActor func aMenuPickerShowsItsValueAndNoTitle() throws {
    let c = Choice()
    let w = try pickerWindow {
        menuPicker(c)
        Text("Green").accessibilityIdentifier("widest")
    }
    w.recordsDrawnText = true
    let button = try w.element(label: "Colour")
    let drawn = try w.drawnText(in: button)
    #expect(drawn == ["Green"], "\(drawn)")
    let texts = try w.allDrawnText
    #expect(!texts.contains("Colour"), "\(texts)")
    let title = try w.element(identifier: "widest").frame.size
    #expect(close(button.frame.size.width.value, title.width.value + 12 + 4.5 + 12 + 12, 0.6), "\(button.frame.size) against \(title)")
    #expect(close(button.frame.size.height.value, max(title.height.value, 15) + 14, 0.05), "\(button.frame.size) against \(title)")
    let desktop = try pickerWindow(touch: false) { menuPicker(c) }
    desktop.recordsDrawnText = true
    let desktopTexts = try desktop.allDrawnText
    #expect(desktopTexts.contains("Colour"), "a desktop menu picker keeps its title: \(desktopTexts)")
}

/// **The double chevron is drawn on a platform whose bundled icon set has no such symbol** (the screenshot finding of record 520:
/// on iOS the picker showed its value and no chevron, since `Image(systemName: "chevron.up.chevron.down")` has no bundled
/// icon). With the bundled route forced (as iOS always takes it) one image quad, the stroked path, sits inside the button's 12 by
/// 15 chevron frame at its trailing end. Mutation: the picker's chevron back to the symbol (no quad there).
@Test @MainActor func theChevronIsDrawnWhereSymbolsAreBundled() throws {
    SymbolRoute.forcesBundled = true
    defer { SymbolRoute.forcesBundled = false }
    let c = Choice()
    let w = try pickerWindow { menuPicker(c) }
    let button = try w.element(label: "Colour").frame
    let frameX = button.origin.x.value + button.size.width.value - 12 - 12   // the 12-point padding, then the 12-point frame
    let inChevron = w.allImages.filter { $0.bounds.origin.x >= frameX && $0.bounds.origin.x + $0.bounds.size.width <= frameX + 12 }
    #expect(inChevron.count == 1, "one chevron quad in the 12-point frame at the trailing end of \(button): \(w.allImages.map(\.bounds))")
}

/// **The title is still the accessibility label and the value is the selected title.** Mutation: `labelHidden` dropping the
/// label on touch.
@Test @MainActor func itsTitleIsStillRead() throws {
    let c = Choice()
    let w = try pickerWindow { menuPicker(c) }
    let button = try w.element(label: "Colour")
    #expect(button.label == "Colour" && button.value == "Green", "\(String(describing: button.label)), \(String(describing: button.value))")
    #expect(button.role == .popUpButton, "\(button.role)")
}

/// **The value is the accent; a `.tint` recolours it and a `.foregroundStyle` does not** (spec §3.9). Mutations: the explicit
/// colour dropped from the title (a written foreground then recolours it); `environment.tint` left out of the look.
@Test @MainActor func theTitleIsTheAccentATintRecoloursItAndAForegroundStyleDoesNot() throws {
    let c = Choice()
    func colours(_ build: @escaping @MainActor () -> some ElementGroup) throws -> [Rgba] {
        let w = try pickerWindow(build)
        return try w.drawnTextColors(in: w.element(label: "Colour")).map { $0.toRgba() }
    }
    let accent = Color(.accent)
    let plain = try colours { menuPicker(c) }
    let reference = try pickerWindow { menuPicker(c) }
    #expect(plain.count == 1 && near(plain[0], rgba(accent, in: reference)), "\(plain)")
    let tinted = try colours { menuPicker(c).tint(green) }
    #expect(tinted.count == 1 && near(tinted[0], rgba(green, in: reference)), "\(tinted)")
    let written = try colours { menuPicker(c).foregroundStyle(red) }
    #expect(written.count == 1 && near(written[0], rgba(accent, in: reference)), "\(written)")
}

/// **Under `.bordered` the title is the plain label colour on `controlFill`, and the size is the unbordered picker's**
/// (padding 12 by 7 either way). Mutations: the accent kept under `.bordered`; the picker's own padding kept as well as the
/// button's (the bordered picker grows by 24 by 14).
@Test @MainActor func aBorderedMenuPickerIsThePlainLabelOnTheFill() throws {
    let c = Choice()
    let bordered = try pickerWindow { menuPicker(c).buttonStyle(.bordered) }
    let plain = try pickerWindow { menuPicker(c) }
    let button = try bordered.element(label: "Colour")
    let colours = bordered.drawnTextColors(in: button).map { $0.toRgba() }
    #expect(colours.count == 1 && near(colours[0], rgba(Color(.textPrimary), in: bordered)), "\(colours)")
    #expect(!rects(bordered, TouchPalette.controlFill).isEmpty, "the capsule is controlFill")
    #expect(button.frame.size == (try plain.element(label: "Colour").frame.size), "\(button.frame.size)")
    let disabled = try pickerWindow { menuPicker(c).disabled(true) }
    let grey = disabled.drawnTextColors(in: try disabled.element(label: "Colour")).map { $0.toRgba() }
    #expect(grey.count == 1 && near(grey[0], rgba(TouchPalette.disabledLabel, in: disabled)), "\(grey)")
}

/// **Choosing from the native menu writes the selection**: the menu lists every option, the selected one on. Mutation: the
/// option's `run` writing nothing (`PickerMenuOptions`).
@Test @MainActor func choosingFromTheNativeMenuWrites() throws {
    let c = Choice()
    let w = try pickerWindow { menuPicker(c) }
    w.tap(at: center(try w.element(label: "Colour").frame))
    let items = try #require(w.platformWindow.presentedMenus.last?.menu.items, "the menu was presented")
    #expect(items.map(\.title) == ["Red", "Green"] && items.map(\.isOn) == [false, true], "\(items.map { ($0.title, $0.isOn) })")
    try w.chooseMenuItem("Red")
    #expect(c.value == 1, "\(c.value)")
}
