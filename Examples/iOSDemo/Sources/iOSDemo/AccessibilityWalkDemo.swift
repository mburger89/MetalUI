#if os(iOS)
import MetalUI

// The demo app's VoiceOver walk (iOS stage 4, plan Task 6): the controls a VoiceOver user reaches, the three presentations that move
// the cursor (a menu, an alert and a sheet) and a field, in one column. Run it with `METALUI_DEMO=a11y`; the harness in
// `docs/probes/ios/voiceover` walks it. Nothing else uses it.

@MainActor
func accessibilityWalkContent() -> some Element {
    Column { AccessibilityWalk() }.alignItems(.stretch)
}

struct AccessibilityWalk: Component {
    @State var sheet = false
    @State var alert = false
    @State var status = "idle"
    @State var wifi = true
    @State var level = 0.4
    @State var quantity = 2
    @State var name = ""

    var content: some ElementGroup {
        Column(gap: Pixels(12)) {
            Text("VoiceOver walk").font(size: 22)
            Text("status \(status)")
            Row(gap: Pixels(12)) {
                Button("Open sheet") { sheet = true }
                    .sheet(isPresented: $sheet) { WalkSheet(status: $status) }
                Menu("Actions") {
                    Button("Copy") { status = "Copy" }
                    Button("Rename") { status = "Rename" }
                }
            }
            Button("Delete…") { alert = true }
                .alert("Delete the file?", isPresented: $alert) {
                    Button("Delete", role: .destructive) { status = "Deleted" }
                    Button("Cancel", role: .cancel) { status = "Kept" }
                } message: {
                    Text("This cannot be undone.")
                }
            Toggle("Wi-Fi", isOn: $wifi)
            Slider(value: $level, in: 0...1, step: 0.1).frame(width: Pixels(220))
            Stepper("Quantity \(quantity)", value: $quantity, in: 0...10)
            TextField("Name", text: $name)
        }
        .alignItems(.flexStart)
        .padding(Pixels(24))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.surface)
    }
}

/// The sheet: a title, a field and a button that closes it.
struct WalkSheet: Component {
    let status: Binding<String>
    @Environment(\.dismiss) var dismiss

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(8)) {
            Text("A sheet")
            TextField("Type here", text: Binding(get: { "" }, set: { _ in }))
            Button("Close sheet") { status.wrappedValue = "Sheet closed"; dismiss() }
        }
        .padding(Pixels(16))
    }
}
#endif
