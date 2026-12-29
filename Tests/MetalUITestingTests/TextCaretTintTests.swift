import Foundation
import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// The caret and selection of a focused `TextField` and `TextEditor` (ruling `TI-K`, record 541; probe
// `swiftui-textfield-tint.swift`): the caret is the tint (else the theme's accent) whatever the text colour; a selection
// is the accent at 0.3 in light and an opaque mix of 0.3 accent and 0.7 #5A5A5A in dark; a window that is not key draws
// no caret and a `.separator` selection, and no frame at rest.

private enum Kind: CaseIterable { case rounded, plain, vertical, editor }

private let lilac = Color(red: 0xBD / 255.0, green: 0x93 / 255.0, blue: 0xF9 / 255.0)
private let green = Color(red: 0, green: 0.6, blue: 0)
/// SwiftUI's dark field base under a selection, as a fraction.
private let darkBase: Float = 0x5A / 255.0

private enum Tint: CaseIterable { case none, tint, accentColor }

@MainActor @ElementBuilder private func field(_ kind: Kind) -> some ElementGroup {
    switch kind {
    case .rounded:
        TextField("", text: .constant("MMM mmm")).foregroundColor(green).textFieldStyle(.roundedBorder).frame(width: Pixels(200))
    case .plain:
        TextField("", text: .constant("MMM mmm")).foregroundColor(green).textFieldStyle(.plain).frame(width: Pixels(200))
    case .vertical:
        TextField("", text: .constant("MMM mmm"), axis: .vertical).foregroundColor(green).frame(width: Pixels(200))
    case .editor:
        TextEditor(text: .constant("MMM mmm")).foregroundColor(green).frame(width: Pixels(200), height: Pixels(60))
    }
}

/// A focused field of `kind` under `tint`, with green text, so a caret in the text colour would show.
@MainActor private func focused(_ kind: Kind, _ tint: Tint, scheme: ColorScheme = .light) throws -> TestWindow {
    let w = try harnessWindow(colorScheme: scheme) {
        VStack(spacing: Pixels(0)) {
            switch tint {
            case .none: field(kind)
            case .tint: field(kind).tint(lilac)
            case .accentColor: field(kind).accentColor(lilac)
            }
        }
    }
    let frame = kind == .editor ? rect(100, 120, 200, 60) : rect(100, 138, 200, 24)
    w.click(at: pt(frame.origin.x.value + 150, frame.origin.y.value + (kind == .editor ? 8 : 12)))
    return w
}

private func rgba(_ r: MUIRect) -> Rgba {
    Hsla(h: r.background.h, s: r.background.s, l: r.background.l, a: r.background.a).toRgba()
}

private func matches(_ a: Rgba, _ b: Rgba) -> Bool {
    abs(a.r - b.r) < 0.004 && abs(a.g - b.g) < 0.004 && abs(a.b - b.b) < 0.004 && abs(a.a - b.a) < 0.004
}

/// The carets: filled rects one point wide and a line tall.
@MainActor private func carets(_ w: TestWindow) -> [Rgba] {
    w.allRects.filter { $0.bounds.size.width == 1 && $0.bounds.size.height > 10 && $0.background.a > 0 }.map(rgba)
}

private func accent(_ tint: Tint, _ scheme: ColorScheme) -> Rgba {
    tint == .none ? (scheme == .dark ? Theme.dark : Theme.light).accent.toRgba()
        : Rgba(r: 0xBD / 255.0, g: 0x93 / 255.0, b: 0xF9 / 255.0, a: 1)
}

private func selection(_ tint: Tint, _ scheme: ColorScheme) -> Rgba {
    var c = accent(tint, scheme)
    guard scheme == .dark else { c.a = 0.3; return c }
    return Rgba(r: darkBase + (c.r - darkBase) * 0.3, g: darkBase + (c.g - darkBase) * 0.3,
                b: darkBase + (c.b - darkBase) * 0.3, a: 1)
}

@MainActor private func has(_ w: TestWindow, _ color: Rgba) -> Bool { w.allRects.contains { matches(rgba($0), color) } }

@MainActor private func selectAll(_ w: TestWindow) {
    #if canImport(Darwin)
    w.typeKey(.init("a"), modifierFlags: .command)
    #else
    w.typeKey(.init("a"), modifierFlags: .control)
    #endif
}

@Test @MainActor func theCaretIsTheTintElseTheAccentAndNeverTheTextColour() throws {
    for kind in Kind.allCases {
        for tint in Tint.allCases {
            for scheme in [ColorScheme.light, .dark] {
                let found = carets(try focused(kind, tint, scheme: scheme))
                #expect(found.count == 1 && matches(found[0], accent(tint, scheme)), "\(kind) \(tint) \(scheme): \(found)")
            }
        }
    }
}

@Test @MainActor func aSelectionIsTheTintMixedAsSwiftUIsInLightAndDark() throws {
    for kind in Kind.allCases {
        for tint in Tint.allCases {
            for scheme in [ColorScheme.light, .dark] {
                let w = try focused(kind, tint, scheme: scheme)
                #expect(!has(w, selection(tint, scheme)), "\(kind) \(tint) \(scheme): nothing selected yet")
                selectAll(w)
                #expect(has(w, selection(tint, scheme)), "\(kind) \(tint) \(scheme): \(w.allRects.map(rgba))")
                #expect(carets(w).isEmpty, "\(kind) \(tint) \(scheme)")
            }
        }
    }
}

@Test @MainActor func aWindowThatIsNotKeyDrawsNoCaretAndANeutralSelection() throws {
    for kind in Kind.allCases {
        for scheme in [ColorScheme.light, .dark] {
            let w = try focused(kind, .tint, scheme: scheme)
            let separator = (scheme == .dark ? Theme.dark : Theme.light).separator.toRgba()
            let neutralBefore = w.allRects.filter { matches(rgba($0), separator) }.count
            w.setControlActiveState(.inactive)
            #expect(carets(w).isEmpty, "\(kind) \(scheme): \(carets(w))")
            w.setControlActiveState(.key)
            #expect(carets(w).count == 1, "\(kind) \(scheme): the caret comes back")
            selectAll(w)
            w.setControlActiveState(.active)
            #expect(!has(w, selection(.tint, scheme)), "\(kind) \(scheme): the tint is left out")
            #expect(w.allRects.filter { matches(rgba($0), separator) }.count > neutralBefore, "\(kind) \(scheme)")
        }
    }
}

@Test @MainActor func aFocusedFieldDrawsNoFrameAtRestKeyOrNot() throws {
    for kind in Kind.allCases {
        for state in [ControlActiveState.key, .inactive] {
            let w = try focused(kind, .tint)
            w.setControlActiveState(state)
            w.advanceFrames(2)
            let drawn = w.framesDrawn
            w.advanceFrames(120)
            #expect(w.framesDrawn == drawn, "\(kind) \(state): \(w.framesDrawn - drawn) frames at rest")
        }
    }
}
