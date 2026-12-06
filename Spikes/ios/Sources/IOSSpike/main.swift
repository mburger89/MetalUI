import MetalUI

struct ContentView: Component {
    @State var presses = 0
    @State var name = ""

    var content: some ElementGroup {
        Text("MetalUI on iOS").font(size: 28)
        Row(gap: Pixels(12)) {
            Button("Tap me") { presses += 1 }
            Text("count: \(presses)")
        }
        TextField("Name", text: Binding(get: { name }, set: { name = $0 }))
        ScrollView {
            Column(gap: Pixels(8)) {
                ForEach(Array(0..<40), id: \.self) { i in
                    Text("Row \(i)").padding(Pixels(10)).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.surface)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor
func rootView() -> some Element {
    Column(gap: Pixels(16)) { ContentView() }
        .padding(Pixels(24))
        .frame(maxWidth: Pixels(.infinity), maxHeight: Pixels(.infinity), alignment: .topLeading)
        .background(.surface)
}

MainActor.assumeIsolated {
    let app = try! App()
    _ = try! app.openWindow(title: "Spike", size: Size(width: Pixels(390), height: Pixels(844))) { rootView() }
    app.run()
}
