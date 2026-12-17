#if canImport(UIKit)
import UIKit
import MetalUICore
import MetalUIPlatform

// Native menus on UIKit (ruling `UC-D`): `presentMenu` answers `true`, so `Menu`, `contextMenu`, a menu `Picker` and a text
// selection's menu all become a `UIMenu`. It is shown from a hidden `UIButton` with `showsMenuAsPrimaryAction`, opened by
// `performPrimaryAction()` (probe `uikit-ios-menu.swift`, `IOS-M1` to `M9`): that opens from a hidden button that takes no
// touches, in the anchor's rectangle (a pull-down's button, or a 1 x 1 point that centres a context menu), and reports display
// and end. The choice comes back as `InputEvent.menuAction`, as from AppKit (`MN-C` item 4).

/// The button a menu is presented from. It has no picture and takes no touch; it only reports what UIKit does with its menu.
final class UIKitMenuAnchor: UIButton {
    /// UIKit is showing the menu.
    var onDisplay: (@MainActor () -> Void)?
    /// UIKit is ending the menu (a choice, a tap outside, a dismissal or this button leaving its window), with the
    /// animator whose completion is when the menu is gone.
    var onEnd: (@MainActor ((any UIContextMenuInteractionAnimating)?) -> Void)?

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         willDisplayMenuFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        onDisplay?()
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         willEndFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        onEnd?(animator)
    }
}

/// A menu `UIKitWindow` presented and has not yet answered (`UC-D`), kept in `UIKitServiceState.menu`. The window's
/// menu tokens are counted apart from alerts' and dialogs', so it is held on its own.
@MainActor
final class UIKitOpenMenu {
    /// `PlatformMenu.token`, which the answer names.
    let token: Int
    let anchor: UIKitMenuAnchor
    /// Whether UIKit has reported the menu displayed.
    var isDisplayed = false
    /// Whether the menu was presented a second time (the first did not display by the end of the touch).
    var wasRetried = false
    /// Set when the core asked for the dismissal: nothing is answered.
    var isSuppressed = false
    /// Set once UIKit's end of the menu has been handled (its animation completed, or the fallback ran first).
    var hasEnded = false

    init(token: Int, anchor: UIKitMenuAnchor) {
        self.token = token
        self.anchor = anchor
    }
}

/// The pure part: the `UIMenu` for a `PlatformMenu`'s items, so a test can read it without showing it. Separators split the
/// items into inline groups, submenus nest, and `choose` is called with a chosen item's id.
@MainActor
func makeUIMenu(_ menu: PlatformMenu, choose: @escaping @MainActor (Int) -> Void) -> UIMenu {
    UIMenu(title: menu.title, children: uiMenuElements(menu.items, disabled: false, choose: choose))
}

@MainActor
private func uiMenuElements(_ items: [PlatformMenuItem], disabled: Bool,
                            choose: @escaping @MainActor (Int) -> Void) -> [UIMenuElement] {
    var groups: [[UIMenuElement]] = [[]]
    for item in items {
        switch item.kind {
        case .separator:
            if !groups[groups.count - 1].isEmpty { groups.append([]) }
        case .action:
            groups[groups.count - 1].append(uiAction(item, disabled: disabled, choose: choose))
        case .submenu(let children):
            // UIKit has no disabled submenu: every item inside one is disabled instead.
            groups[groups.count - 1].append(UIMenu(title: item.title, image: uiImage(item.image),
                                                   children: uiMenuElements(children, disabled: disabled || !item.isEnabled,
                                                                            choose: choose)))
        }
    }
    groups = groups.filter { !$0.isEmpty }
    // One group is the items themselves; several are inline groups, which iOS draws with a thicker rule between them.
    if groups.count <= 1 { return groups.first ?? [] }
    return groups.map { UIMenu(title: "", options: .displayInline, children: $0) }
}

@MainActor
private func uiAction(_ item: PlatformMenuItem, disabled: Bool, choose: @escaping @MainActor (Int) -> Void) -> UIAction {
    let id = item.id
    let action = UIAction(title: item.title, subtitle: item.help, image: uiImage(item.image),
                          identifier: nil, discoverabilityTitle: nil, attributes: [],
                          state: item.isOn ? .on : .off) { _ in
        MainActor.assumeIsolated { choose(id) }
    }
    // iOS has no standard commands (Cut, Hide, Quit): such an item is shown disabled.
    if disabled || !item.isEnabled || item.standardAction != nil { action.attributes.insert(.disabled) }
    if item.isDestructive { action.attributes.insert(.destructive) }
    action.accessibilityIdentifier = item.accessibilityIdentifier
    return action
}

private func uiImage(_ image: PlatformMenuImage?) -> UIImage? {
    guard let image, let symbol = UIImage(systemName: image.symbol) else { return nil }
    guard let tint = image.tint else { return symbol }
    let color = UIColor(red: CGFloat(tint.r), green: CGFloat(tint.g), blue: CGFloat(tint.b), alpha: CGFloat(tint.a))
    return symbol.withTintColor(color, renderingMode: .alwaysOriginal)
}

extension UIKitWindow {
    /// Shows `menu` natively and answers `true`; `false` while the view is in no window (the core then draws it). It
    /// replaces an open menu without answering that one.
    func presentMenu(_ menu: PlatformMenu, at position: Point<Pixels>) -> Bool {
        guard hostView.window != nil else { return false }
        closeOpenMenu(answering: false)
        let anchor = UIKitMenuAnchor()
        let x = CGFloat(position.x.value), y = CGFloat(position.y.value)
        if let top = menu.anchorTop, let width = menu.anchorWidth {
            // A pull-down covers its button, as an iOS 26 menu does (`IOS-M1`).
            anchor.frame = CGRect(x: x, y: CGFloat(top), width: CGFloat(max(width, 1)), height: max(y - CGFloat(top), 1))
        } else {
            anchor.frame = CGRect(x: x, y: y, width: 1, height: 1)   // centres the menu on the point (`IOS-M4`)
        }
        let open = UIKitOpenMenu(token: menu.token, anchor: anchor)
        anchor.menu = makeUIMenu(menu) { [weak self, weak open] id in
            guard let self, let open else { return }
            self.answerMenu(open, item: id)
        }
        anchor.showsMenuAsPrimaryAction = true
        anchor.preferredMenuElementOrder = .fixed   // otherwise iOS reverses the items of a menu that opens upward (`IOS-M5`)
        anchor.isHidden = true
        anchor.isUserInteractionEnabled = false
        anchor.isAccessibilityElement = false
        anchor.onDisplay = { [weak open] in open?.isDisplayed = true }
        anchor.onEnd = { [weak self, weak open] animator in
            guard let self, let open else { return }
            self.menuWillEnd(open, animator: animator)
        }
        services.menu = open
        hostView.addSubview(anchor)
        if menu.anchorTop == nil, hostView.hasLiveTouches {
            UIImpactFeedbackGenerator(style: .light, view: hostView).impactOccurred()
        }
        anchor.performPrimaryAction()
        scheduleDisplayCheck(open)
        return true
    }

    /// The last touch ended: a menu that has not displayed (not measured whether UIKit shows one while the finger that
    /// opened it is still down, `UC-D`) is presented once more.
    func retryUndisplayedMenu() {
        guard let open = services.menu, !open.isDisplayed, !open.wasRetried else { return }
        open.wasRetried = true
        open.anchor.performPrimaryAction()
        scheduleDisplayCheck(open)
    }

    /// After `menuDisplayTimeout` a menu still not displayed is presented again if no finger is down and it has not been,
    /// else answered with no choice, so the session cannot stay open for ever.
    private func scheduleDisplayCheck(_ open: UIKitOpenMenu) {
        DispatchQueue.main.asyncAfter(deadline: .now() + services.menuDisplayTimeout) { [weak self, weak open] in
            MainActor.assumeIsolated {
                guard let self, let open, self.services.menu === open, !open.isDisplayed else { return }
                if self.hostView.hasLiveTouches { return }   // the touch's end retries
                if !open.wasRetried {
                    open.wasRetried = true
                    open.anchor.performPrimaryAction()
                    self.scheduleDisplayCheck(open)
                } else {
                    self.closeOpenMenu(answering: true)
                }
            }
        }
    }

    /// UIKit is ending the menu. A choice has its turn to arrive (its handler may run after this), so the answer with no
    /// choice waits for the menu to be gone and a moment more; a choice that came first answered already.
    func menuWillEnd(_ open: UIKitOpenMenu, animator: (any UIContextMenuInteractionAnimating)?) {
        let finish: @MainActor () -> Void = { [weak self, weak open] in
            guard let self, let open, !open.hasEnded else { return }
            open.hasEnded = true
            open.anchor.removeFromSuperview()
            DispatchQueue.main.asyncAfter(deadline: .now() + self.services.menuChoiceGrace) { [weak self, weak open] in
                MainActor.assumeIsolated {
                    guard let self, let open, self.services.menu === open else { return }
                    self.answerMenu(open, item: nil)
                }
            }
        }
        guard let animator else { return finish() }
        animator.addCompletion { MainActor.assumeIsolated { finish() } }
        // An animation that never completes (an app that is not drawing) must not hold the core's session open.
        DispatchQueue.main.asyncAfter(deadline: .now() + services.menuEndTimeout) {
            MainActor.assumeIsolated { finish() }
        }
    }

    /// Answers the menu once, with `item` or none, through the run loop as `answerPresentation` does, and forgets it.
    private func answerMenu(_ open: UIKitOpenMenu, item: Int?) {
        guard services.menu === open else { return }
        services.menu = nil
        let token = open.token
        guard !open.isSuppressed else { return }
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                _ = self?.onInput?(.menuAction(MenuActionEvent(menu: token, item: item)))
            }
        }
    }

    /// Closes the open menu: `answering` true tells the core it ended with no choice (the scene went to the background),
    /// false answers nothing (the core asked, or another menu replaces it).
    func closeOpenMenu(answering: Bool) {
        guard let open = services.menu else { return }
        if answering {
            answerMenu(open, item: nil)
        } else {
            open.isSuppressed = true
            services.menu = nil
        }
        if open.isDisplayed {
            open.anchor.contextMenuInteraction?.dismissMenu()   // the anchor leaves when UIKit reports the end
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak open] in
                MainActor.assumeIsolated { open?.anchor.removeFromSuperview() }
            }
        } else {
            open.anchor.removeFromSuperview()
        }
    }
}
#endif
