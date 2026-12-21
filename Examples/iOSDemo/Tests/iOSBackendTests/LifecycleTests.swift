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
        platform.testingApplicationExists = true
        platform.receiveURLs(["a://1"])
        platform.receiveURLs(["b://2", "b://3"])
        var got: [[String]] = []
        platform.onOpenURLs = { got.append($0) }
        platform.receiveURLs(["c://4"])
        #expect(got == [["a://1"], ["b://2", "b://3"], ["c://4"]])
    }

    /// **A closed window leaves the platform, so a new one opens and takes phase changes (`UK-C` fix 1).** Mutation: drop the
    /// `removeAll` in `onDidClose` (the second open throws).
    @Test func aWindowCanBeReopenedAfterItCloses() throws {
        let first = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 2)
        let platform = try #require(UIKitPlatform.current)
        first.close()
        #expect(platform.windows.isEmpty)
        let second = try #require(try platform.openWindow(
            title: "again", size: Size(width: Pixels(100), height: Pixels(100))) as? UIKitWindow)
        var reported: [PlatformScenePhase] = []
        second.onScenePhaseChange = { reported.append($0) }
        platform.scenePhaseChanged(.inactive)
        #expect(reported == [.inactive])
        #expect(first.scenePhase == .active, "the closed window is not told")
    }

    /// **A scene disconnect also frees the platform for the next scene (`UK-C` fix 1).** Mutation: drop the `removeAll` in `sceneDisconnected`.
    @Test func aSceneDisconnectFreesTheWindow() throws {
        _ = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 2)
        let platform = try #require(UIKitPlatform.current)
        var closed = false
        platform.windows.first?.onClose = { closed = true }
        platform.sceneDisconnected()
        #expect(closed && platform.windows.isEmpty)
    }

    /// **A window opened while the scene is backgrounded starts `.background` (`UK-C` fix 2).** Mutation: drop
    /// `applyScenePhase(lastScenePhase)` in `openWindow`.
    @Test func aWindowOpenedWhileBackgroundedStartsBackground() throws {
        let platform = UIKitPlatform(renderer: try Renderer(device: try #require(MTLCreateSystemDefaultDevice())))
        platform.testingApplicationExists = true
        platform.scenePhaseChanged(.background)
        let w = try #require(try platform.openWindow(
            title: "late", size: Size(width: Pixels(100), height: Pixels(100))) as? UIKitWindow)
        #expect(w.scenePhase == .background)
        #expect(w.windowRenderer.beginFrame() == nil)
    }

    /// **No synchronous draw on a resize while backgrounded (`UK-C` fix 3).** Mutation: drop `scenePhase != .background` from the guard.
    @Test func aResizeWhileBackgroundedDrawsNothing() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        var draws = 0
        w.startDisplayLink { _ in draws += 1 }
        w.applyScenePhase(.background)
        UIKitTestSupport.resize(w, to: CGSize(width: 844, height: 390))
        #expect(draws == 0)
    }
}
#endif
