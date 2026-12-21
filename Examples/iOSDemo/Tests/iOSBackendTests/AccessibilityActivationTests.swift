#if os(iOS)
import Testing
import MetalUI
import MetalUIPlatform
import UIKit
@testable import MetalUIUIKit

@MainActor private final class FakeSignal: UIKitAccessibilityClientSignal {
    var isClientRunning = false
    private var handlers: [@MainActor () -> Void] = []
    func observe(_ handler: @escaping @MainActor () -> Void) { handlers.append(handler) }
    /// The system's status notification.
    func fire() { handlers.forEach { $0() } }
}

@MainActor private final class RecordingPoster: UIKitAccessibilityPosting {
    var posts: [(UIAccessibility.Notification, Any?)] = []
    func post(_ notification: UIAccessibility.Notification, _ argument: Any?) { posts.append((notification, argument)) }
}

@MainActor private func node(_ name: String) -> AccessibilityNodeID { AccessibilityNodeID(name) }

@MainActor private func tree(label: String, x: Float) -> AccessibilityTree {
    let id = node("n")
    let frame = Bounds(origin: Point(x: Pixels(x), y: Pixels(0)), size: Size(width: Pixels(10), height: Pixels(10)))
    return AccessibilityTree(roots: [id], nodes: [id: AccessibilityNode(role: .button, label: label)],
                             geometry: [id: AccessibilityGeometry(frame: frame, visibleFrame: frame)], focused: nil)
}

@MainActor private struct Rig {
    let window: UIKitWindow
    let signal = FakeSignal()
    let poster = RecordingPoster()
    var requests = RequestLog()
    let bridge: UIKitAccessibilityBridge

    final class RequestLog { var requests: [MetalUIPlatform.AccessibilityRequest] = [] }

    init(running: Bool = false) throws {
        window = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 2)
        signal.isClientRunning = running
        bridge = UIKitAccessibilityBridge(hostView: window.hostView, signal: signal, poster: poster)
        window.hostView.accessibilityBridge = bridge
    }

    /// The handler a `Window` would install.
    func install() {
        let log = requests
        bridge.onRequest = { log.requests.append($0); return true }
    }
}

@Suite @MainActor struct AccessibilityActivationTests {
    /// **With no client nothing runs (`UV-A`).** A window is made, laid out, resized, asked for its focus items and has its scene
    /// phase changed: no request, no element, no map build, no post. Mutation: activate in `UIKitAccessibilityBridge.init`.
    @Test func noClientMeansNoWork() throws {
        let rig = try Rig()
        rig.install()
        UIKitTestSupport.resize(rig.window, to: CGSize(width: 430, height: 900))
        _ = rig.window.hostView.focusItems(in: CGRect(x: 0, y: 0, width: 430, height: 900))
        rig.window.applyScenePhase(.inactive)
        rig.window.applyScenePhase(.active)
        #expect(rig.requests.requests.isEmpty)
        #expect(!rig.bridge.isActive)
        #expect(rig.bridge.createdElementCount == 0)
        #expect(rig.bridge.mapBuildCount == 0)
        #expect(rig.bridge.publishCount == 0)
        #expect(rig.poster.posts.isEmpty)
        // The window's own bridge, with the system's signal, did nothing either.
        #expect(!rig.window.accessibilityBridge.isActive)
        #expect(rig.window.accessibilityBridge.mapBuildCount == 0)
    }

    enum EntryPoint: String, CaseIterable, CustomTestStringConvertible {
        case elements, count, elementAt, index, automation, hitTest
        var testDescription: String { rawValue }
    }

    /// **The first read of any of the six entry points activates the window, once (`UV-A` signal 2).** Mutation: drop the
    /// `clientDidRead()` call in one entry point (that case reads no `.activate`).
    @Test(arguments: EntryPoint.allCases) func theFirstReadActivatesOnce(_ entry: EntryPoint) throws {
        let rig = try Rig()
        rig.install()
        let view = rig.window.hostView
        func read() {
            switch entry {
            case .elements: _ = view.accessibilityElements
            case .count: _ = view.accessibilityElementCount()
            case .elementAt: _ = view.accessibilityElement(at: 0)
            case .index: _ = view.index(ofAccessibilityElement: NSObject())
            case .automation: _ = view.automationElements
            case .hitTest: _ = view.accessibilityHitTest(CGPoint(x: 5, y: 5), event: nil)
            }
        }
        read()
        #expect(rig.requests.requests == [.activate])
        #expect(rig.bridge.isActive)
        read()
        #expect(rig.requests.requests == [.activate])
    }

    /// **A client already running when the window is made activates when the handler arrives (`AB-B`, `UV-A` signal 1).**
    /// Mutation: drop the delivery in `onRequest`'s `didSet`.
    @Test func aRunningClientActivatesBeforeTheHandlerIsInstalled() throws {
        let rig = try Rig(running: true)
        #expect(rig.bridge.isActive)
        #expect(rig.requests.requests.isEmpty)
        rig.install()
        #expect(rig.requests.requests == [.activate])
        rig.bridge.onRequest = { [log = rig.requests] in log.requests.append($0); return true }
        #expect(rig.requests.requests == [.activate], "delivered once")
    }

    /// **A client that starts later activates through the status notification, and stopping it does not deactivate (`AB-B`).**
    /// Mutation: read the flag only in `init` (the notification then does nothing).
    @Test func aClientThatStartsLaterActivates() throws {
        let rig = try Rig()
        rig.install()
        rig.signal.fire()   // a status change to "not running" is no client
        #expect(!rig.bridge.isActive)
        rig.signal.isClientRunning = true
        rig.signal.fire()
        #expect(rig.requests.requests == [.activate])
    }

    @Test func stoppingAClientDoesNotDeactivate() throws {
        let rig = try Rig(running: true)
        rig.install()
        rig.signal.isClientRunning = false
        rig.signal.fire()
        #expect(rig.bridge.isActive)
        rig.signal.isClientRunning = true
        rig.signal.fire()
        #expect(rig.requests.requests == [.activate], "once, ever")
    }

    /// **Two publishes that differ only in geometry build the map once (`AB-K`).** Mutation: drop the map on every publish.
    @Test func anUnchangedStructureRebuildsNothing() throws {
        let rig = try Rig()
        rig.bridge.publish(tree(label: "A", x: 0))
        _ = rig.bridge.map
        #expect(rig.bridge.mapBuildCount == 1)
        rig.bridge.publish(tree(label: "A", x: 5))
        rig.bridge.publish(tree(label: "A", x: 9))
        _ = rig.bridge.map
        #expect(rig.bridge.mapBuildCount == 1)
        rig.bridge.publish(tree(label: "B", x: 9))   // a label is structure
        _ = rig.bridge.map
        #expect(rig.bridge.mapBuildCount == 2)
        #expect(rig.bridge.publishCount == 4)
    }
}
#endif
