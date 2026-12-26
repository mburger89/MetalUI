import Testing
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
import MetalUIScene
@testable import MetalUI

// The selected segment's tint and the checkmark's colour (rulings `SD-F` and `BY-R`, record 533; probe
// `swiftui-control-tint.swift`): a tinted selected segment fills with the tint and draws no edge, and its label and the
// checkbox's mark are white up to a relative luminance of 0.49 and black above it.

private let lilac: UInt32 = 0xBD93F9
private let white = Hsla(h: 0, s: 0, l: 1, a: 1)
private let black = Hsla(h: 0, s: 0, l: 0, a: 1)

/// The probe's 26 tints, converted to sRGB, and whether SwiftUI drew a black mark on each.
private let probed: [(hex: UInt32, dark: Bool)] = [
    (0x505050, false), (0x707070, false), (0x808080, false), (0x909090, false), (0xA0A0A0, false), (0xB0B0B0, false),
    (0xC0C0C0, true), (0xD0D0D0, true), (0xE0E0E0, true),
    (0xBD93F9, false), (0xD0B0FF, true), (0xFF79C6, false), (0x50FA7B, true), (0x8BE9FD, true), (0xF1FA8C, true),
    (0x6155F5, false), (0xFF2D55, false), (0xFF383C, false), (0x0088FF, false), (0xAC7F5E, false), (0xFF8D28, false),
    (0x34C759, false), (0x00C0E8, false), (0x00C3D0, false), (0x00C8B3, false), (0xFFCC00, true),
    (0xFF375F, false), (0x6D7CFF, false), (0xFF4245, false), (0x0091FF, false), (0xB78A66, false), (0xFF9230, false),
    (0x30D158, false), (0xFFD600, true), (0x00D2E0, true), (0x00DAC3, true), (0x3CD3FE, true)
]

/// Black above 0.49, white at or below: every tint the probe drew, on both sides of the threshold.
@Test(arguments: probed) func theMarkColourFollowsTheProbeOnEveryTint(_ arm: (hex: UInt32, dark: Bool)) {
    #expect(prefersDarkMark(on: Hsla.rgb(arm.hex)) == arm.dark, "\(String(arm.hex, radix: 16))")
}

/// The check runs for every painted checkbox and tinted picker: it allocates nothing.
@Test func theMarkColourAllocatesNothing() throws {
    let colours = probed.map { Hsla.rgb($0.hex) }
    var dark = 0
    let run = {
        var index = 0
        while index < colours.count * 100 {
            if prefersDarkMark(on: colours[index % colours.count]) { dark += 1 }
            index += 1
        }
    }
    run()   // the first call may set up runtime metadata
    let count = try #require(countAllocations { run() })
    #expect(dark > 0)
    #expect(count == 0, "\(count)")
}

private func hsla(_ c: MUIHsla) -> Hsla { Hsla(h: c.h, s: c.s, l: c.l, a: c.a) }
private func same(_ a: Hsla, _ b: Hsla) -> Bool {
    let (x, y) = (a.toRgba(), b.toRgba())
    return abs(x.r - y.r) < 0.006 && abs(x.g - y.g) < 0.006 && abs(x.b - y.b) < 0.006 && abs(x.a - y.a) < 0.006
}

/// What one segment of a drawn picker shows: the rects at its frame and the colours of the glyphs inside it.
private struct Segment {
    var rects: [MUIRect]
    var glyphs: [Hsla]
    var fill: Hsla? { rects.first { $0.background.a > 0 }.map { hsla($0.background) } }
    var hasEdge: Bool { rects.contains { $0.borderWidths.top > 0 } }
}

@MainActor private func segment(_ w: TestWindow, _ index: Int) throws -> Segment {
    let frame = try w.elements(role: .radioButton)[index].frame
    let scale: Float = 1   // the harness default
    let minX = frame.origin.x.value * scale, minY = frame.origin.y.value * scale
    let maxX = minX + frame.size.width.value * scale, maxY = minY + frame.size.height.value * scale
    let rects = w.scene.rects.filter {
        abs($0.bounds.origin.x - minX) < 0.5 && abs($0.bounds.origin.y - minY) < 0.5
            && abs($0.bounds.size.width - (maxX - minX)) < 0.5 && abs($0.bounds.size.height - (maxY - minY)) < 0.5
    }
    let glyphs = w.allGlyphs.filter {
        let x = $0.bounds.origin.x + $0.bounds.size.width / 2, y = $0.bounds.origin.y + $0.bounds.size.height / 2
        return x >= minX && x < maxX && y >= minY && y < maxY
    }
    return Segment(rects: rects, glyphs: glyphs.map { hsla($0.color) })
}

@MainActor private func picker(_ content: @escaping @MainActor () -> some ElementGroup,
                               direction: LayoutDirection = .leftToRight) throws -> TestWindow {
    try TestWindow(size: Size(width: Pixels(400), height: Pixels(120))) {
        VStack { content() }.environment(\.layoutDirection, direction)
    }
}

@MainActor private func plainOptions() -> some ElementGroup {
    Picker("", selection: .constant(1)) {
        Text("S").tag(0)
        Text("M").tag(1)
        Text("L").tag(2)
    }.pickerStyle(.segmented).labelsHidden()
}

@MainActor private func expect(_ w: TestWindow, segment index: Int, fill: Hsla, label: Hsla,
                               sourceLocation: SourceLocation = #_sourceLocation) throws {
    let drawn = try segment(w, index)
    let got = try #require(drawn.fill, "no filled rect", sourceLocation: sourceLocation)
    #expect(same(got, fill), "fill \(got.toRgba()) against \(fill.toRgba())", sourceLocation: sourceLocation)
    #expect(!drawn.glyphs.isEmpty, "no label glyphs", sourceLocation: sourceLocation)
    #expect(drawn.glyphs.allSatisfy { same($0, label) }, "label \(drawn.glyphs.map { $0.toRgba() })",
            sourceLocation: sourceLocation)
}

/// `SD-F`: the selected segment of a tinted picker is the tint exactly, with no edge, under a white label; the others
/// keep the text colour. Right-to-left too.
@Test(arguments: [LayoutDirection.leftToRight, .rightToLeft])
@MainActor func aTintedSelectedSegmentFillsWithTheTint(_ direction: LayoutDirection) throws {
    let w = try picker({ plainOptions().tint(Color(hex: lilac)) }, direction: direction)
    try expect(w, segment: 1, fill: Hsla.rgb(lilac), label: white)
    #expect(try !segment(w, 1).hasEdge, "no hairline edge on a tinted segment")
    let text = w.window.theme[.textPrimary]
    for index in [0, 2] {
        let other = try segment(w, index)
        #expect(other.fill == nil && other.glyphs.allSatisfy { same($0, text) }, "segment \(index)")
    }
}

/// A light tint takes a black label; `.controlAccentForeground` overrides the rule on the tinted segment only.
@Test @MainActor func theSelectedLabelFollowsTheRuleAndTheAccentForeground() throws {
    let yellow = try picker { plainOptions().tint(.yellow) }
    try expect(yellow, segment: 1, fill: Hsla.rgb(0xFFCC00), label: black)
    let chosen = try picker { plainOptions().tint(Color(hex: lilac)).controlAccentForeground(.black) }
    try expect(chosen, segment: 1, fill: Hsla.rgb(lilac), label: black)
    #expect(try segment(chosen, 0).glyphs.allSatisfy { same($0, chosen.window.theme[.textPrimary]) })
    let none = try picker { plainOptions().tint(Color(hex: lilac)).controlAccentForeground(.black).controlAccentForeground(nil) }
    try expect(none, segment: 1, fill: Hsla.rgb(lilac), label: black)
    let reset = try picker { plainOptions().controlAccentForeground(nil).tint(Color(hex: lilac)).controlAccentForeground(.black) }
    try expect(reset, segment: 1, fill: Hsla.rgb(lilac), label: white)
}

/// A colour the caller set on the label wins, on the option or above the picker.
@Test @MainActor func aLabelColourTheCallerSetStillWins() throws {
    let red = Hsla.rgb(0xFF383C)
    let own = try picker {
        Picker("", selection: .constant(0)) {
            Text("S").foregroundStyle(.red).tag(0)
            Text("M").tag(1)
        }.pickerStyle(.segmented).labelsHidden().tint(Color(hex: lilac))
    }
    try expect(own, segment: 0, fill: Hsla.rgb(lilac), label: red)
    let inherited = try picker { plainOptions().foregroundStyle(.red).tint(Color(hex: lilac)) }
    try expect(inherited, segment: 1, fill: Hsla.rgb(lilac), label: red)
}

/// Untinted, and tinted in a window that is not key: the neutral pill with its edge and the text colour, as before.
@Test @MainActor func anUntintedOrNonKeyPickerKeepsTheNeutralPill() throws {
    let untinted = try picker { plainOptions().controlAccentForeground(.black) }
    let tinted = try picker { plainOptions().tint(Color(hex: lilac)) }
    tinted.setControlActiveState(.inactive)
    for w in [untinted, tinted] {
        let theme = w.window.theme
        try expect(w, segment: 1, fill: theme[.surface], label: theme[.textPrimary])
        #expect(try segment(w, 1).hasEdge)
    }
    tinted.setControlActiveState(.key)
    try expect(tinted, segment: 1, fill: Hsla.rgb(lilac), label: white)
}

/// A selection change moves the tint and the label colour with it, and a disabled picker stays tinted in its 0.5 scope.
@Test @MainActor func theTintFollowsTheSelectionAndADisabledPickerStaysTinted() throws {
    let box = Chosen()
    let w = try picker {
        Picker("", selection: box.binding) {
            Text("S").tag(0)
            Text("M").tag(1)
        }.pickerStyle(.segmented).labelsHidden().tint(.yellow)
    }
    try w.click(try w.elements(role: .radioButton)[1])
    try expect(w, segment: 1, fill: Hsla.rgb(0xFFCC00), label: black)
    #expect(try segment(w, 0).fill == nil)
    let disabled = try picker { plainOptions().tint(.yellow).disabled(true) }
    let drawn = try segment(disabled, 1)
    let fill = try #require(drawn.fill)
    #expect(abs(fill.a - 0.5) < 0.01, "\(fill.a)")
}

@MainActor private final class Chosen {
    var value = 0
    var binding: Binding<Int> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

// MARK: - The checkmark (`BY-R`)

/// The most opaque texel of the one mark drawn, as straight RGB bytes.
@MainActor private func markInk(_ w: TestWindow) throws -> [Int] {
    let image = try #require(w.allImages.first)
    let texture = w.scene.textures[Int(image.texture)]
    var best = [0, 0, 0, 0]
    for y in 0..<texture.height {
        for x in 0..<texture.width {
            let i = (y * texture.width + x) * 4
            let a = Int(texture.pixels[i + 3])
            if a > best[3] { best = [Int(texture.pixels[i]), Int(texture.pixels[i + 1]), Int(texture.pixels[i + 2]), a] }
        }
    }
    try #require(best[3] > 0)
    return (0..<3).map { min(255, best[$0] * 255 / best[3]) }
}

@MainActor private func checkbox(_ content: @escaping @MainActor () -> some ElementGroup) throws -> TestWindow {
    try TestWindow(size: Size(width: Pixels(200), height: Pixels(80))) { VStack { content() } }
}

@MainActor private func on() -> some ElementGroup { Toggle("On", isOn: .constant(true)) }

/// `BY-R`: the lilac mark is white by the rule and black when asked; yellow is black by the rule.
@Test @MainActor func theCheckmarkFollowsTheRuleAndTheAccentForeground() throws {
    #expect(try markInk(checkbox { on().tint(Color(hex: lilac)) }) == [255, 255, 255])
    #expect(try markInk(checkbox { on().tint(Color(hex: lilac)).controlAccentForeground(.black) }) == [0, 0, 0])
    #expect(try markInk(checkbox { on().tint(.yellow) }) == [0, 0, 0])
    #expect(try markInk(checkbox { on().tint(.yellow).controlAccentForeground(.white) }) == [255, 255, 255])
    #expect(try markInk(checkbox { on().controlAccentForeground(.black) }) == [0, 0, 0], "untinted takes it too")
}

/// The untinted mark is white on the theme's light and dark accents, as before.
@Test(arguments: [Theme.light, .dark]) @MainActor func theDefaultAccentsKeepAWhiteMark(_ theme: Theme) throws {
    #expect(try markInk(checkbox { on().theme(theme) }) == [255, 255, 255])
}

/// A window that is not key and a disabled box keep the text colour, whatever was asked.
@Test @MainActor func aNonKeyOrDisabledMarkKeepsTheTextColour() throws {
    let w = try checkbox { on().tint(.yellow).controlAccentForeground(Color(hex: lilac)) }
    let disabled = try checkbox { on().tint(.yellow).controlAccentForeground(Color(hex: lilac)).disabled(true) }
    w.setControlActiveState(.inactive)
    for window in [w, disabled] {
        let text = Int((window.window.theme[.textPrimary].toRgba().r * 255).rounded())
        #expect(abs(try markInk(window)[0] - text) <= 3)
    }
}

/// Many accent foregrounds keep the mark cache at its limit.
@Test @MainActor func manyAccentForegroundsKeepTheMarkCacheBounded() throws {
    let step = Chosen()
    let w = try checkbox { on().controlAccentForeground(Color(hex: 0x101010 + UInt32(step.value) * 0x030201)) }
    let before = CheckmarkImage.rasterizations
    for value in 1...(CheckmarkImage.limit * 2) {
        step.value = value
        w.window.setNeedsRedraw(); w.advance(by: 0.05)
    }
    #expect(CheckmarkImage.rasterizations - before >= CheckmarkImage.limit, "each colour is rasterized")
    #expect(CheckmarkImage.held <= CheckmarkImage.limit, "\(CheckmarkImage.held)")
}

// MARK: - Cost

private struct UntintedPicker: Component {
    var content: some ElementGroup { plainOptions() }
}
private struct TintedPicker: Component {
    var content: some ElementGroup { plainOptions().tint(Color(hex: lilac)) }
}

/// A tinted picker asks what an untinted one asks and pins its extra allocations against a same-process control.
@Test @MainActor func aTintedPickerCostsItsPinnedAllocations() throws {
    func measure<C: Component>(_ make: @escaping @MainActor () -> C) throws -> (requests: Int, idle: Int) {
        let w = try TestWindow(size: Size(width: Pixels(400), height: Pixels(120))) { VStack(spacing: 0) { make() } }
        w.window.setNeedsRedraw(); w.tick(); w.tick()
        let idle = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
        return (w.lastFrameWork.elementRequests, idle)
    }
    _ = try measure { UntintedPicker() }   // warm the process
    _ = try measure { TintedPicker() }
    let control = try measure { UntintedPicker() }
    let tinted = try measure { TintedPicker() }
    print("COST untinted \(control) tinted \(tinted)")
    #expect(tinted.requests == control.requests)
    #expect(control.requests == 11)
    #expect(tinted.idle <= control.idle, "tinted \(tinted.idle) against \(control.idle)")
}
