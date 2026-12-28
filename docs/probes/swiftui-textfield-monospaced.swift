// SwiftUI probe: which face a `TextField`, its field editor, a `SecureField` and a
// `TextEditor` draw under each monospaced spelling (Bismuth gap 9).
//
// HOW TO RUN (ruling SA-O), from the repository root:
//
//   xcrun swiftc -parse-as-library docs/probes/swiftui-textfield-monospaced.swift -o /tmp/tfm-probe && /tmp/tfm-probe
//
// INSTRUMENT. Each arm is hosted in an `NSHostingView` inside an `NSWindow` that is
// never ordered on screen; the probe reads the AppKit view SwiftUI made (`NSTextField`
// or `NSTextView`): its font, the placeholder's font, then focuses it and reads the
// field editor's font (`window.firstResponder`). `Text` arms are compared by ideal
// width against `NSFont`'s own faces. Controls: `plain` must read `.SFNS`, `menlo` Menlo.

import AppKit
import SwiftUI

@MainActor func pump() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

func face(_ f: NSFont?) -> String { f.map { "\($0.fontName) \($0.pointSize)" } ?? "nil" }

@MainActor func find(_ v: NSView) -> NSView? {
    if v is NSTextField || v is NSTextView { return v }
    for s in v.subviews { if let r = find(s) { return r } }
    return nil
}

@MainActor func arm<V: View>(_ id: String, _ view: V) {
    let host = NSHostingView(rootView: view.frame(width: 300))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    pump(); pump()
    guard let found = find(host) else { print("\(id): no AppKit text view"); return }
    if let field = found as? NSTextField {
        var placeholder = "-"
        if let p = field.placeholderAttributedString, p.length > 0 {
            placeholder = face(p.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        }
        var typed = "-"
        if field.stringValue.count > 0 {
            let a = field.attributedStringValue
            typed = face(a.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        }
        window.makeFirstResponder(field)
        pump()
        let editor = window.firstResponder as? NSTextView
        var editorFace = "no editor"
        if let editor {
            if let s = editor.textStorage, s.length > 0 {
                editorFace = face(s.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
            } else {
                editorFace = face(editor.typingAttributes[.font] as? NSFont) + " (typing)"
            }
        }
        print("\(id): \(type(of: field) == NSSecureTextField.self ? "secure " : "")font=\(face(field.font)) value=\(typed) placeholder=\(placeholder) editor=\(editorFace)")
    } else if let tv = found as? NSTextView {
        var stored = "-"
        if let s = tv.textStorage, s.length > 0 {
            stored = face(s.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        }
        print("\(id): textview font=\(face(tv.font)) storage=\(stored)")
    }
}

@MainActor func width<V: View>(_ view: V) -> CGFloat {
    NSHostingView(rootView: view.fixedSize()).fittingSize.width
}

@main struct Probe {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let s = "iiiiWWWW"
        func f() -> TextField<Text> { TextField("hint", text: .constant(s)) }
        func e() -> TextField<Text> { TextField("hint", text: .constant("")) }
        arm("plain", f())
        arm("menlo", f().font(.custom("Menlo", size: 13)))
        arm("A system(.body,mono)", f().font(.system(.body, design: .monospaced)))
        arm("B system(size13,mono)", f().font(.system(size: 13, design: .monospaced)))
        arm("C body.monospaced()", f().font(.body.monospaced()))
        arm("D .monospaced()", f().monospaced())
        arm("E .fontDesign(mono)", f().fontDesign(.monospaced))
        arm("F container .font(mono)", VStack { f() }.font(.system(.body, design: .monospaced)))
        arm("G container .monospaced()", VStack { f() }.monospaced())
        arm("H container .fontDesign(mono)", VStack { f() }.fontDesign(.monospaced))
        arm("I .font(.title).monospaced()", f().font(.title).monospaced())
        arm("J1 font(mono).monospaced(false)", f().font(.system(.body, design: .monospaced)).monospaced(false))
        arm("J2 .monospaced(false) under .monospaced()", VStack { f().monospaced(false) }.monospaced())
        arm("K1 custom(Helvetica).monospaced()", f().font(.custom("Helvetica", size: 13)).monospaced())
        arm("K2 custom(Helvetica).fontDesign(mono)", f().font(.custom("Helvetica", size: 13)).fontDesign(.monospaced))
        arm("L1 font(mono).fontDesign(serif)", f().font(.system(.body, design: .monospaced)).fontDesign(.serif))
        arm("L2 font(mono).fontDesign(default)", f().font(.system(.body, design: .monospaced)).fontDesign(.default))
        arm("L3 font(mono).fontDesign(nil)", f().font(.system(.body, design: .monospaced)).fontDesign(nil))
        arm("L4 .monospaced().fontDesign(serif)", f().monospaced().fontDesign(.serif))
        arm("L5 .fontDesign(serif).monospaced()", f().fontDesign(.serif).monospaced())
        arm("L6 .fontDesign(mono).monospaced(false)", f().fontDesign(.monospaced).monospaced(false))
        arm("M1 empty plain", e())
        arm("M2 empty font(mono)", e().font(.system(.body, design: .monospaced)))
        arm("M3 empty .monospaced()", e().monospaced())
        arm("M4 empty .fontDesign(mono)", e().fontDesign(.monospaced))
        arm("N1 secure .monospaced()", SecureField("hint", text: .constant(s)).monospaced())
        arm("N2 secure font(mono)", SecureField("hint", text: .constant(s)).font(.system(.body, design: .monospaced)))
        arm("O1 editor plain", TextEditor(text: .constant(s)))
        arm("O2 editor .monospaced()", TextEditor(text: .constant(s)).monospaced())
        arm("O3 editor .fontDesign(mono)", TextEditor(text: .constant(s)).fontDesign(.monospaced))
        arm("O4 editor font(mono)", TextEditor(text: .constant(s)).font(.system(.body, design: .monospaced)))
        arm("P1 vertical .monospaced()", TextField("hint", text: .constant(s), axis: .vertical).monospaced())
        arm("P2 plain style .fontDesign(mono)", f().textFieldStyle(.plain).fontDesign(.monospaced))
        arm("Q1 custom(Helvetica).fontDesign(serif)", f().font(.custom("Helvetica", size: 13)).fontDesign(.serif))
        arm("Q2 custom(Helvetica).fontDesign(default)", f().font(.custom("Helvetica", size: 13)).fontDesign(.default))
        arm("Q3 custom(Helvetica).fontDesign(nil)", f().font(.custom("Helvetica", size: 13)).fontDesign(nil))
        arm("Q4 custom(Helvetica 17).bold.fontDesign(mono)", f().font(.custom("Helvetica", size: 17).weight(.bold)).fontDesign(.monospaced))
        arm("Q5 .fontDesign(nil) under .fontDesign(serif)", VStack { f().fontDesign(nil) }.fontDesign(.serif))
        arm("Q6 .fontDesign(nil) under .monospaced()", VStack { f().fontDesign(nil) }.monospaced())
        arm("Q7 .monospaced(false) under .fontDesign(mono)", VStack { f().monospaced(false) }.fontDesign(.monospaced))
        let i = String(repeating: "i", count: 40)
        let h = Font.custom("Helvetica", size: 13)
        print("T0 custom=\(width(Text(i).font(h))) menlo=\(width(Text(i).font(.custom("Menlo", size: 13)))) sysmono=\(width(Text(i).font(.system(size: 13, design: .monospaced)))) plain=\(width(Text(i))) serif=\(width(Text(i).fontDesign(.serif)))")
        print("T1 Text custom .monospaced() (Text-level)=\(width(Text(i).font(h).monospaced()))")
        print("T2 Text custom under view .monospaced()=\(width(VStack { Text(i).font(h) }.monospaced()))")
        print("T3 container .font(custom).monospaced()=\(width(VStack { Text(i) }.font(h).monospaced()))")
        print("T4 custom.fontDesign(serif)=\(width(Text(i).font(h).fontDesign(.serif))) .fontDesign(default)=\(width(Text(i).font(h).fontDesign(.default)))")
        print("T5 Text.monospaced() under .fontDesign(serif)=\(width(VStack { Text(i).monospaced() }.fontDesign(.serif)))")
        print("Text widths: plain=\(width(Text(s))) font(mono)=\(width(Text(s).font(.system(.body, design: .monospaced)))) .monospaced()=\(width(Text(s).monospaced())) .fontDesign(mono)=\(width(Text(s).fontDesign(.monospaced)))")
        print("Text widths: fontDesign(serif)=\(width(Text(s).fontDesign(.serif))) font(mono).fontDesign(serif)=\(width(Text(s).font(.system(.body, design: .monospaced)).fontDesign(.serif))) custom=\(width(Text(s).font(.custom("Helvetica", size: 13)))) custom.fontDesign(mono)=\(width(Text(s).font(.custom("Helvetica", size: 13)).fontDesign(.monospaced)))")
    }
}

// RECORDED OUTPUT (2026-12-28, macOS 27.3, two identical runs; the runner is never ordered on screen).
//     plain: font=.SFNS-Regular 13.0 value=.SFNS-Regular 13.0 placeholder=- editor=.SFNS-Regular 13.0
//     menlo: font=Menlo-Regular 13.0 value=Menlo-Regular 13.0 placeholder=- editor=Menlo-Regular 13.0
//     A system(.body,mono): font=.SFNSMono-Regular 13.0 value=.SFNSMono-Regular 13.0 placeholder=- editor=.SFNSMono-Regular 13.0
//     B system(size13,mono): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     C body.monospaced(): font=.SFNSMono-Regular 13.0 value=.SFNSMono-Regular 13.0 placeholder=- editor=.SFNSMono-Regular 13.0
//     D .monospaced(): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     E .fontDesign(mono): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     F container .font(mono): font=.SFNSMono-Regular 13.0 value=.SFNSMono-Regular 13.0 placeholder=- editor=.SFNSMono-Regular 13.0
//     G container .monospaced(): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     H container .fontDesign(mono): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     I .font(.title).monospaced(): font=.SFNSMono-Regular 22.0 value=.SFNSMono-Regular 22.0 placeholder=- editor=.SFNSMono-Regular 22.0
//     J1 font(mono).monospaced(false): font=.SFNSMono-Regular 13.0 value=.SFNSMono-Regular 13.0 placeholder=- editor=.SFNSMono-Regular 13.0
//     J2 .monospaced(false) under .monospaced(): font=.SFNS-Regular 13.0 value=.SFNS-Regular 13.0 placeholder=- editor=.SFNS-Regular 13.0
//     K1 custom(Helvetica).monospaced(): font=Menlo-Regular 13.0 value=Menlo-Regular 13.0 placeholder=- editor=Menlo-Regular 13.0
//     K2 custom(Helvetica).fontDesign(mono): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     L1 font(mono).fontDesign(serif): font=.NewYork-Regular 13.0 value=.NewYork-Regular 13.0 placeholder=- editor=.NewYork-Regular 13.0
//     L2 font(mono).fontDesign(default): font=.SFNS-Regular 13.0 value=.SFNS-Regular 13.0 placeholder=- editor=.SFNS-Regular 13.0
//     L3 font(mono).fontDesign(nil): font=.SFNSMono-Regular 13.0 value=.SFNSMono-Regular 13.0 placeholder=- editor=.SFNSMono-Regular 13.0
//     L4 .monospaced().fontDesign(serif): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     L5 .fontDesign(serif).monospaced(): font=.NewYork-Regular 13.0 value=.NewYork-Regular 13.0 placeholder=- editor=.NewYork-Regular 13.0
//     L6 .fontDesign(mono).monospaced(false): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     M1 empty plain: font=.SFNS-Regular 13.0 value=- placeholder=- editor=.SFNS-Regular 13.0 (typing)
//     M2 empty font(mono): font=.SFNSMono-Regular 13.0 value=- placeholder=- editor=.SFNSMono-Regular 13.0 (typing)
//     M3 empty .monospaced(): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=- placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0 (typing)
//     M4 empty .fontDesign(mono): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=- placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0 (typing)
//     N1 secure .monospaced(): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     N2 secure font(mono): font=.SFNSMono-Regular 13.0 value=.SFNSMono-Regular 13.0 placeholder=- editor=.SFNSMono-Regular 13.0
//     O1 editor plain: textview font=Helvetica 12.0 storage=Helvetica 12.0
//     O2 editor .monospaced(): textview font=Menlo-Regular 12.0 storage=Menlo-Regular 12.0
//     O3 editor .fontDesign(mono): textview font=.AppleSystemUIFontMonospaced-Regular 12.0 storage=.AppleSystemUIFontMonospaced-Regular 12.0
//     O4 editor font(mono): textview font=.SFNSMono-Regular 13.0 storage=.SFNSMono-Regular 13.0
//     P1 vertical .monospaced(): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     P2 plain style .fontDesign(mono): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     Q1 custom(Helvetica).fontDesign(serif): font=.NewYork-Regular 13.0 value=.NewYork-Regular 13.0 placeholder=- editor=.NewYork-Regular 13.0
//     Q2 custom(Helvetica).fontDesign(default): font=.SFNS-Regular 13.0 value=.SFNS-Regular 13.0 placeholder=- editor=.SFNS-Regular 13.0
//     Q3 custom(Helvetica).fontDesign(nil): font=Helvetica 13.0 value=Helvetica 13.0 placeholder=- editor=Helvetica 13.0
//     Q4 custom(Helvetica 17).bold.fontDesign(mono): font=.AppleSystemUIFontMonospaced-Bold 17.0 value=.AppleSystemUIFontMonospaced-Bold 17.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Bold 17.0
//     Q5 .fontDesign(nil) under .fontDesign(serif): font=.SFNS-Regular 13.0 value=.SFNS-Regular 13.0 placeholder=- editor=.SFNS-Regular 13.0
//     Q6 .fontDesign(nil) under .monospaced(): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     Q7 .monospaced(false) under .fontDesign(mono): font=.AppleSystemUIFontMonospaced-Regular 13.0 value=.AppleSystemUIFontMonospaced-Regular 13.0 placeholder=- editor=.AppleSystemUIFontMonospaced-Regular 13.0
//     T0 custom=116.0 menlo=314.0 sysmono=322.0 plain=126.0 serif=157.0
//     T1 Text custom .monospaced() (Text-level)=314.0
//     T2 Text custom under view .monospaced()=314.0
//     T3 container .font(custom).monospaced()=314.0
//     T4 custom.fontDesign(serif)=157.0 .fontDesign(default)=126.0
//     T5 Text.monospaced() under .fontDesign(serif)=322.0
//     Text widths: plain=63.0 font(mono)=65.0 .monospaced()=65.0 .fontDesign(mono)=65.0
//     Text widths: fontDesign(serif)=71.0 font(mono).fontDesign(serif)=71.0 custom=61.0 custom.fontDesign(mono)=65.0
