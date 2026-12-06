#if os(iOS)
import Metal
import Testing
import MetalUI
import MetalUIPlatform
import UIKit
@testable import MetalUIUIKit

@Suite @MainActor struct LifecycleTests {
    /// **Scene activation states map to phases (`UK-C`).** Mutation: map `.foregroundInactive` to `.active`.
    @Test func scenePhasesMapFromActivationStates() {
        #expect(PlatformScenePhase(UIScene.ActivationState.foregroundActive) == .active)
        #expect(PlatformScenePhase(UIScene.ActivationState.foregroundInactive) == .inactive)
        #expect(PlatformScenePhase(UIScene.ActivationState.background) == .background)
        #expect(PlatformScenePhase(UIScene.ActivationState.unattached) == .background)
    }

    /// **A backgrounded window encodes no frame and its display link stops; the way back resumes both (`UK-C`).**
    /// The platform's `scenePhaseChanged` is what `sceneDidEnterBackground` calls. Mutation: drop
    /// `surface.isSuspended = ...` (the frame is acquired) or the `|| phase == .background` pause (the link runs).
    @Test func noFrameIsEncodedWhileBackgrounded() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        let platform = try #require(UIKitPlatform.current)
        w.startDisplayLink { _ in }
        w.setDisplayLinkPaused(false)
        #expect(w.windowRenderer.beginFrame() != nil, "a foreground window gets a frame")
        var reported: [PlatformScenePhase] = []
        w.onScenePhaseChange = { reported.append($0) }

        platform.scenePhaseChanged(.background)
        #expect(w.windowRenderer.beginFrame() == nil)
        #expect(w.isDisplayLinkPaused)
        w.setDisplayLinkPaused(false)   // the window asking for frames does not wake it
        #expect(w.isDisplayLinkPaused)

        platform.scenePhaseChanged(.active)
        #expect(w.windowRenderer.beginFrame() != nil)
        #expect(!w.isDisplayLinkPaused)
        #expect(reported == [.background, .active])
    }

    /// **A second window throws `oneSceneOnly` (`UK-A`, `UK-C`).** Mutation: drop the guard in `openWindow`.
    @Test func aSecondWindowThrowsOneSceneOnly() throws {
        _ = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 2)
        let platform = try #require(UIKitPlatform.current)
        #expect(throws: UIKitPlatformError.oneSceneOnly) {
            _ = try platform.openWindow(title: "second", size: Size(width: Pixels(100), height: Pixels(100)))
        }
    }

    /// **URLs park until a handler is set, then arrive in order, once (`UK-C`).** Mutation: drop the `didSet`.
    @Test func openURLsParkUntilAHandlerIsSet() throws {
        let platform = UIKitPlatform(renderer: try Renderer(device: try #require(MTLCreateSystemDefaultDevice())))
        platform.receiveURLs(["a://1"])
        platform.receiveURLs(["b://2", "b://3"])
        var got: [[String]] = []
        platform.onOpenURLs = { got.append($0) }
        platform.receiveURLs(["c://4"])
        #expect(got == [["a://1"], ["b://2", "b://3"], ["c://4"]])
    }
}
#endif
