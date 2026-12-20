@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 509 gap closeout 2 (`UV-F`): `Window` installs `onAccessibilityTextClient` on a platform window that scrolls for a client,
// and answers the client of the node asked about. The UIKit bridge's side is `iOSBackendTests`; this is the core's.

private let options = HeadlessPlatformWindow.Options(accessibilityClientActive: true, hostsTextInput: true)

@MainActor private func settle(_ w: TestWindow) { for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() } }

@MainActor private final class Counter { var made: [GlobalElementID] = [] }

@MainActor private func fixture(_ counter: Counter) throws -> (TestWindow, HeadlessPlatformWindow) {
    let w = try harnessWindow(size: sz(300, 120), options: options) {
        VStack(spacing: 0) {
            TextField("first", text: .constant("one")).frame(width: Pixels(300), height: Pixels(30))
            TextField("second", text: .constant("two")).frame(width: Pixels(300), height: Pixels(30))
            Text("plain").frame(width: Pixels(300), height: Pixels(30)).accessibilityLabel("plain label")
        }
    }
    let factory: @MainActor (GlobalElementID, TextInputTarget) -> (any TextInputClient)? = { [weak w] id, target in
        counter.made.append(id)
        return w.flatMap { $0.window.makeFieldClient(id, target) }
    }
    w.window.stateTable.textInput?.testingClientFactory = factory
    let host = try #require(w.window.platformWindow as? HeadlessPlatformWindow)
    settle(w)
    return (w, host)
}

/// **The window installs the closure, answers the asked node's own client (the focused field's or an unfocused one's), nil for a node
/// that is not text, and is asked by nobody while it draws** (`UV-F`: only a reading client asks).
/// Mutations: remove the `onAccessibilityTextClient` line in `installAccessibilityScrolling()` (the closure is nil); answer
/// `tree.focused`'s client for every node (the unfocused field gives the wrong id); answer nil for every node.
@Test @MainActor func theWindowAnswersTheClientOfTheNodeAUIKitReaderAsksAbout() throws {
    let counter = Counter()
    let (w, host) = try fixture(counter)
    let first = try w.element(label: "first").id
    let second = try w.element(label: "second").id
    let plain = try w.element(label: "plain label").id
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    #expect(counter.made.isEmpty, "drawing and ticking ask no client: \(counter.made.count) made")

    let ask = try #require(host.onAccessibilityTextClient, "the window installed the closure")
    #expect(ask(second)?.elementID == second, "an unfocused field's own client, made when a reader asks")
    #expect(counter.made.map { AccessibilityNodeID($0) } == [second], "one client, for the asked node")
    #expect(ask(plain) == nil, "a node that is not text")
    #expect(counter.made.count == 1, "asking about a plain node makes no client")

    w.click(at: pt(100, 30))
    settle(w)
    #expect(w.window.focusedElement != nil, "the click focused the first field")
    #expect(ask(first)?.elementID == first, "the focused field's own client")
    #expect(ask(second)?.elementID == second, "another field's client while the first holds the focus")
}
