import MetalUI
import MetalUIPlatform
import MetalUITesting
import Testing

/// The harness writes a field's text as an assistive tool does (`AB-AI`). **Mutation:** the request sent as a number.
@Test @MainActor func theHarnessWritesAFieldsAccessibilityValue() throws {
    final class Held { var text = "" }
    let held = Held()
    let window = try TestWindow(textSystem: harnessTextSystem) {
        VStack {
            TextField("Message", text: Binding(get: { held.text }, set: { held.text = $0 }), axis: .vertical)
            Button("Send") {}
        }
    }
    let field = try window.element(label: "Message")
    #expect(try window.setAccessibilityValue("dictated", on: field))
    #expect(held.text == "dictated")
    #expect(try window.element(label: "Message").value == "dictated")
    let send = try window.element(label: "Send")
    #expect(try !window.setAccessibilityValue("no", on: send))
}
