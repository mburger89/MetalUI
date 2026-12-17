// App of probe IOS-P10: a column of SwiftUI text fields, each with one trait modifier (and the defaults), and a walk of the
// view tree that prints the UITextInputTraits of the UITextField or UITextView behind each, first unfocused, then
// focused one at a time. Lines: `P10 <label> <unfocused|focused> k=v ...`. The app ends with `P10 done`.
import SwiftUI
import UIKit

@main struct P10App: App { var body: some Scene { WindowGroup { P10View() } } }

struct Case: Identifiable { let id: Int; let label: String; let view: AnyView }

struct P10View: View {
    @State var texts = (0..<64).map { "t\($0)" }
    @FocusState var focus: Int?
    var cases: [Case] {
        var out: [Case] = []
        func add(_ label: String, _ v: AnyView) { out.append(Case(id: out.count, label: label, view: v)) }
        func tf(_ i: Int) -> TextField<Text> { TextField(tag(i), text: $texts[i]) }
        func tag(_ i: Int) -> String { "t\(i)" }
        // Each field's placeholder (or initial text for a text view) is "t<id>".
        let n = { out.count }
        add("TextField default", AnyView(tf(n()).focused($focus, equals: n())))
        for (name, kt) in [("default", UIKeyboardType.default), ("asciiCapable", .asciiCapable), ("numbersAndPunctuation", .numbersAndPunctuation), ("URL", .URL), ("numberPad", .numberPad), ("phonePad", .phonePad), ("namePhonePad", .namePhonePad), ("emailAddress", .emailAddress), ("decimalPad", .decimalPad), ("twitter", .twitter), ("webSearch", .webSearch), ("asciiCapableNumberPad", .asciiCapableNumberPad)] {
            let i = n()
                        add("keyboardType(.\(name))", AnyView(tf(i).keyboardType(kt).focused($focus, equals: i)))
        }
        for (name, l) in [("done", SubmitLabel.done), ("go", .go), ("send", .send), ("join", .join), ("route", .route), ("search", .search), ("return", .return), ("next", .next), ("continue", .continue)] {
            let i = n(); add("submitLabel(.\(name))", AnyView(tf(i).submitLabel(l).focused($focus, equals: i)))
        }
        for (name, c) in [("never", TextInputAutocapitalization.never), ("words", .words), ("sentences", .sentences), ("characters", .characters)] {
            let i = n(); add("textInputAutocapitalization(.\(name))", AnyView(tf(i).textInputAutocapitalization(c).focused($focus, equals: i)))
        }
        do { let i = n(); add("autocorrectionDisabled(true)", AnyView(tf(i).autocorrectionDisabled(true).focused($focus, equals: i))) }
        do { let i = n(); add("autocorrectionDisabled(false)", AnyView(tf(i).autocorrectionDisabled(false).focused($focus, equals: i))) }
        do { let i = n(); add("SecureField", AnyView(SecureField(tag(i), text: $texts[i]).focused($focus, equals: i))) }
        do { let i = n(); add("SecureField autocapitalization(.words) autocorrectionDisabled(false)", AnyView(SecureField(tag(i), text: $texts[i]).textInputAutocapitalization(.words).autocorrectionDisabled(false).focused($focus, equals: i))) }
        do { let i = n(); add("TextEditor default", AnyView(TextEditor(text: $texts[i]).frame(height: 40).focused($focus, equals: i))) }
        do { let i = n(); add("TextEditor autocorrectionDisabled(true) autocapitalization(.never) keyboardType(.URL)", AnyView(TextEditor(text: $texts[i]).autocorrectionDisabled(true).textInputAutocapitalization(.never).keyboardType(.URL).frame(height: 40).focused($focus, equals: i))) }
        do { let i = n(); add("TextField axis vertical default", AnyView(TextField("", text: $texts[i], axis: .vertical).focused($focus, equals: i))) }
        do { let i = n(); add("TextField axis vertical submitLabel(.done) keyboardType(.emailAddress)", AnyView(TextField("", text: $texts[i], axis: .vertical).submitLabel(.done).keyboardType(.emailAddress).focused($focus, equals: i))) }
        do { let i = n(); add("TextField with .textContentType(.emailAddress)", AnyView(tf(i).textContentType(.emailAddress).focused($focus, equals: i))) }
        do { let i = n(); add("TextField with .textContentType(.password)", AnyView(tf(i).textContentType(.password).focused($focus, equals: i))) }
        return out
    }
    var body: some View {
        let cs = cases
        ScrollView { VStack(spacing: 6) { ForEach(cs) { c in c.view } }.padding() }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { walk(cs) }
            }
    }

    func traits(_ v: UITextInputTraits & UIView) -> String {
        func name<T: RawRepresentable>(_ x: T?, _ names: [T.RawValue: String]) -> String where T.RawValue: Hashable { x.flatMap { names[$0.rawValue] } ?? "?" }
        var s: [String] = []
        s.append("kind=\(v is UITextField ? "UITextField" : "UITextView")")
        s.append("keyboardType=\(name(v.keyboardType, [0: "default", 1: "asciiCapable", 2: "numbersAndPunctuation", 3: "URL", 4: "numberPad", 5: "phonePad", 6: "namePhonePad", 7: "emailAddress", 8: "decimalPad", 9: "twitter", 10: "webSearch", 11: "asciiCapableNumberPad"]))")
        s.append("returnKeyType=\(name(v.returnKeyType, [0: "default", 1: "go", 2: "google", 3: "join", 4: "next", 5: "route", 6: "search", 7: "send", 8: "yahoo", 9: "done", 10: "emergencyCall", 11: "continue"]))")
        s.append("autocapitalizationType=\(name(v.autocapitalizationType, [0: "none", 1: "words", 2: "sentences", 3: "allCharacters"]))")
        let t3 = [0: "default", 1: "no", 2: "yes"]
        s.append("autocorrectionType=\(name(v.autocorrectionType, t3))")
        s.append("spellCheckingType=\(name(v.spellCheckingType, t3))")
        s.append("smartQuotesType=\(name(v.smartQuotesType, t3))")
        s.append("smartDashesType=\(name(v.smartDashesType, t3))")
        s.append("smartInsertDeleteType=\(name(v.smartInsertDeleteType, t3))")
        s.append("isSecureTextEntry=\(v.isSecureTextEntry ?? false)")
        s.append("enablesReturnKeyAutomatically=\(v.enablesReturnKeyAutomatically ?? false)")
        s.append("keyboardAppearance=\(name(v.keyboardAppearance, [0: "default", 1: "dark", 2: "light"]))")
        s.append("textContentType=\(v.textContentType.map { $0.rawValue } ?? "nil")")
        s.append("inlinePredictionType=\(name(v.inlinePredictionType, t3))")
        return s.joined(separator: " ")
    }

    func fields() -> [(String, UIView)] {
        var out: [(String, UIView)] = []
        for v in ProbeWindow.window?.probeDescendants() ?? [] {
            if let f = v as? UITextField { out.append((f.placeholder ?? "?", f)) }
            else if let t = v as? UITextView, t.isEditable { out.append((t.text ?? "?", t)) }
        }
        return out
    }

    func dump(_ cs: [Case], _ state: String) {
        let fs = fields()
        for c in cs {
            let key = "t\(c.id)"
            guard let v = fs.first(where: { $0.0 == key })?.1 else { ProbeLog.write("P10 \(c.label) \(state) NOT-FOUND key=\(key)"); continue }
            ProbeLog.write("P10 \(c.label) \(state) \(traits(v as! (UITextInputTraits & UIView)))")
        }
    }

    func walk(_ cs: [Case]) {
        dump(cs, "unfocused")
        var i = 0
        func next() {
            if i >= cs.count { ProbeLog.write("P10 done"); return }
            focus = cs[i].id
            let c = cs[i]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                let fs = fields()
                if let v = fs.first(where: { $0.0 == "t\(c.id)" })?.1 {
                    ProbeLog.write("P10 \(c.label) focused \(traits(v as! (UITextInputTraits & UIView))) isFirstResponder=\(v.isFirstResponder)")
                }
                i += 1; next()
            }
        }
        next()
    }
}

