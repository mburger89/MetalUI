import MetalUI

/// The touch controls demo (stage 3 of iOS, `UC-A`..`UC-L`, record 520), reached with `METALUI_TOUCH_CONTROLS_DEMO=1` (`swift run
/// MetalUIDemo`, and `Examples/iOSDemo` on a device or the simulator): the same controls in the same order as the `controls` page
/// of the SwiftUI gallery (`docs/probes/ios/swiftui-ios-control-gallery.swift`), written in the SwiftUI vocabulary, so a screenshot
/// of it beside the gallery's shows what the touch look still gets wrong. On iOS and iPadOS the controls take SwiftUI's iOS look;
/// on a desktop window they are the desktop's (`touchStylesNeverReachADesktopWindow`).
///
/// **The human looks** (`docs/verification/human-checks.md` group `IOS3`): every control beside SwiftUI's, light and dark, at the
/// largest accessibility text size. Nothing here is in the default demo, so the offscreen images do not move. The page is two
/// `Component`s of its own, so its trees are not held by one frame (the Windows stack rule, `HP-O`).
@MainActor
public func touchControlsDemoContent() -> some Element {
    Column(gap: Pixels(0)) { TouchControlsPage() }
        .alignItems(.stretch)
        .background(.surface)
}

/// The page's state, one `@State` for each control that has one.
struct TouchControlsPage: Component {
    @State var on = true
    @State var mode = 1
    @State var level = 0.4
    @State var tint = Color.orange

    var content: some ElementGroup {
        VStack(spacing: Pixels(14)) {
            TouchControlsTop(on: $on)
            TouchControlsBottom(mode: $mode, level: $level, tint: $tint)
        }
        .padding(Pixels(24))
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The toggles and the buttons: the first three rows of the gallery's page.
struct TouchControlsTop: Component {
    let on: Binding<Bool>

    var content: some ElementGroup {
        VStack(spacing: Pixels(14)) {
            Toggle("Toggle on", isOn: on)
            Toggle("Toggle off", isOn: .constant(false))
            Toggle("Disabled", isOn: .constant(true)).disabled(true)
            HStack {
                Toggle("Aa", isOn: .constant(true)).toggleStyle(.button)
                Toggle("Aa", isOn: .constant(false)).toggleStyle(.button)
            }
            TouchControlsButtons()
            TouchControlsSizes()
        }
    }
}

/// `Button` in every look: automatic, bordered, prominent, plain, destructive, disabled.
struct TouchControlsButtons: Component {
    var content: some ElementGroup {
        HStack {
            Button("Automatic") {}
            Button("Bordered") {}.buttonStyle(.bordered)
            Button("Prominent") {}.buttonStyle(.borderedProminent)
            Button("Plain") {}.buttonStyle(.plain)
            Button("Delete", role: .destructive) {}
            Button("Delete", role: .destructive) {}.buttonStyle(.bordered)
            Button("Off") {}.buttonStyle(.bordered).disabled(true)
            Button("Off") {}.disabled(true)
        }
    }
}

/// `Button` at every control size, and the symbol buttons.
struct TouchControlsSizes: Component {
    var content: some ElementGroup {
        HStack {
            Button("Mini") {}.buttonStyle(.bordered).controlSize(.mini)
            Button("Small") {}.buttonStyle(.bordered).controlSize(.small)
            Button("Large") {}.buttonStyle(.bordered).controlSize(.large)
            Button { } label: { Image(systemName: "chevron.left") }.buttonStyle(.bordered)
            Button { } label: { Image(systemName: "chevron.left") }
        }
    }
}

/// The pickers, slider, stepper, fields, disclosure groups, colour well, menu, divider and label: the rest of the page.
struct TouchControlsBottom: Component {
    let mode: Binding<Int>
    let level: Binding<Double>
    let tint: Binding<Color>

    var content: some ElementGroup {
        VStack(spacing: Pixels(14)) {
            Picker("Mode", selection: mode) {
                Text("One").tag(1)
                Text("Two").tag(2)
                Text("Three").tag(3)
            }
            .pickerStyle(.segmented)
            Picker("Mode", selection: mode) {
                Text("One").tag(1)
                Text("Two").tag(2)
            }
            Slider(value: level)
            Stepper("Stepper", value: .constant(5), in: 0...5)
            TouchControlsFields()
            DisclosureGroup("Group open", isExpanded: .constant(true)) { Text("Child") }
            DisclosureGroup("Group closed", isExpanded: .constant(false)) { Text("Child") }
            ColorPicker("Colour", selection: tint)
            Menu("Menu") { Button("A") {} }
            Divider()
            Label("Label", systemImage: "folder")
        }
    }
}

/// The text fields: automatic, rounded border, its placeholder and a secure field.
struct TouchControlsFields: Component {
    var content: some ElementGroup {
        VStack(spacing: Pixels(14)) {
            TextField("Plain", text: .constant("Automatic field"))
            TextField("R", text: .constant("Rounded border")).textFieldStyle(.roundedBorder)
            TextField("Placeholder", text: .constant("")).textFieldStyle(.roundedBorder)
            SecureField("Secure", text: .constant("abc")).textFieldStyle(.roundedBorder)
        }
    }
}
