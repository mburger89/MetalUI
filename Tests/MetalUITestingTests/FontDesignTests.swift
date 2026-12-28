#if canImport(CoreText)
import Foundation
import MetalUI
import MetalUIText
import MetalUITesting
import Observation
import Testing

// `.monospaced()` in the text fields and `.fontDesign(_:)` (`TM-I`, record 538; probe
// `docs/probes/swiftui-textfield-monospaced.swift`, arm ids cited), through the public surface: a field's face is read
// as the width it asks for when offered none, an editor's as the height its wrapped text takes. CoreText, whose
// system font has all four designs (the harness's Noto Sans system registers none).

@MainActor private func designWindow<Root: Element>(size: Size<Pixels>,
                                                    _ content: @escaping @MainActor () -> Root) throws -> TestWindow {
    try TestWindow(size: size, textSystem: { CoreTextTextSystem() }, content: content)
}

/// Forty narrow letters: about twice as wide in a monospaced face as in the system face.
private let narrow = String(repeating: "i", count: 40)

@MainActor private func width(_ make: @escaping @MainActor () -> some ElementGroup) throws -> Float {
    let window = try designWindow(size: sz(900, 200)) { VStack(alignment: .leading) { make().fixedSize(horizontal: true, vertical: false) } }
    return try window.frame(ofID: "t").size.width.value
}

@MainActor private func field() -> TextField { TextField("", text: .constant(narrow)) }

private let mono = Font.system(size: 13, design: .monospaced)
private let serif = Font.system(size: 13, design: .serif)

/// The reference widths every arm below is read against; the faces must differ for an arm to mean anything.
@MainActor private func references() throws -> (plain: Float, mono: Float, serif: Float, custom: Float) {
    let plain = try width { field().id("t") }
    let monospaced = try width { field().font(mono).id("t") }
    let serifed = try width { field().font(serif).id("t") }
    let custom = try width { field().font(.custom("Helvetica", size: 13)).id("t") }
    try #require(Set([plain, monospaced, serifed, custom]).count == 4,
                 "\(plain) \(monospaced) \(serifed) \(custom)")
    return (plain, monospaced, serifed, custom)
}

/// Probe `D`, `G`, `I`, `N1`, `P1`. **Mutation:** `TextField.resolvedFont` not reading the view-level `monospaced`.
@Test @MainActor func monospacedReachesAFieldAndASecureField() throws {
    let r = try references()
    #expect(try width { field().id("t").monospaced() } == r.mono)
    #expect(try width { VStack { field().id("t") }.monospaced() } == r.mono)
    #expect(try width { field().font(.system(size: 13)).id("t").monospaced() } == r.mono)
    #expect(try width { field().id("t").monospaced(false) } == r.plain)
    // J1: a font's own design stays under `monospaced(false)`; J2: the nearest writer wins.
    #expect(try width { field().font(mono).id("t").monospaced(false) } == r.mono)
    #expect(try width { VStack { field().id("t").monospaced(false) }.monospaced() } == r.plain)
    // A secure field draws bullets; compare against itself under the font.
    let secure = SecureField("", text: .constant(narrow))
    let secureMono = try width { secure.font(mono).id("t") }, securePlain = try width { secure.id("t") }
    try #require(secureMono != securePlain)
    #expect(try width { secure.id("t").monospaced() } == secureMono)
    // A vertical field wraps at its width: its height is read.
    func height(_ make: @escaping @MainActor () -> some ElementGroup) throws -> Float {
        let window = try designWindow(size: sz(300, 400)) { VStack { make() }.frame(width: Pixels(150)) }
        return try window.frame(ofID: "t").size.height.value
    }
    let vertical = TextField("", text: .constant(narrow + " " + narrow), axis: .vertical)
    let tallMono = try height { vertical.font(mono).id("t") }, tallPlain = try height { vertical.id("t") }
    try #require(tallMono != tallPlain)
    #expect(try height { vertical.id("t").monospaced() } == tallMono)
}

/// Probe `O1`..`O4`. **Mutations:** `TextEditor.resolvedFont` not reading the view-level `monospaced`; the design
/// dropped from `resolveTextStyle`.
@Test @MainActor func monospacedAndFontDesignReachATextEditor() throws {
    func height(_ make: @escaping @MainActor () -> some ElementGroup) throws -> Float {
        let window = try designWindow(size: sz(300, 600)) {
            VStack { make() }.frame(width: Pixels(150))
        }
        return try window.frame(ofID: "t").size.height.value
    }
    let editor = TextEditor(text: .constant(narrow + " " + narrow + " " + narrow))
    func sized(_ e: some ElementGroup) -> some ElementGroup { e.fixedSize(horizontal: false, vertical: true) }
    let plain = try height { sized(editor).id("t") }
    let monospaced = try height { sized(editor.font(mono)).id("t") }
    try #require(plain != monospaced, "\(plain)")
    #expect(try height { sized(editor).id("t").monospaced() } == monospaced)
    #expect(try height { sized(editor).id("t").fontDesign(.monospaced) } == monospaced)
}

/// Probe `E`, `H`, `M4`, `L1`..`L3`: a design overrides the font's own, `nil` does not. **Mutations:** the font's own
/// design winning; `nil` read as `.default`.
@Test @MainActor func fontDesignOverridesTheFontsOwnDesign() throws {
    let r = try references()
    #expect(try width { field().id("t").fontDesign(.monospaced) } == r.mono)
    #expect(try width { VStack { field().id("t") }.fontDesign(.monospaced) } == r.mono)
    #expect(try width { field().font(mono).id("t").fontDesign(.serif) } == r.serif)
    #expect(try width { field().font(mono).id("t").fontDesign(.default) } == r.plain)
    #expect(try width { field().font(mono).id("t").fontDesign(nil) } == r.mono)
    // Every text reaches it, not only fields.
    let text = try width { Text(narrow).id("t") }
    let textMono = try width { Text(narrow).font(mono).id("t") }
    try #require(text != textMono)
    #expect(try width { Text(narrow).id("t").fontDesign(.monospaced) } == textMono)
    #expect(try width { ProposalText(narrow).id("t").fontDesign(.monospaced) } == textMono)
}

/// Probe `L4`..`L6`, `Q5`..`Q7`, `T5`: between `monospaced` and `fontDesign` the nearest writer wins.
/// **Mutations:** `fontDesign` leaving the outer `monospaced` in place; `monospaced` always beating a design.
@Test @MainActor func theNearestOfMonospacedAndFontDesignWins() throws {
    let r = try references()
    #expect(try width { field().id("t").monospaced().fontDesign(.serif) } == r.mono)
    #expect(try width { field().id("t").fontDesign(.serif).monospaced() } == r.serif)
    #expect(try width { field().id("t").fontDesign(.monospaced).monospaced(false) } == r.mono)
    #expect(try width { VStack { field().id("t").fontDesign(nil) }.fontDesign(.serif) } == r.plain)
    #expect(try width { VStack { field().id("t").fontDesign(nil) }.monospaced() } == r.mono)
    #expect(try width { VStack { field().id("t").monospaced(false) }.fontDesign(.monospaced) } == r.mono)
    // A `Text`'s own `monospaced()` is inner of a container's design.
    let textMono = try width { Text(narrow).font(mono).id("t") }
    #expect(try width { VStack { Text(narrow).monospaced().id("t") }.fontDesign(.serif) } == textMono)
}

/// Probe `K2`, `Q1`..`Q4`, `T4`: a design over a custom font draws the system face in that design. Divergence 274
/// (`K1`): `monospaced()` leaves a custom font alone, where SwiftUI draws Menlo.
@Test @MainActor func aDesignReplacesACustomFontAndMonospacedDoesNot() throws {
    let r = try references()
    let custom = Font.custom("Helvetica", size: 13)
    #expect(try width { field().font(custom).id("t").fontDesign(.monospaced) } == r.mono)
    #expect(try width { field().font(custom).id("t").fontDesign(.serif) } == r.serif)
    #expect(try width { field().font(custom).id("t").fontDesign(.default) } == r.plain)
    #expect(try width { field().font(custom).id("t").fontDesign(nil) } == r.custom)
    #expect(try width { field().font(custom).id("t").monospaced() } == r.custom)
    let textCustom = try width { Text(narrow).font(custom).id("t") }
    #expect(try width { Text(narrow).font(custom).monospaced().id("t") } == textCustom)
    #expect(try width { VStack { Text(narrow).id("t") }.font(custom).monospaced() } == textCustom)
}

@Observable private final class DesignModel { var design: Font.Design? }

/// A change of the design redraws a retained subtree. **Mutation:** the design left out of `TextRichFields`' equality.
@Test @MainActor func aDesignChangeRedrawsAnEquatableSubtree() throws {
    struct Panel: Component, Equatable {
        nonisolated static func == (lhs: Panel, rhs: Panel) -> Bool { true }
        var content: some ElementGroup { TextField("", text: .constant(narrow)).id("t") }
    }
    let model = DesignModel()
    let window = try designWindow(size: sz(900, 200)) {
        VStack(alignment: .leading) { Panel().equatable().fontDesign(model.design).fixedSize(horizontal: true, vertical: false) }
    }
    let plain = try window.frame(ofID: "t").size.width.value
    model.design = .monospaced
    window.tick()
    #expect(try window.frame(ofID: "t").size.width.value != plain)
}
#endif
