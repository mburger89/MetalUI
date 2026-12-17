import MetalUI
#if canImport(WebKit) && canImport(MetalUIAppKit)
import AppKit
import WebKit
#endif

/// The native view hosting demo (`NV-A`..`NV-I`, records 488 to 494, human check `NVH`), reached with
/// `METALUI_NATIVE_VIEW_DEMO=1 swift run MetalUIDemo`: a chat-like pane (a transcript and a composer `TextField`) beside a real
/// `WKWebView` in a `HSplitView`, the page an inline HTML string (**no network URL is loaded**). Over the page sit a "Popover"
/// button (a MetalUI popover painted above the native view, the overlay layer), an "Alert" button (a drawn alert) and a "Sheet"
/// button (a small `.sheet` with a text field and a Close button, whose first field takes focus: a page holding the keyboard
/// gives it up, and Close or Escape gives it back).
///
/// **The human looks** (`NVH`): the page and the chat resize together on a divider drag and a window live resize with no gap or
/// lag; the popover and the alert draw above the page and dim it; Tab walks the composer, the page and back; a click in the page
/// takes keyboard focus and a click in the composer takes it back; VoiceOver reads the chat, the page's own content in place
/// (not twice) and goes from the page to the window.
///
/// macOS with WebKit only: on every other platform the window says so. Nothing here is in the default demo.
@MainActor
public func nativeViewDemoContent() -> some Element {
    #if canImport(WebKit) && canImport(MetalUIAppKit)
    Column(gap: Pixels(0)) { NativeViewDemo() }
    #else
    Text("The native view demo needs macOS (a WKWebView).")
    #endif
}

#if canImport(WebKit) && canImport(MetalUIAppKit)

/// A page for the web view: a heading, a paragraph, a button and a text field, so VoiceOver has content to read in place.
private let nativeViewDemoPage = """
<!doctype html><html><head><meta charset="utf-8"><title>Local page</title>
<style>body{font:15px -apple-system,system-ui;margin:24px;background:#f4f1ea;color:#222}
h1{font-size:22px}button{font:inherit;padding:4px 12px}input{font:inherit;padding:4px;width:220px}</style></head>
<body><h1>A page in a real WKWebView</h1>
<p>This text, the button and the field below are the page's own accessibility content.</p>
<p><button onclick="document.getElementById('out').textContent='Pressed'">Press me</button>
<span id="out"></span></p><p><input placeholder="Type in the page"></p></body></html>
"""

/// The hosted web view: made once, loads the inline page and nothing else.
private struct NativeViewDemoWeb: NSViewRepresentable, @MainActor Equatable {
    nonisolated static func == (a: NativeViewDemoWeb, b: NativeViewDemoWeb) -> Bool { true }
    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero)
        view.loadHTMLString(nativeViewDemoPage, baseURL: nil)
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

/// The demo's state: the composer text, the sent lines, and what is presented over the page.
private struct NativeViewDemo: Component {
    @State var draft = ""
    @State var lines = ["Welcome. The page on the right is a real WKWebView."]
    @State var showPopover = false
    @State var showAlert = false
    @State var showSheet = false
    @State var sheetText = ""

    var content: some ElementGroup {
        HSplitView {
            NativeViewDemoChat(draft: $draft, lines: $lines).frame(minWidth: 220, idealWidth: 280)
            NativeViewDemoPage(showPopover: $showPopover, showAlert: $showAlert, showSheet: $showSheet, sheetText: $sheetText).frame(minWidth: 300)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The chat-like pane: the transcript and a composer that appends a line on Return.
private struct NativeViewDemoChat: Component {
    let draft: Binding<String>
    let lines: Binding<[String]>

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(8)) {
            Text("Chat").font(size: 18)
            VStack(alignment: .leading, spacing: Pixels(4)) {
                ForEach(Array(lines.wrappedValue.enumerated()), id: \.offset) { _, line in Text(line) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            TextField("Message", text: draft)
                .onSubmit {
                    guard !draft.wrappedValue.isEmpty else { return }
                    lines.wrappedValue.append(draft.wrappedValue)
                    draft.wrappedValue = ""
                }
        }
        .padding(Pixels(12))
    }
}

/// The web view with a popover, an alert and a sheet button painted over it.
private struct NativeViewDemoPage: Component {
    let showPopover: Binding<Bool>
    let showAlert: Binding<Bool>
    let showSheet: Binding<Bool>
    let sheetText: Binding<String>

    var content: some ElementGroup {
        ZStack(alignment: .topTrailing) {
            NativeViewDemoWeb().frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: Pixels(8)) {
                Button("Popover") { showPopover.wrappedValue.toggle() }
                    .popover(isPresented: showPopover) {
                        Text("A popover over the native view").padding(Pixels(12))
                    }
                Button("Alert") { showAlert.wrappedValue = true }
                    .alert("An alert over the page", isPresented: showAlert) {
                        Button("OK") {}
                    } message: {
                        Text("Drawn by MetalUI above the web view.")
                    }
                Button("Sheet") { showSheet.wrappedValue = true }
                    .sheet(isPresented: showSheet) {
                        NativeViewDemoSheet(text: sheetText)
                    }
            }
            .padding(Pixels(12))
        }
    }
}

/// The sheet's content: a field (it takes focus on presenting) and a button that dismisses.
private struct NativeViewDemoSheet: Component {
    let text: Binding<String>
    @Environment(\.dismiss) var dismiss

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(8)) {
            Text("A sheet over the native view")
            TextField("Type here", text: text)
            Button("Close") { dismiss() }
        }
        .padding(Pixels(16))
        .frame(width: Pixels(260))
    }
}
#endif
