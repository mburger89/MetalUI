import Testing
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
import MetalUIScene
@testable import MetalUI

// The segmented picker's trough colour (`SD-G`) and the slider's knob in dark (`DD-AM`), record 539; probe
// `swiftui-control-chrome.swift`: SwiftUI's knob is #FFFFFF in light and dark.

private func hsla(_ c: MUIHsla) -> Hsla { Hsla(h: c.h, s: c.s, l: c.l, a: c.a) }
private func same(_ a: Hsla, _ b: Hsla) -> Bool {
    let (x, y) = (a.toRgba(), b.toRgba())
    return abs(x.r - y.r) < 0.006 && abs(x.g - y.g) < 0.006 && abs(x.b - y.b) < 0.006 && abs(x.a - y.a) < 0.006
}
private let white = Hsla(h: 0, s: 0, l: 1, a: 1)

@MainActor private func window<C: ElementGroup>(_ content: @escaping @MainActor () -> C) throws -> TestWindow {
    try TestWindow(size: Size(width: Pixels(300), height: Pixels(160))) { VStack(spacing: 0) { content() } }
}

// MARK: - The trough (`SD-G`)

private let trough = Color(hex: 0xCFD3DB)

/// The track rect: the one under every segment, from the first's leading edge to the last's trailing edge.
@MainActor private func track(_ w: TestWindow) throws -> MUIRect {
    let segments = try w.elements(role: .radioButton).map(\.frame)
    let minX = try #require(segments.map { $0.origin.x.value }.min())
    let maxX = try #require(segments.map { $0.origin.x.value + $0.size.width.value }.max())
    let y = segments[0].origin.y.value, height = segments[0].size.height.value
    return try #require(w.scene.rects.first {
        abs($0.bounds.origin.x - minX) < 0.5 && abs($0.bounds.size.width - (maxX - minX)) < 0.5
            && abs($0.bounds.origin.y - y) < 0.5 && abs($0.bounds.size.height - height) < 0.5 && $0.background.a > 0
    }, "no track rect")
}

@MainActor private func segmented() -> some ElementGroup {
    Picker("", selection: .constant(1)) {
        Text("S").tag(0)
        Text("M").tag(1)
    }.pickerStyle(.segmented).labelsHidden()
}

/// The set colour fills the trough, at the same place and radius, and leaves the selected segment alone.
@Test @MainActor func aSetTroughColourFillsTheTrough() throws {
    let plain = try window { segmented() }
    let set = try window { segmented().segmentedControlTrough(trough) }
    let (a, b) = (try track(plain), try track(set))
    #expect(same(hsla(b.background), Hsla.rgb(0xCFD3DB)), "\(hsla(b.background).toRgba())")
    #expect(a.bounds.origin.x == b.bounds.origin.x && a.bounds.size.width == b.bounds.size.width)
    #expect(a.cornerRadii.topLeft == b.cornerRadii.topLeft)
    let pill = { (w: TestWindow) in w.scene.rects.filter { $0.borderWidths.top > 0 }.map { hsla($0.background) } }
    #expect(pill(plain) == pill(set) && pill(set).count == 1)
}

/// Unset and `nil` are the theme's `surfaceSecondary`; the nearest writer wins.
@Test @MainActor func theTroughDefaultsToSurfaceSecondaryAndTheNearestWriterWins() throws {
    let plain = try window { segmented() }
    let theme = plain.window.theme
    #expect(same(hsla(try track(plain).background), theme[.surfaceSecondary]))
    let cleared = try window { segmented().segmentedControlTrough(nil).segmentedControlTrough(trough) }
    #expect(same(hsla(try track(cleared).background), theme[.surfaceSecondary]))
    let nearest = try window { segmented().segmentedControlTrough(trough).segmentedControlTrough(.red) }
    #expect(same(hsla(try track(nearest).background), Hsla.rgb(0xCFD3DB)))
}

// MARK: - The knob (`DD-AM`)

/// The slider's knob: the one 20×16 rect.
@MainActor private func knob(_ w: TestWindow) throws -> MUIRect {
    try #require(w.scene.rects.first { $0.bounds.size.width == 20 && $0.bounds.size.height == 16 }, "no knob")
}

@MainActor private func slider(_ scheme: ColorScheme) throws -> TestWindow {
    try window { Slider(value: .constant(0.5)).environment(\.colorScheme, scheme) }
}

/// Light: the theme's `surface` with its one-point `separator` edge (it stands for SwiftUI's soft shadow).
@Test @MainActor func theLightSliderKnobKeepsItsSurfaceAndEdge() throws {
    let w = try slider(.light)
    let rect = try knob(w)
    #expect(same(hsla(rect.background), Theme.light.surface), "\(hsla(rect.background).toRgba())")
    #expect(rect.borderWidths.top == 1 && same(hsla(rect.borderColor), Theme.light.separator))
}

/// Dark: white, as SwiftUI's, with no edge.
@Test @MainActor func theDarkSliderKnobIsWhiteWithNoEdge() throws {
    let w = try slider(.dark)
    let rect = try knob(w)
    #expect(same(hsla(rect.background), white), "\(hsla(rect.background).toRgba())")
    #expect(rect.borderWidths.top == 0 && rect.borderWidths.left == 0)
}

// MARK: - Cost

private struct Controls: Component {
    var content: some ElementGroup {
        Picker("", selection: .constant(1)) {
            Text("S").tag(0)
            Text("M").tag(1)
        }.pickerStyle(.segmented).labelsHidden()
        Slider(value: .constant(0.5))
    }
}

@MainActor private func cost<C: Component>(_ make: @escaping @MainActor () -> C) throws -> (requests: Int, idle: Int) {
    let w = try window { make() }
    w.window.setNeedsRedraw(); w.tick(); w.tick()
    let idle = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    return (w.lastFrameWork.elementRequests, idle)
}

/// A segmented picker and a slider that set no colour cost what master's did (numbers measured over master's sources).
@Test @MainActor func unsetChromeColoursCostWhatMasterDid() throws {
    _ = try cost { Controls() }   // warm the process
    let plain = try cost { Controls() }
    let control = try cost { Controls() }
    print("COST chrome plain \(plain) control \(control)")
    #expect(plain.requests == 9)
    #expect(plain.idle <= control.idle, "\(plain.idle) against \(control.idle)")
}

private struct TroughControls: Component {
    var content: some ElementGroup { Controls().segmentedControlTrough(trough) }
}

/// A set trough colour asks no more elements, and allocates at most what the same controls do unset.
@Test @MainActor func aSetTroughColourAddsNoElementRequest() throws {
    _ = try cost { TroughControls() }
    let control = try cost { Controls() }
    let set = try cost { TroughControls() }
    print("COST chrome control \(control) set \(set)")
    #expect(set.requests == control.requests)
    #expect(set.idle <= control.idle + 7, "\(set.idle) against \(control.idle)")
}
