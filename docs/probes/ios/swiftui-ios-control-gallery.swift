// SwiftUI gallery: SwiftUI's own iOS controls on pages, to put beside MetalUI's (iOS stage 3, 2026-12-17). It prints
// nothing: the numbers are in the `swiftui-ios-*.swift` probes, this is for the eye.
//
//   docs/probes/ios/screenshot-probe.sh docs/probes/ios/swiftui-ios-control-gallery.swift "iPad (A16)" <out dir> controls states
//
// Pages: controls, states (tint, disabled, border shapes, sizes), lists (no split view), side (a NavigationSplitView
// sidebar), pop (a popover above its anchor), menu (a UIMenu opened by `performPrimaryAction`). `GALLERY_DARK=1` before the
// command draws them dark.
//
// READ FROM THE PAGES, 2026-12-17, iPad (A16), iOS 27.2 and 27.3, to within a point: an automatic disclosure group's
// chevron is black and centred 6 points from the trailing edge, its label in the accent colour; a sidebar row's chevron is
// centred 22 points from its cell's trailing edge and the selected row is an accent capsule with a white label; a bordered
// button is a capsule, `.roundedRectangle` about 6 in radius; a tinted bordered button is filled with the tint at about
// 0.18; a disabled switch or slider is drawn at half strength and a disabled stepper is not dimmed; a menu's destructive
// item is red; a slider's thumb is white with a soft shadow.
import SwiftUI
import UIKit
struct Node: Identifiable, Hashable { var id: String; var children: [Node]? }
let tree = [Node(id: "Projects", children: [Node(id: "Foil", children: [Node(id: "Notes", children: nil)]), Node(id: "Alloy", children: nil)]), Node(id: "Daily", children: nil), Node(id: "Recipes", children: nil)]
struct Controls: View {
    @State var on = true; @State var m = 1; @State var v = 0.4
    var body: some View {
        VStack(spacing: 14) {
            Toggle("Toggle on", isOn: $on); Toggle("Toggle off", isOn: .constant(false)); Toggle("Disabled", isOn: .constant(true)).disabled(true)
            HStack { Toggle("Aa", isOn: .constant(true)).toggleStyle(.button); Toggle("Aa", isOn: .constant(false)).toggleStyle(.button) }
            HStack { Button("Automatic") {}; Button("Bordered") {}.buttonStyle(.bordered); Button("Prominent") {}.buttonStyle(.borderedProminent); Button("Plain") {}.buttonStyle(.plain); Button("Delete", role: .destructive) {}; Button("Delete", role: .destructive) {}.buttonStyle(.bordered) ; Button("Off") {}.buttonStyle(.bordered).disabled(true); Button("Off") {}.disabled(true)}
            HStack { Button("Mini") {}.buttonStyle(.bordered).controlSize(.mini); Button("Small") {}.buttonStyle(.bordered).controlSize(.small); Button("Large") {}.buttonStyle(.bordered).controlSize(.large); Button { } label: { Image(systemName: "chevron.left") }.buttonStyle(.bordered); Button { } label: { Image(systemName: "chevron.left") } }
            Picker("Mode", selection: $m) { Text("One").tag(1); Text("Two").tag(2); Text("Three").tag(3) }.pickerStyle(.segmented)
            Picker("Mode", selection: $m) { Text("One").tag(1); Text("Two").tag(2) }
            Slider(value: $v); Stepper("Stepper", value: .constant(5), in: 0...5)
            TextField("Plain", text: .constant("Automatic field")); TextField("R", text: .constant("Rounded border")).textFieldStyle(.roundedBorder); TextField("Placeholder", text: .constant("")).textFieldStyle(.roundedBorder)
            SecureField("Secure", text: .constant("abc")).textFieldStyle(.roundedBorder)
            DisclosureGroup("Group open", isExpanded: .constant(true)) { Text("Child") }; DisclosureGroup("Group closed", isExpanded: .constant(false)) { Text("Child") }
            ColorPicker("Colour", selection: .constant(.orange)); Menu("Menu") { Button("A") {} }; Divider(); Label("Label", systemImage: "folder")
        }.padding(24).frame(maxHeight: .infinity, alignment: .top)
    }
}
struct Lists: View {
    @State var sel: String? = "Daily"
    var body: some View { HStack(spacing: 0) {
        List(tree, children: \.children, selection: $sel) { Text($0.id) }.listStyle(.sidebar).frame(width: 270)
        List(selection: $sel) { ForEach(tree) { Text($0.id) }; DisclosureGroup("Group", isExpanded: .constant(true)) { Text("Child").tag("c") } }.frame(width: 275)
        List(selection: $sel) { ForEach(tree) { Text($0.id) } }.listStyle(.plain)
    } }
}
struct Pop: View {
    @State var show = false; @State var s2 = false
    var body: some View { VStack(spacing: 300) { Button("Anchor") {}.popover(isPresented: $show) { VStack(alignment: .leading) { Text("Popover title").font(.headline); Text("Body of the popover") }.padding() }
        Text("below") }.onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { show = true } } }
}
final class MenuVC: UIViewController {
    override func viewDidAppear(_ a: Bool) {
        let b = UIButton(frame: CGRect(x: 200, y: 300, width: 80, height: 34)); b.alpha = 0.02; b.backgroundColor = .red
        b.menu = UIMenu(children: [UIAction(title: "New Page", image: UIImage(systemName: "doc.badge.plus")) { _ in print("chose") }, UIAction(title: "On", state: .on) { _ in }, UIMenu(title: "Turn into", children: [UIAction(title: "Heading") { _ in }]), UIMenu(options: .displayInline, children: [UIAction(title: "Delete", attributes: .destructive) { _ in }])])
        b.showsMenuAsPrimaryAction = true; view.addSubview(b)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { b.performPrimaryAction() }
    }
}
struct MenuPage: UIViewControllerRepresentable { func makeUIViewController(context: Context) -> MenuVC { MenuVC() }; func updateUIViewController(_ v: MenuVC, context: Context) {} }
struct Side: View { var body: some View { NavigationSplitView(columnVisibility: .constant(.all)) {
    List(selection: .constant("c" as String?)) { Section("Favourites") { Label("A", systemImage: "doc").tag("a") }; DisclosureGroup("Group", isExpanded: .constant(true)) { Text("Child selected").tag("c"); DisclosureGroup("Deep", isExpanded: .constant(false)) { Text("GrandChild") } }; ForEach(tree) { Text($0.id) } } } detail: { Color.white }.navigationSplitViewStyle(.balanced) } }
struct Dis: View { var body: some View { VStack(spacing: 30) { ForEach([ControlSize.regular, .large], id: \.self) { c in HStack(spacing: 20) { Button("Bordered") {}.buttonStyle(.bordered); Button("Prominent") {}.buttonStyle(.borderedProminent); Button("Rect") {}.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle); Button("R12") {}.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 12)); Button("Tint") {}.buttonStyle(.bordered).tint(.purple); Button("Tint") {}.buttonStyle(.borderedProminent).tint(.purple) }.controlSize(c) }
    Toggle("t", isOn: .constant(true)).tint(.purple); Toggle("Off", isOn: .constant(false)).disabled(true); Slider(value: .constant(0.5)).tint(.purple) ; Slider(value: .constant(0.5)).disabled(true); Stepper("off", value: .constant(1)).disabled(true); Picker("", selection: .constant(1)) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.segmented).disabled(true); HStack { Menu { Button("A") {} } label: { Text("Bordered menu") }.buttonStyle(.bordered); Menu { Button("A") {} } label: { Image(systemName: "ellipsis") } }
    TextField("x", text: .constant("disabled")).textFieldStyle(.roundedBorder).disabled(true) }.padding(40) } }
@main struct G: App { var body: some Scene { WindowGroup { page.preferredColorScheme(ProcessInfo.processInfo.environment["DARK"] == nil ? .light : .dark) } }
    @ViewBuilder var page: some View { switch ProcessInfo.processInfo.environment["PAGE"] { case "lists": Lists(); case "side": Side(); case "states": Dis(); case "pop": Pop(); case "menu": MenuPage(); default: Controls() } }
}
