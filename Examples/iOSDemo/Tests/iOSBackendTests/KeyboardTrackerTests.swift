#if os(iOS)
import Testing
import UIKit
@testable import MetalUIUIKit

@MainActor
@Suite struct KeyboardTrackerTests {
    private func overlap(host: CGFloat = 874, model: CGFloat, presentation: CGFloat, pending: Double? = nil) -> (height: Float, moving: Bool) {
        let result = UIKitKeyboardTracker.reading(hostHeight: host, modelTop: model, presentationTop: presentation, pendingElapsed: pending)
        return (result.height, result.isMoving)
    }

    @Test func theHeightIsTheWindowsBottomLessThePresentationTop() {
        // Spec L8: 840 to 546 over the keyboard's 0.38 s, the model already at 546.
        let hidden = overlap(model: 874, presentation: 874)
        #expect(hidden.height == 0 && !hidden.moving)
        let shown = overlap(model: 546, presentation: 546)
        #expect(shown.height == 328 && !shown.moving)
        let midway = overlap(model: 546, presentation: 700)
        #expect(midway.height == 174 && midway.moving)   // the presentation, not the model's 328
        #expect(overlap(model: 900, presentation: 900).height == 0)   // never negative
    }

    @Test func movingRunsFromTheAnnouncementUntilModelAndPresentationAgree() {
        #expect(overlap(model: 874, presentation: 874, pending: 0).moving)   // announced, not yet laid out
        #expect(overlap(model: 546, presentation: 546, pending: 0.2).moving)
        #expect(!overlap(model: 546, presentation: 546, pending: UIKitKeyboardTracker.pendingTimeout + 0.1).moving)   // never finished
        #expect(!overlap(model: 546, presentation: 546, pending: nil).moving)
        #expect(overlap(model: 546, presentation: 600, pending: nil).moving)
    }

    @Test func theTrackerReadsThePresentationLayerNotTheModel() throws {
        let window = try UIKitTestSupport.window(points: CGSize(width: 300, height: 600), scale: 2)
        let tracker = UIKitKeyboardTracker(host: window.hostView)
        window.hostView.layoutIfNeeded()
        let probe = tracker.probeView
        #expect(tracker.reading.height == 0)
        #expect(!tracker.reading.isMoving)
        // Animate the probe's layer without moving its model: the presentation is halfway up.
        let animation = CABasicAnimation(keyPath: "position.y")
        let y = probe.layer.position.y
        animation.fromValue = y - 300
        animation.toValue = y
        animation.duration = 100
        animation.beginTime = probe.layer.convertTime(CACurrentMediaTime(), from: nil) - 50   // halfway
        animation.fillMode = .both
        probe.layer.add(animation, forKey: "test")
        CATransaction.flush()
        let read = tracker.reading
        #expect(read.height > 100 && read.height < 200, "\(read)")
        #expect(read.isMoving)
        withExtendedLifetime(window) {}
    }

    @Test func theNotificationsWakeTheWindowAndFlagTheMove() throws {
        let window = try UIKitTestSupport.window(points: CGSize(width: 300, height: 600), scale: 2)
        let tracker = UIKitKeyboardTracker(host: window.hostView)
        var now = 10.0
        tracker.clock = { now }
        var changes = 0
        tracker.onChange = { changes += 1 }
        NotificationCenter.default.post(name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        #expect(changes == 1)
        #expect(tracker.reading.isMoving)
        now += 0.5
        #expect(tracker.reading.isMoving)
        NotificationCenter.default.post(name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
        #expect(changes == 2)
        #expect(!tracker.reading.isMoving)
        withExtendedLifetime(window) {}
    }

    @Test func theGuideIsConfiguredForTheTracker() throws {
        let window = try UIKitTestSupport.window(points: CGSize(width: 300, height: 600), scale: 2)
        _ = UIKitKeyboardTracker(host: window.hostView)
        #expect(!window.hostView.keyboardLayoutGuide.usesBottomSafeArea)
        #expect(!window.hostView.keyboardLayoutGuide.followsUndockedKeyboard)
    }

    @Test func aWindowMakesItsTrackerWithTheFirstTextFocusAndWakesTheCoreThroughIt() throws {
        let window = try UIKitTestSupport.window(points: CGSize(width: 300, height: 600), scale: 2)
        #expect(window.textInput.tracker == nil)
        window.setTestClient(UIKitFakeTextClient("a"))
        let tracker = try #require(window.textInput.tracker)
        var woken = 0
        window.textInput.onKeyboardOverlapChange = { woken += 1 }
        tracker.onChange?()
        #expect(woken == 1)
        #expect(window.testKeyboardOverlap.height == 0)
    }
}
#endif
