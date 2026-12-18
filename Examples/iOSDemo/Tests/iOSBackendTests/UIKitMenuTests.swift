#if os(iOS)
import Testing
import MetalUI
import MetalUIPlatform
import UIKit
@testable import MetalUIUIKit

// `UC-D`: native menus. The pure `makeUIMenu` is read as a tree; the presentation runs a real `UIMenu` from the hidden anchor
// button on the simulator (probe `uikit-ios-menu.swift`). Each test names the mutation that reddens it. What cannot be
// tested here: a finger that holds still while the menu opens, and choosing a row by touch (human checks).

@MainActor private final class Answers {
    var events: [MenuActionEvent] = []
    init(_ window: UIKitWindow) {
        window.onInput = { [self] event in
            if case .menuAction(let outcome) = event { events.append(outcome) }
            return true
        }
    }
}

@MainActor private func makeWindow() throws -> (UIKitWindow, Answers) {
    let w = try UIKitTestSupport.window(points: CGSize(width: 820, height: 1180), scale: 2)
    return (w, Answers(w))
}

/// Waits for `condition`, polling every 50 ms. The budget counts only time the main actor was free to answer: Swift Testing
/// runs suites in parallel but the main actor serialises their synchronous work, and one such test (the accessibility
/// end-to-end demo, a whole demo frame in a debug build) holds it for 9 to 20 seconds, which is longer than the budget on a
/// slower simulator. A poll that comes back late by more than a second adds the lateness to the deadline; a menu that
/// really never answers still times out after `seconds` of a free main actor.
@MainActor private func waitUntil(_ seconds: Double = 10, _ condition: @MainActor () -> Bool) async -> Bool {
    var end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        let before = Date()
        try? await Task.sleep(nanoseconds: 50_000_000)
        let late = Date().timeIntervalSince(before) - 0.05
        if late > 1 { end.addTimeInterval(late) }
    }
    return condition()
}

private func item(_ id: Int, _ title: String, _ kind: PlatformMenuItem.Kind = .action, enabled: Bool = true, on: Bool = false,
                  destructive: Bool = false, help: String? = nil, identifier: String? = nil,
                  standard: StandardMenuAction? = nil) -> PlatformMenuItem {
    PlatformMenuItem(id: id, kind: kind, title: title, isEnabled: enabled, isOn: on, standardAction: standard,
                     accessibilityIdentifier: identifier, help: help, isDestructive: destructive)
}

private func sample() -> PlatformMenu {
    PlatformMenu(token: 7, items: [
        item(1, "First", help: "The first", identifier: "first"),
        item(2, "", .separator, enabled: false),
        item(3, "Delete", destructive: true),
        item(4, "Checked", on: true),
        item(5, "Disabled", enabled: false),
        item(6, "", .separator, enabled: false),
        item(7, "More", .submenu([item(8, "Inner"), item(9, "Quit", standard: .quit)]))
    ])
}

@Suite @MainActor struct UIKitMenuTests {
    /// **The tree of a `UIMenu`**: separators make inline groups, order is kept, state and roles are carried, a submenu
    /// nests, a standard action is disabled. Mutation: `makeUIMenu` ignores separators (one flat group).
    @Test func theMenuTreeIsGroupsStateAndNesting() throws {
        var chosen: [Int] = []
        let menu = makeUIMenu(sample()) { chosen.append($0) }
        let groups = try #require(menu.children as? [UIMenu], "one inline group per run of items")
        #expect(groups.count == 3)
        #expect(groups.allSatisfy { $0.options.contains(.displayInline) })
        #expect(groups.map { $0.children.map(\.title) } == [["First"], ["Delete", "Checked", "Disabled"], ["More"]])
        let first = try #require(groups[0].children.first as? UIAction)
        #expect(first.subtitle == "The first" && first.accessibilityIdentifier == "first")
        let middle = try #require(groups[1].children as? [UIAction])
        #expect(middle[0].attributes.contains(.destructive) && !middle[1].attributes.contains(.destructive))
        #expect(middle[1].state == .on && middle[0].state == .off)
        #expect(middle[2].attributes.contains(.disabled) && !middle[0].attributes.contains(.disabled))
        let more = try #require(groups[2].children.first as? UIMenu)
        #expect(more.children.map(\.title) == ["Inner", "Quit"])
        let quit = try #require(more.children.last as? UIAction)
        #expect(quit.attributes.contains(.disabled), "iOS has no standard commands")
        // Choosing an item reports its id.
        try #require(middle[1] as UIAction?).performWithSender(nil, target: nil)
        #expect(chosen == [4])
    }

    /// **No separators, no groups**: the items are the menu's own children. Mutation: always wrap in a group.
    @Test func aMenuWithNoSeparatorHasNoGroup() {
        let menu = makeUIMenu(PlatformMenu(token: 1, items: [item(1, "A"), item(2, "B")])) { _ in }
        #expect(menu.children.compactMap { $0 as? UIAction }.map(\.title) == ["A", "B"])
    }

    /// **A pull-down is presented from its button's rectangle, a context menu from a point**, and the menu displays.
    /// Mutation: the anchor's frame always 1 x 1.
    @Test func presentingDisplaysAMenu() async throws {
        let (w, _) = try makeWindow()
        var pullDown = sample()
        pullDown.anchorTop = 100
        pullDown.anchorWidth = 140
        #expect(w.presentMenu(pullDown, at: Point(x: Pixels(200), y: Pixels(130))))
        let open = try #require(w.services.menu)
        #expect(open.anchor.frame == CGRect(x: 200, y: 100, width: 140, height: 30))
        #expect(open.anchor.isHidden && !open.anchor.isUserInteractionEnabled)
        #expect(open.anchor.preferredMenuElementOrder == .fixed)
        #expect(await waitUntil { open.isDisplayed }, "UIKit displayed the menu")
        w.closeOpenMenu(answering: false)
        var point = sample()
        point.token = 8
        #expect(w.presentMenu(point, at: Point(x: Pixels(300), y: Pixels(400))))
        #expect(w.services.menu?.anchor.frame == CGRect(x: 300, y: 400, width: 1, height: 1))
        w.closeOpenMenu(answering: false)
    }

    /// **A choice that arrives after the menu has ended still wins**: UIKit may run a row's handler after `willEnd`, so the end
    /// answers nil only after a grace; the choice that comes inside it is the answer, once. Mutation: `willEnd` answers at
    /// once, without the grace.
    @Test func aChoiceAnswersOnceWithItsItem() async throws {
        let (w, answers) = try makeWindow()
        w.services.menuChoiceGrace = 0.8
        #expect(w.presentMenu(sample(), at: Point(x: Pixels(200), y: Pixels(300))))
        let open = try #require(w.services.menu)
        #expect(await waitUntil { open.isDisplayed })
        let groups = try #require(open.anchor.menu?.children as? [UIMenu])
        open.anchor.contextMenuInteraction?.dismissMenu()
        #expect(await waitUntil { open.anchor.superview == nil }, "the menu ended")
        try #require(groups[0].children.first as? UIAction).performWithSender(nil, target: nil)
        #expect(await waitUntil { !answers.events.isEmpty })
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        #expect(answers.events == [MenuActionEvent(menu: 7, item: 1)], "\(answers.events)")
        #expect(w.services.menu == nil)
    }

    /// **A choice made while the menu is open answers once**, and the end that follows adds nothing. Mutation: the answer
    /// not removing the open menu (`services.menu` kept), so the end answers again.
    @Test func aChoiceBeforeTheEndAnswersOnce() async throws {
        let (w, answers) = try makeWindow()
        #expect(w.presentMenu(sample(), at: Point(x: Pixels(200), y: Pixels(300))))
        let open = try #require(w.services.menu)
        #expect(await waitUntil { open.isDisplayed })
        let groups = try #require(open.anchor.menu?.children as? [UIMenu])
        try #require(groups[0].children.first as? UIAction).performWithSender(nil, target: nil)
        open.anchor.contextMenuInteraction?.dismissMenu()
        #expect(await waitUntil { !answers.events.isEmpty })
        try? await Task.sleep(nanoseconds: 700_000_000)
        #expect(answers.events == [MenuActionEvent(menu: 7, item: 1)], "\(answers.events)")
        #expect(w.services.menu == nil)
    }

    /// **A dismissal answers nil, once.** Mutation: no answer from `willEnd`.
    @Test func aDismissalAnswersNil() async throws {
        let (w, answers) = try makeWindow()
        #expect(w.presentMenu(sample(), at: Point(x: Pixels(200), y: Pixels(300))))
        let open = try #require(w.services.menu)
        #expect(await waitUntil { open.isDisplayed })
        open.anchor.contextMenuInteraction?.dismissMenu()
        #expect(await waitUntil { !answers.events.isEmpty })
        try? await Task.sleep(nanoseconds: 500_000_000)
        #expect(answers.events == [MenuActionEvent(menu: 7, item: nil)], "\(answers.events)")
        #expect(open.anchor.superview == nil, "the anchor is gone")
    }

    /// **The window leaving the screen answers nil**: the anchor goes with the host view and UIKit ends the menu (`IOS-M8`).
    /// Mutation: the end of a menu that nobody dismissed is not answered.
    @Test func removingTheWindowAnswersNil() async throws {
        let (w, answers) = try makeWindow()
        #expect(w.presentMenu(sample(), at: Point(x: Pixels(200), y: Pixels(300))))
        let open = try #require(w.services.menu)
        #expect(await waitUntil { open.isDisplayed })
        w.hostView.removeFromSuperview()
        #expect(await waitUntil { !answers.events.isEmpty })
        try? await Task.sleep(nanoseconds: 500_000_000)
        #expect(answers.events == [MenuActionEvent(menu: 7, item: nil)], "\(answers.events)")
    }

    /// **A dismissal the core asks for answers nothing**, and the menu token is found before an alert's. Mutation: the
    /// suppression dropped.
    @Test func dismissPresentationSuppressesTheAnswer() async throws {
        let (w, answers) = try makeWindow()
        #expect(w.presentMenu(sample(), at: Point(x: Pixels(200), y: Pixels(300))))
        let open = try #require(w.services.menu)
        #expect(await waitUntil { open.isDisplayed })
        w.dismissPresentation(token: 7)
        #expect(w.services.menu == nil)
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        #expect(answers.events.isEmpty, "\(answers.events)")
        #expect(open.anchor.superview == nil)
    }

    /// **An end whose animation never completes still answers nil**, so a stuck animation cannot hold the core's session open.
    /// Mutation: the fallback timer in `menuWillEnd` removed.
    @Test func anEndWhoseAnimationNeverCompletesStillAnswersNil() async throws {
        final class DeadAnimator: NSObject, UIContextMenuInteractionAnimating {
            var previewViewController: UIViewController?
            func addAnimations(_ animations: @escaping () -> Void) {}
            func addCompletion(_ completion: @escaping () -> Void) {}
        }
        let (w, answers) = try makeWindow()
        w.services.menuEndTimeout = 0.2
        #expect(w.presentMenu(sample(), at: Point(x: Pixels(200), y: Pixels(300))))
        let open = try #require(w.services.menu)
        #expect(await waitUntil { open.isDisplayed })
        w.menuWillEnd(open, animator: DeadAnimator())
        #expect(await waitUntil { !answers.events.isEmpty })
        try? await Task.sleep(nanoseconds: 400_000_000)
        #expect(answers.events == [MenuActionEvent(menu: 7, item: nil)], "\(answers.events)")
        w.closeOpenMenu(answering: false)
    }

    /// **A scene going to the background closes the menu and tells the core.** Mutation: no close in `applyScenePhase`.
    @Test func aSceneInTheBackgroundAnswersNil() async throws {
        let (w, answers) = try makeWindow()
        #expect(w.presentMenu(sample(), at: Point(x: Pixels(200), y: Pixels(300))))
        let open = try #require(w.services.menu)
        #expect(await waitUntil { open.isDisplayed })
        w.applyScenePhase(.background)
        #expect(await waitUntil { !answers.events.isEmpty })
        try? await Task.sleep(nanoseconds: 500_000_000)
        #expect(answers.events == [MenuActionEvent(menu: 7, item: nil)], "\(answers.events)")
        #expect(w.services.menu == nil)
    }

    /// **A menu that does not display is presented once more, then answered nil**, so the session cannot stay open. An empty
    /// `UIMenu` never displays. Mutation: no timeout answer.
    @Test func aMenuThatDoesNotDisplayAnswersNil() async throws {
        let (w, answers) = try makeWindow()
        w.services.menuDisplayTimeout = 0.2
        #expect(w.presentMenu(PlatformMenu(token: 9, items: []), at: Point(x: Pixels(200), y: Pixels(300))))
        let open = try #require(w.services.menu)
        #expect(await waitUntil { !answers.events.isEmpty })
        #expect(open.wasRetried, "it was tried a second time first")
        try? await Task.sleep(nanoseconds: 500_000_000)
        #expect(answers.events == [MenuActionEvent(menu: 9, item: nil)], "\(answers.events)")
        #expect(w.services.menu == nil && open.anchor.superview == nil)
    }

    /// **While a finger is down the retry waits for it to lift.** Mutation: the live-touch check dropped.
    @Test func theRetryWaitsForTheTouchToEnd() async throws {
        let (w, answers) = try makeWindow()
        w.services.menuDisplayTimeout = 0.2
        #expect(w.presentMenu(PlatformMenu(token: 9, items: []), at: Point(x: Pixels(200), y: Pixels(300))))
        let open = try #require(w.services.menu)
        // The timeout passes with no retry while a touch is live; the touch's end then retries and, with it still undisplayed,
        // the next check answers.
        w.hostView.simulateLiveTouchForTesting(true)
        try? await Task.sleep(nanoseconds: 600_000_000)
        #expect(!open.wasRetried && answers.events.isEmpty, "waited: retried \(open.wasRetried), \(answers.events)")
        w.hostView.simulateLiveTouchForTesting(false)
        #expect(await waitUntil { !answers.events.isEmpty })
        #expect(open.wasRetried)
    }
}
#endif
