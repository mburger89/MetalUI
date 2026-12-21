// The native views page (iOS stage 5, task L8): `UIViewRepresentable` hosting a `WKWebView` (an inline page, no network), an
// `MKMapView`, a `UITextField` and a `UISwitch` inside a MetalUI `ScrollView`, with Popover, Sheet and Alert buttons over the web
// view. Selected by `METALUI_DEMO=native` (or `METALUI_NATIVE_VIEW_DEMO=1`) in main.swift. WebKit and MapKit are linked here only,
// never into the root package. Every element carries an accessibility identifier for the flows.
#if os(iOS)
import MapKit
import MetalUI
import UIKit
import WebKit

/// The page the web view shows: a heading, a button whose script changes the title, and a field. It fits its 260-point view, so the
/// web view has nothing to scroll and a drag on it belongs to MetalUI's page (`UT3`: a hosted scroll view keeps only a drag it can
/// still scroll).
private let nativeViewsPage = """
<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Local page</title>
<style>body{font:16px -apple-system,system-ui;margin:16px;background:#f4f1ea;color:#222}
h1{font-size:20px;margin:0 0 8px}p{margin:8px 0}button{font:inherit;padding:8px 14px}input{font:inherit;padding:6px;width:80%}</style></head>
<body><h1 id="h">A page in a real WKWebView</h1>
<p>The button and the field are the page's own content.</p>
<p><button id="b" onclick="document.title='Pressed';document.getElementById('h').textContent='Pressed'">Press me</button></p>
<p><input placeholder="Type in the page"></p>
</body></html>
"""

/// A second page, taller than its 160-point view: the web view scrolls it, and a drag on it moves the content and not MetalUI's page.
private let nativeViewsTallPage = """
<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Tall page</title><style>body{font:16px -apple-system,system-ui;margin:16px;background:#e8eef4;color:#222}</style></head>
<body><h2 id="t">A page taller than its view</h2><p>1</p><p>2</p><p>3</p><p>4</p><p>5</p><p>6</p><p>7</p><p>8</p><p>9</p><p>10</p><p>11</p><p>12</p><p>13</p><p>14</p>
<p>15</p><p>16</p><p>17</p><p>18</p><p>19</p><p>20</p></body></html>
"""

private struct HostedWeb: UIViewRepresentable, @MainActor Equatable {
    var tall = false
    nonisolated static func == (a: HostedWeb, b: HostedWeb) -> Bool { a.tall == b.tall }
    /// Logs the web view's own scroll offset, which an XCUITest cannot read reliably from the page's accessibility frames.
    final class Observer { var token: NSKeyValueObservation? }
    func makeCoordinator() -> Observer { Observer() }
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero)
        let name = tall ? "tall" : "web"
        context.coordinator.token = view.scrollView.observe(\.contentOffset, options: [.new]) { scroll, _ in
            FlowLog.write("NV \(name) offset=\(Int(scroll.contentOffset.y))")
        }
        view.accessibilityIdentifier = tall ? "hosted-web-tall" : "hosted-web"
        view.loadHTMLString(tall ? nativeViewsTallPage : nativeViewsPage, baseURL: nil)
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

private struct HostedMap: UIViewRepresentable, @MainActor Equatable {
    nonisolated static func == (a: HostedMap, b: HostedMap) -> Bool { true }
    func makeUIView(context: Context) -> MKMapView {
        let view = MKMapView(frame: .zero)
        view.accessibilityIdentifier = "hosted-map"
        let center = CLLocationCoordinate2D(latitude: 52.52, longitude: 13.405)
        view.region = MKCoordinateRegion(center: center, latitudinalMeters: 4000, longitudinalMeters: 4000)
        let pin = MKPointAnnotation()
        pin.coordinate = center
        pin.title = "Berlin"
        view.addAnnotation(pin)
        return view
    }
    func updateUIView(_ view: MKMapView, context: Context) {}
}

/// A `UITextField` whose coordinator writes its text into a binding.
private struct HostedField: UIViewRepresentable {
    let text: Binding<String>

    final class Coordinator: NSObject {
        var text: Binding<String>
        init(_ text: Binding<String>) { self.text = text }
        @objc @MainActor func changed(_ sender: UITextField) { text.wrappedValue = sender.text ?? "" }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text) }
    func makeUIView(context: Context) -> UITextField {
        let field = UITextField(frame: .zero)
        field.borderStyle = .roundedRect
        field.placeholder = "A UITextField"
        field.accessibilityIdentifier = "hosted-field"
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return field
    }
    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.text = text
        if field.text != text.wrappedValue { field.text = text.wrappedValue }
    }
}

/// A `UISwitch` whose coordinator writes its state into a binding.
private struct HostedSwitch: UIViewRepresentable {
    let isOn: Binding<Bool>

    final class Coordinator: NSObject {
        var isOn: Binding<Bool>
        init(_ isOn: Binding<Bool>) { self.isOn = isOn }
        @objc @MainActor func changed(_ sender: UISwitch) { isOn.wrappedValue = sender.isOn }
    }

    func makeCoordinator() -> Coordinator { Coordinator(isOn) }
    func makeUIView(context: Context) -> UISwitch {
        let toggle = UISwitch(frame: .zero)
        toggle.accessibilityIdentifier = "hosted-switch"
        toggle.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return toggle
    }
    func updateUIView(_ toggle: UISwitch, context: Context) {
        context.coordinator.isOn = isOn
        if toggle.isOn != isOn.wrappedValue { toggle.setOn(isOn.wrappedValue, animated: false) }
    }
}

/// A `UISlider` whose coordinator writes its value into a binding.
private struct HostedSlider: UIViewRepresentable {
    let value: Binding<Double>

    final class Coordinator: NSObject {
        var value: Binding<Double>
        init(_ value: Binding<Double>) { self.value = value }
        @objc @MainActor func changed(_ sender: UISlider) {
            value.wrappedValue = Double(sender.value)
            FlowLog.write("NV slider=\(String(format: "%.2f", sender.value))")
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(value) }
    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider(frame: .zero)
        slider.accessibilityIdentifier = "hosted-slider"
        slider.value = Float(value.wrappedValue)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return slider
    }
    func updateUIView(_ slider: UISlider, context: Context) { context.coordinator.value = value }
}

/// A small `UIScrollView` (content 60 points taller than itself) inside the page's scroller.
private struct HostedInnerScroll: UIViewRepresentable, @MainActor Equatable {
    nonisolated static func == (a: HostedInnerScroll, b: HostedInnerScroll) -> Bool { true }
    final class Delegate: NSObject, UIScrollViewDelegate {
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            FlowLog.write("NV inner offset=\(Int(scrollView.contentOffset.y))")
        }
    }
    func makeCoordinator() -> Delegate { Delegate() }
    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView(frame: .zero)
        scroll.accessibilityIdentifier = "hosted-inner"
        scroll.backgroundColor = .systemTeal.withAlphaComponent(0.25)
        scroll.delegate = context.coordinator
        let label = UILabel(frame: CGRect(x: 8, y: 8, width: 300, height: 140))
        label.numberOfLines = 0
        label.text = "An inner UIScrollView.\nIts content is taller than it is.\nDrag it to its end; a drag at the end belongs to the page."
        scroll.addSubview(label)
        scroll.contentSize = CGSize(width: 320, height: 160)
        return scroll
    }
    func updateUIView(_ view: UIScrollView, context: Context) {}
}

struct NativeViewsPage: Component {
    @State var fieldText = ""
    @State var switchOn = false
    @State var showPopover = false
    @State var showAlert = false
    @State var showSheet = false
    @State var sheetText = ""
    @State var sliderValue = 0.5
    @State var shortcutCount = 0

    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Pixels(12)) {
                Text("Native views").font(size: 22).accessibilityIdentifier("nv-title")
                Text("Row above the web view").accessibilityIdentifier("nv-first-row")
                ZStack(alignment: .topTrailing) {
                    HostedWeb().frame(maxWidth: .infinity).frame(height: Pixels(260)).accessibilityIdentifier("nv-web")
                    HStack(spacing: Pixels(8)) {
                        Button("Popover") { showPopover.toggle() }
                            .accessibilityIdentifier("nv-popover")
                            .popover(isPresented: $showPopover) {
                                Button("Popover button") { showPopover = false }
                                    .accessibilityIdentifier("nv-popover-button").padding(Pixels(12))
                            }
                        Button("Sheet") { showSheet = true }
                            .accessibilityIdentifier("nv-sheet")
                            .sheet(isPresented: $showSheet) {
                                VStack(spacing: Pixels(8)) {
                                    Text("A sheet over the native view")
                                    TextField("Type here", text: $sheetText).accessibilityIdentifier("nv-sheet-field")
                                    Button("Close") { showSheet = false }.accessibilityIdentifier("nv-sheet-close")
                                }.padding(Pixels(16)).frame(width: Pixels(260))
                            }
                        Button("Alert") { showAlert = true }
                            .accessibilityIdentifier("nv-alert")
                            .alert("An alert over the page", isPresented: $showAlert) {
                                Button("OK") {}
                            } message: {
                                Text("Drawn by MetalUI above the web view.")
                            }
                    }.padding(Pixels(8))
                }
                HStack(spacing: Pixels(12)) {
                    HostedField(text: $fieldText).frame(maxWidth: .infinity).frame(height: Pixels(36))
                    HostedSwitch(isOn: $switchOn)
                }
                HostedSlider(value: $sliderValue).frame(maxWidth: .infinity).frame(height: Pixels(36))
                HostedInnerScroll().frame(maxWidth: .infinity).frame(height: Pixels(100))
                Text("field: \(fieldText) switch: \(switchOn ? "on" : "off")").accessibilityIdentifier("nv-echo")
                Button("Shortcut \u{2318}K") { shortcutCount += 1; FlowLog.write("NV shortcut=\(shortcutCount)") }
                    .keyboardShortcut("k").accessibilityIdentifier("nv-shortcut")
                TextField("A MetalUI field", text: $sheetText).accessibilityIdentifier("nv-metalui-field")
                HostedWeb(tall: true).frame(maxWidth: .infinity).frame(height: Pixels(160)).accessibilityIdentifier("nv-web-tall")
                HostedMap().frame(maxWidth: .infinity).frame(height: Pixels(200)).accessibilityIdentifier("nv-map")
                Text("Row below the hosted views").accessibilityIdentifier("nv-last-row")
                // The page is taller than any iPad's window (an iPad's 1180-point portrait window held it whole, so no drag could scroll it).
                Color.clear.frame(height: Pixels(700))
            }
            .padding(Pixels(16))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
