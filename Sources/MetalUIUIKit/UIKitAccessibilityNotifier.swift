#if canImport(UIKit)
import UIKit
import QuartzCore
import MetalUICore
import MetalUIPlatform

/// Decides what to post after a publish (`UV-E`): at most one of a screen change, a page status, a cursor move to a text field
/// and a layout change, in that order. Label and value changes post nothing; elements are live.
@MainActor
final class UIKitAccessibilityNotifier {
    var now: () -> Double = { CACurrentMediaTime() }
    var after: (Double, @escaping @MainActor () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { work() } }
    }
    /// The least time between two layout posts; a streaming transcript changes structure on every frame. A choice, not a measurement.
    static let layoutInterval = 0.5

    private let poster: any UIKitAccessibilityPosting
    private var hasAnnouncedTree = false
    private var hasReadSincePost = false
    private var pendingPage: AccessibilityScrollStatus?
    private var pendingReveal = false
    private var askedForFocus: AccessibilityNodeID?
    private var lastLayoutPost: Double?
    private var layoutIsWaiting = false
    private var timerGeneration = 0
    /// Where VoiceOver's cursor last arrived, and where it was when a menu, alert or sheet came up: the element a screen change
    /// back from it names, so the cursor returns to what opened it (Task 6) and not to the top of the page.
    private var cursor: TouchAccessibilityKey?
    private var returnTarget: TouchAccessibilityKey?

    /// VoiceOver's cursor arrived at an element.
    func cursorDidArrive(at key: TouchAccessibilityKey) { cursor = key }

    init(poster: any UIKitAccessibilityPosting) { self.poster = poster }

    /// A client read the elements: a later structural change is worth telling.
    func clientDidRead() { hasReadSincePost = true }

    func treeDidChange(from old: AccessibilityTree, to new: AccessibilityTree, bridge: UIKitAccessibilityBridge) {
        guard bridge.isActive else { return }
        let firstTree = !hasAnnouncedTree && !new.roots.isEmpty
        if firstTree { hasAnnouncedTree = true }
        let asked = askedForFocus
        askedForFocus = nil
        if firstTree || Self.modalChanged(from: old, to: new) {
            let before = Self.modalRoot(old), after = Self.modalRoot(new)
            if before == nil, after != nil, let cursor, old.nodes[cursor.id] != nil { returnTarget = cursor }
            var argument: Any?
            if before != nil, after == nil, let target = returnTarget, new.nodes[target.id] != nil,
               bridge.map.item(target)?.isElement == true {
                argument = bridge.object(for: target)
            }
            if after == nil { returnTarget = nil }
            post(.screenChanged, argument, resetsLimit: true)
            return
        }
        if postPendingPage() { return }
        if new.focused != old.focused, let focused = new.focused, focused != asked, Self.isText(new.nodes[focused]),
           let key = bridge.map.element(for: focused) {
            post(.layoutChanged, bridge.object(for: key), resetsLimit: true)
            return
        }
        let structural = AccessibilityTreeChanges(from: old, to: new).structureChanged
        if (structural && hasReadSincePost) || pendingReveal { requestLayoutPost() }
    }

    /// After a publish that only moved things: a pending page or reveal.
    func geometryDidChange() {
        if postPendingPage() { return }
        if pendingReveal { requestLayoutPost() }
    }

    /// The object for the focused field changed hands (the text input view took or gave back the field, `UV-F`): a focus move,
    /// told at once and counted toward the layout limit like the move to a field.
    func textObjectDidChange(to object: AnyObject) {
        post(.layoutChanged, object, resetsLimit: true)
    }

    /// Posts at the next publish.
    func pageDidScroll(_ status: AccessibilityScrollStatus) { pendingPage = status }

    /// A reveal moved something: a layout check follows the next publish, under the limit.
    func revealDidScroll() { pendingReveal = true }

    /// VoiceOver itself asked for this node's focus, so the cursor is already there.
    func clientAskedForFocus(_ id: AccessibilityNodeID) { askedForFocus = id }

    // MARK: Posting

    private func postPendingPage() -> Bool {
        guard let status = pendingPage else { return false }
        pendingPage = nil
        post(.pageScrolled, "Page \(status.page) of \(status.pageCount)", resetsLimit: false)
        return true
    }

    /// Any post replaces a waiting layout post; a screen change also restarts the interval.
    private func post(_ notification: UIAccessibility.Notification, _ argument: Any?, resetsLimit: Bool) {
        cancelWaiting()
        hasReadSincePost = false
        pendingReveal = false
        if resetsLimit { lastLayoutPost = now() }
        UIKitAccessibilityTrace.log("POST \(UIKitAccessibilityTrace.name(notification)) \(argument.map { "\($0)" } ?? "nil")")
        poster.post(notification, argument)
    }

    /// At once when none was posted in the last interval, else once at its end.
    private func requestLayoutPost() {
        let time = now()
        if let last = lastLayoutPost, time - last < Self.layoutInterval {
            guard !layoutIsWaiting else { return }
            layoutIsWaiting = true
            timerGeneration += 1
            let generation = timerGeneration
            after(last + Self.layoutInterval - time) { [weak self] in
                guard let self, self.layoutIsWaiting, self.timerGeneration == generation else { return }
                self.layoutIsWaiting = false
                self.lastLayoutPost = self.now()
                self.post(.layoutChanged, nil, resetsLimit: false)
            }
            return
        }
        lastLayoutPost = time
        post(.layoutChanged, nil, resetsLimit: false)
    }

    private func cancelWaiting() {
        layoutIsWaiting = false
        timerGeneration += 1
    }

    // MARK: Rules

    private static func isText(_ node: AccessibilityNode?) -> Bool {
        guard let role = node?.role else { return false }
        return role == .textField || role == .secureTextField || role == .textArea
    }

    /// The root that hides the rest: a menu, alert or sheet drawn over the window.
    private static func modalRoot(_ tree: AccessibilityTree) -> AccessibilityNodeID? {
        guard let last = tree.roots.last, let role = tree.nodes[last]?.role else { return nil }
        return role == .menu || role == .alert || role == .sheet ? last : nil
    }

    /// A modal root appeared, changed or went, or the only root became another.
    private static func modalChanged(from old: AccessibilityTree, to new: AccessibilityTree) -> Bool {
        if modalRoot(old) != modalRoot(new) { return true }
        return old.roots.count == 1 && new.roots.count == 1 && old.roots != new.roots
    }
}
#endif
