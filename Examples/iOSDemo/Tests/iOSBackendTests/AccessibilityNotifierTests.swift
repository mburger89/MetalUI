#if os(iOS)
import Testing
import MetalUI
import MetalUIPlatform
import UIKit
@testable import MetalUIUIKit

@MainActor private final class StaticSignal: UIKitAccessibilityClientSignal {
    var isClientRunning = false
    func observe(_ handler: @escaping @MainActor () -> Void) {}
}

@MainActor private final class Clock {
    var time = 0.0
    private var timers: [(due: Double, work: @MainActor () -> Void)] = []

    func schedule(_ delay: Double, _ work: @escaping @MainActor () -> Void) { timers.append((time + delay, work)) }

    /// Moves to `target`, running the timers that fall due on the way, earliest first, each at its own time.
    func advance(to target: Double) {
        while let next = timers.enumerated().filter({ $0.element.due <= target }).min(by: { $0.element.due < $1.element.due }) {
            timers.remove(at: next.offset)
            time = max(time, next.element.due)
            next.element.work()
        }
        time = max(time, target)
    }
}

@MainActor private final class RecordingPoster: UIKitAccessibilityPosting {
    struct Post { var notification: UIAccessibility.Notification; var argument: Any?; var time: Double }
    let clock: Clock
    var posts: [Post] = []
    init(clock: Clock) { self.clock = clock }
    func post(_ notification: UIAccessibility.Notification, _ argument: Any?) {
        posts.append(Post(notification: notification, argument: argument, time: clock.time))
    }
    var layoutPosts: [Post] { posts.filter { $0.notification == .layoutChanged } }
    var screenPosts: [Post] { posts.filter { $0.notification == .screenChanged } }
}

private typealias Item = UIKitAccessibilityTestItem

private func bounds(_ x: Float, _ y: Float, _ w: Float, _ h: Float) -> Bounds<Pixels> {
    Bounds(origin: Point(x: Pixels(x), y: Pixels(y)), size: Size(width: Pixels(w), height: Pixels(h)))
}

private func node(_ name: String) -> AccessibilityNodeID { AccessibilityNodeID(name) }

/// A tree of the given `(name, role, label)` roots, each a leaf at `x`.
private func tree(_ roots: [(String, AccessibilityRole, String)], x: Float = 0, focused: String? = nil) -> AccessibilityTree {
    var nodes: [AccessibilityNodeID: AccessibilityNode] = [:]
    var geometry: [AccessibilityNodeID: AccessibilityGeometry] = [:]
    for (name, role, label) in roots {
        nodes[node(name)] = AccessibilityNode(role: role, label: label)
        geometry[node(name)] = AccessibilityGeometry(frame: bounds(x, 0, 10, 10), visibleFrame: bounds(x, 0, 10, 10))
    }
    return AccessibilityTree(roots: roots.map { node($0.0) }, nodes: nodes, geometry: geometry, focused: focused.map(node))
}

private func page(_ names: [String], x: Float = 0, label: String = "") -> AccessibilityTree {
    tree(names.map { ($0, .button, label.isEmpty ? $0 : label) }, x: x)
}

@MainActor private struct Rig {
    let clock = Clock()
    let poster: RecordingPoster
    let bridge: UIKitAccessibilityBridge

    init() throws {
        poster = RecordingPoster(clock: clock)
        let window = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 2)
        bridge = UIKitAccessibilityBridge(hostView: window.hostView, signal: StaticSignal(), poster: poster)
        window.hostView.accessibilityBridge = bridge
        let clock = clock
        bridge.notifier.now = { clock.time }
        bridge.notifier.after = { clock.schedule($0, $1) }
        bridge.onRequest = { _ in true }
    }

    /// A client has read and the first tree is out: the state a running app is in.
    func announced(_ first: AccessibilityTree = page(["a"])) {
        bridge.clientDidRead()
        bridge.publish(first)
        poster.posts.removeAll()
    }
}

@Suite @MainActor struct AccessibilityNotifierTests {
    /// **The first tree after activation is a screen change; before activation nothing is posted (`UV-E`).**
    /// Mutation: post `.layoutChanged` for it.
    @Test func theFirstTreeIsAScreenChange() throws {
        let rig = try Rig()
        rig.bridge.publish(page(["a"]))
        rig.bridge.publish(page(["a", "b"]))
        #expect(rig.poster.posts.isEmpty, "no client yet")
        rig.bridge.clientDidRead()
        rig.bridge.publish(page(["a", "b", "c"]))
        #expect(rig.poster.posts.count == 1)
        #expect(rig.poster.screenPosts.count == 1)
        #expect(rig.poster.posts[0].argument == nil)
        let empty = try Rig()
        empty.bridge.clientDidRead()
        empty.bridge.publish(AccessibilityTree.empty)
        #expect(empty.poster.posts.isEmpty, "an empty tree is not announced")
    }

    /// **A menu, alert or sheet appearing, changing or going is a screen change.** Mutation: drop the modal comparison
    /// (a menu then reads as a layout change at best).
    @Test func aMenuAnAlertOrASheetComingAndGoingIsAScreenChange() throws {
        let rig = try Rig()
        rig.announced(page(["main"]))
        func expectScreenChange(_ next: AccessibilityTree, _ what: String) {
            rig.clock.advance(to: rig.clock.time + 10)
            rig.bridge.clientDidRead()
            rig.bridge.publish(next)
            #expect(rig.poster.screenPosts.count == 1, "\(what)")
            #expect(rig.poster.layoutPosts.isEmpty, "\(what)")
            rig.poster.posts.removeAll()
        }
        func over(_ role: AccessibilityRole, _ name: String) -> AccessibilityTree {
            tree([("main", .button, "main"), (name, role, name)])
        }
        expectScreenChange(over(.menu, "menu"), "menu appears")
        expectScreenChange(page(["main"]), "menu goes")
        expectScreenChange(over(.alert, "alert"), "alert appears")
        expectScreenChange(over(.menu, "menu"), "alert becomes a menu")
        expectScreenChange(tree([("sheet", .sheet, "sheet")]), "a sheet is the only root")
        expectScreenChange(page(["main"]), "sheet goes")
    }

    /// **Structure changes while a client reads are rate limited, and the last is told.** 60 publishes in one second post at
    /// most 3 layout changes, the last after the last publish; then silence. Mutations: no limit (60 posts); no trailing post
    /// (the last post is before the last publish).
    @Test func structuralChangesAreRateLimitedAndTheLastIsTold() throws {
        let rig = try Rig()
        rig.announced()
        var lastPublish = 0.0
        for step in 1...60 {
            rig.clock.advance(to: Double(step) / 60)
            rig.bridge.clientDidRead()
            rig.bridge.publish(page((0...step).map { "n\($0)" }))
            lastPublish = rig.clock.time
        }
        rig.clock.advance(to: lastPublish + 0.6)
        #expect(rig.poster.layoutPosts.count <= 3)
        #expect(rig.poster.layoutPosts.count >= 2)
        let last = try #require(rig.poster.layoutPosts.last)
        #expect(last.time > lastPublish, "the last change is told after it happened")
        let told = rig.poster.posts.count
        rig.clock.advance(to: lastPublish + 10)
        #expect(rig.poster.posts.count == told, "silence after the last")
    }

    /// **Nothing is posted for a structural change nobody has read since the last post.** Mutation: drop the read flag.
    @Test func nothingIsPostedWhenNobodyReadSinceTheLastPost() throws {
        let rig = try Rig()
        rig.announced()
        rig.clock.advance(to: 5)
        rig.bridge.publish(page(["a", "b"]))
        #expect(rig.poster.posts.isEmpty, "no read since the screen change")
        rig.bridge.clientDidRead()
        rig.clock.advance(to: 6)
        rig.bridge.publish(page(["a", "b", "c"]))
        #expect(rig.poster.layoutPosts.count == 1)
        rig.clock.advance(to: 20)
        rig.bridge.publish(page(["a", "b", "c", "d"]))
        #expect(rig.poster.layoutPosts.count == 1, "the post used the read")
    }

    /// **Moving or relabelling posts nothing: elements are live.** Mutation: treat a label change as structure.
    @Test func movingOrRelabellingPostsNothing() throws {
        let rig = try Rig()
        rig.announced()
        rig.bridge.clientDidRead()
        rig.clock.advance(to: 5)
        rig.bridge.publish(page(["a"], x: 30))
        rig.bridge.publish(page(["a"], x: 30, label: "renamed"))
        var valued = page(["a"], x: 30, label: "renamed")
        valued.nodes[node("a")]?.value = "42"
        rig.bridge.publish(valued)
        rig.clock.advance(to: 30)
        #expect(rig.poster.posts.isEmpty)
    }

    /// **A page scroll says where the scroller is once the frame is drawn, also when only geometry changed.**
    /// Mutation: post from `pageDidScroll` itself.
    @Test func aPageScrollSaysWhereItIsOnceTheFrameIsDrawn() throws {
        let rig = try Rig()
        rig.announced()
        rig.bridge.testOnScroll { _ in (offset: 800, viewport: 800, content: 2400) }
        #expect(rig.bridge.scroll(nil, .down))
        #expect(rig.poster.posts.isEmpty, "not before the publish")
        rig.bridge.publish(page(["a"], x: 5))   // geometry only
        #expect(rig.poster.posts.count == 1)
        #expect(rig.poster.posts[0].notification == .pageScrolled)
        #expect(rig.poster.posts[0].argument as? String == "Page 2 of 3")
        rig.bridge.publish(page(["a"], x: 9))
        #expect(rig.poster.posts.count == 1, "once")
        // And with a structural change in the same frame.
        rig.bridge.testOnScroll { _ in (offset: 1600, viewport: 800, content: 2400) }
        #expect(rig.bridge.scroll(nil, .down))
        rig.bridge.clientDidRead()
        rig.bridge.publish(page(["a", "b"]))
        #expect(rig.poster.posts.map(\.notification) == [.pageScrolled, .pageScrolled])
        #expect(rig.poster.posts[1].argument as? String == "Page 3 of 3")
    }

    /// **A reveal asks for a layout check after the next publish, under the same limit.** Mutation: `revealDidScroll` does nothing.
    @Test func aRevealAsksForALayoutCheck() throws {
        let rig = try Rig()
        rig.announced()
        rig.bridge.testOnScroll { _ in (offset: 0, viewport: 800, content: 800) }
        rig.clock.advance(to: 10)
        rig.bridge.testReveal("a")
        #expect(rig.poster.posts.isEmpty)
        rig.bridge.publish(page(["a"], x: 5))
        #expect(rig.poster.layoutPosts.count == 1, "with no read, a reveal still asks")
        rig.clock.advance(to: 10.1)
        rig.bridge.testReveal("a")
        rig.bridge.publish(page(["a"], x: 9))
        #expect(rig.poster.layoutPosts.count == 1, "inside the interval")
        rig.clock.advance(to: 10.6)
        #expect(rig.poster.layoutPosts.count == 2, "at its end")
        rig.bridge.testOnScroll { _ in nil }
        rig.clock.advance(to: 20)
        rig.bridge.testReveal("a")
        rig.bridge.publish(page(["a"], x: 12))
        #expect(rig.poster.layoutPosts.count == 2, "a reveal that moved nothing")
    }

    /// **Keyboard focus moving to a text field moves the cursor to it; not for a button and not when the client asked.**
    /// Mutation: make `clientAskedForFocus` do nothing.
    @Test func focusMovingToAFieldMovesTheCursor() throws {
        let rig = try Rig()
        let base = tree([("field", .textField, "Name"), ("go", .button, "Go")])
        rig.announced(base)
        Item.install(["field": .element("Name"), "go": .element("Go")], roots: ["field", "go"], tree: base, on: rig.bridge)

        func focus(_ name: String?, asked: String? = nil) {
            let new = tree([("field", .textField, "Name"), ("go", .button, "Go")], focused: name)
            Item.install(["field": .element("Name"), "go": .element("Go")], roots: ["field", "go"], tree: new, on: rig.bridge)
            if let asked { rig.bridge.notifier.clientAskedForFocus(node(asked)) }
            rig.bridge.notifier.treeDidChange(from: base, to: new, bridge: rig.bridge)
        }
        focus("go")
        #expect(rig.poster.posts.isEmpty, "a button")
        focus("field", asked: "field")
        #expect(rig.poster.posts.isEmpty, "VoiceOver asked")
        focus("field")
        #expect(rig.poster.posts.count == 1)
        #expect(rig.poster.posts[0].notification == .layoutChanged)
        #expect(isSame(rig.poster.posts[0].argument as AnyObject, rig.bridge.testElement("field")))
    }

    /// **A cursor move to a text field counts toward the 0.5 s layout limit (Task 6, note 7).** It is a `.layoutChanged` post; a
    /// structural change just after it would speak over the field being announced, so it waits for the interval's end like any
    /// second layout post. The move itself is never held. Mutation: leave the limit alone for it (the change posts at once).
    @Test func aCursorMoveToAFieldCountsTowardTheLayoutLimit() throws {
        let rig = try Rig()
        rig.announced(tree([("field", .textField, "Name"), ("go", .button, "Go")]))
        rig.clock.advance(to: 10)
        rig.bridge.clientDidRead()
        rig.bridge.publish(tree([("field", .textField, "Name"), ("go", .button, "Go")], focused: "field"))
        #expect(rig.poster.layoutPosts.count == 1, "the move is posted at once")
        #expect(isSame(rig.poster.layoutPosts[0].argument as AnyObject, rig.bridge.testElement("field")))
        rig.clock.advance(to: 10.1)
        rig.bridge.clientDidRead()
        rig.bridge.publish(tree([("field", .textField, "Name"), ("go", .button, "Go"), ("new", .button, "New")], focused: "field"))
        #expect(rig.poster.layoutPosts.count == 1, "a change 0.1 s later waits")
        rig.clock.advance(to: 10.5)
        #expect(rig.poster.layoutPosts.count == 2 && rig.poster.layoutPosts[1].argument == nil, "and is told at the end of the interval")
        #expect(rig.poster.layoutPosts[1].time == 10.5)
    }

    /// **When a menu, alert or sheet goes, the screen change names the element the cursor was on when it came up (Task 6).** Real
    /// VoiceOver took the cursor to the top of the page after a sheet closed; a user who opened the sheet from a button wants that
    /// button. The cursor moving inside the modal does not change the target; a modal that goes with the cursor never having been
    /// on the page is the plain screen change. Mutation: post `nil` (the first assertion).
    @Test func aModalGoingReturnsTheCursorToWhatOpenedIt() throws {
        let main = tree([("main", .button, "main"), ("other", .button, "other")])
        let over = tree([("main", .button, "main"), ("other", .button, "other"), ("sheet", .sheet, "sheet")])
        let items: [String: UIKitAccessibilityTestItem] = ["main": .element("main"), "other": .element("other"), "sheet": .element("sheet")]
        func change(_ rig: Rig, from old: AccessibilityTree, to new: AccessibilityTree, roots: [String]) {
            rig.clock.advance(to: rig.clock.time + 10)
            rig.bridge.clientDidRead()
            Item.install(items, roots: roots, tree: new, on: rig.bridge)
            rig.bridge.notifier.treeDidChange(from: old, to: new, bridge: rig.bridge)
        }
        let rig = try Rig()
        rig.announced(main)
        Item.install(items, roots: ["main", "other"], tree: main, on: rig.bridge)
        rig.bridge.testElement("other").accessibilityElementDidBecomeFocused()
        change(rig, from: main, to: over, roots: ["main", "other", "sheet"])
        #expect(rig.poster.screenPosts.count == 1 && rig.poster.screenPosts[0].argument == nil, "coming up: the plain screen change")
        rig.bridge.testElement("sheet").accessibilityElementDidBecomeFocused()
        change(rig, from: over, to: main, roots: ["main", "other"])
        #expect(rig.poster.screenPosts.count == 2)
        #expect(isSame(rig.poster.screenPosts[1].argument as AnyObject, rig.bridge.testElement("other")), "going: the element it came from")
        // The cursor nowhere on the page: nothing is named.
        let fresh = try Rig()
        fresh.announced(main)
        change(fresh, from: main, to: over, roots: ["main", "other", "sheet"])
        change(fresh, from: over, to: main, roots: ["main", "other"])
        #expect(fresh.poster.screenPosts.count == 2 && fresh.poster.screenPosts[1].argument == nil)
    }

    /// **UIKit's three-finger directions become sides of the content, and a direction with no scroll answers `false`.**
    /// Mutation: swap left and right.
    @Test func theBridgeTurnsFingersIntoSides() throws {
        let rig = try Rig()
        rig.announced()
        var asked: [UIKitAccessibilityTestScroll] = []
        var answers: Set<Int> = []   // which sides (by index) scroll
        rig.bridge.testOnScroll { request in
            asked.append(request)
            guard case .page(_, let side) = request else { return nil }
            let index = [UIKitAccessibilityTestScroll.Side.below, .above, .right, .left].firstIndex(of: side) ?? 0
            return answers.contains(index) ? (offset: 10, viewport: 10, content: 20) : nil
        }
        func ask(_ direction: UIAccessibilityScrollDirection, scrolling: Set<Int>, name: String? = nil) -> Bool {
            asked = []
            answers = scrolling
            return rig.bridge.testScroll(name, direction)
        }
        #expect(ask(.down, scrolling: [0]))
        #expect(asked == [.page(nil, .below)])
        #expect(ask(.up, scrolling: [1], name: "a"))
        #expect(asked == [.page("a", .above)])
        #expect(ask(.left, scrolling: [2]))
        #expect(asked == [.page(nil, .right)], "fingers left want the content to the right")
        #expect(ask(.right, scrolling: [3]))
        #expect(asked == [.page(nil, .left)])
        #expect(ask(.next, scrolling: [2]))
        #expect(asked == [.page(nil, .below), .page(nil, .right)])
        #expect(ask(.previous, scrolling: [3]))
        #expect(asked == [.page(nil, .above), .page(nil, .left)])
        rig.bridge.publish(page(["a"], x: 2))   // delivers the pending page
        rig.poster.posts.removeAll()
        #expect(!ask(.down, scrolling: []))
        #expect(rig.poster.posts.isEmpty)
        rig.bridge.publish(page(["a"], x: 4))
        #expect(rig.poster.posts.isEmpty, "a scroll that did not happen says nothing")
    }
}
#endif
