import MetalUICore
import MetalUIPlatform

// Page Up and Page Down in a focused single-line `TextField` reach the vertical scroller around it (record 456, `KF-AN`..`KF-AQ`), as
// SwiftUI's do (probe `docs/probes/swiftui-scroll-keys.swift`, `SK4`, `SK4b`). Nothing else pages: SwiftUI's ScrollView takes no key of its own
// (`SK1`..`SK3b`), so a focused scroller, a `Button`, a custom focusable view, Home, End, Space and every other key never scroll one.

extension ControlKeys {
    /// What a field's page keys are (`KF-AO`).
    enum ScrollKey: Equatable { case pageUp, pageDown }

    /// The key a single-line field hands the scroller around it (`KF-AO`): Page Up or Page Down with no modifier; every other key, Home, End and
    /// Space included, and any modifier declines it. Read first by `Window.dispatchScrollKey`, so any other key costs one comparison.
    static func scrollKey(_ event: KeyEvent) -> ScrollKey? {
        guard event.modifiers.isEmpty else { return nil }
        switch event.charactersIgnoringModifiers {
        case TextEditing.pageUp: return .pageUp
        case TextEditing.pageDown: return .pageDown
        default: return nil
        }
    }
}

extension ScrollChrome {
    /// The points a field's page key moves the scroller around it (`KF-AO`, probe `SK4b`): `viewport - 20` at viewports 100, 200, 400 and 333 (80,
    /// 180, 380, 313), never less than 1. Content margins are not taken off, as SwiftUI's are not on this path (`SK4b`: 180 in 200 with 40 each
    /// side), and the move is instant (`SK4b`).
    static func pageStep(viewport: Double) -> Double { max(1, viewport - pageOverlap) }

    /// What a page keeps of the page before it (`KF-AO`, probe `SK4b`).
    static let pageOverlap = 20.0
}

extension Window {
    /// The scroll region a field's page key moves (`KF-AN`), as an index into `lastHitboxes`, or `nil`. Needs the focus to be a single-line text
    /// field (`TextField`; not a `TextEditor`, a vertical field, a `CodeView` or any other focus: probe `SK2`, `SK3`, `SK5`); then the innermost
    /// scroller on its focus chain that scrolls vertically and whose content exceeds its viewport (`scrollTakes`: a scroller that fits passes the
    /// key on, a horizontal one is skipped). Counted in `scrollKeyLookups`, after the gate; runs at input time only.
    func keyScrollTarget() -> Int? {
        guard let focused = focusedElement, let target = lastFocusRegistry.textTarget(for: focused), target.lines == nil,
              target.codeSession == nil, target.external == nil else { return nil }
        scrollKeyLookups += 1
        func takes(_ box: Hitbox) -> Bool { box.scroll == .vertical && box.scrollTakes.contains(.vertical) }
        for id in focusChain {
            if let index = lastHitboxes.lastIndex(where: { $0.id == id && takes($0) }) { return index }
        }
        return nil
    }

    /// Page Up and Page Down in a focused single-line field scroll the scroller around it (`KF-AN`, `KF-AO`): after every key stage but Tab, so the
    /// field's own keys (it declines these), a keymap binding, `onKeyPress`, `onKey`, a clipboard handler, a shortcut and a command all take the key
    /// first. Instant, with no glide: the stored offset moves and prepaint clamps it (`XS-U`); a running `scrollTo` glide ends where it stands
    /// (`SP-F`). The key is claimed at either end of the content.
    func dispatchScrollKey(_ event: InputEvent) -> Bool {
        guard case .keyDown(let key) = event, let scrollKey = ControlKeys.scrollKey(key), !testingDisablesScrollKeys,
              let index = keyScrollTarget() else { return false }
        let region = lastHitboxes[index]
        stateTable.yieldTouchScroll(to: region.id, reportsPhase: true)   // `UK-E`: a key page ends a touch coast
        stateTable.withState(region.id, initial: ScrollState()) {
            guard $0.viewportExtent > 0 else { return }
            let base = ScrollChrome.currentOffset($0, now: key.timestamp)
            let step = ScrollChrome.pageStep(viewport: $0.viewportExtent)
            $0.offset = scrollKey == .pageDown ? base + step : max(0, base - step)
            $0.glide = nil
            $0.residue = 0
            $0.lastScrollTime = key.timestamp
        }
        stateTable.scrollPhases?.wheel(region.id, phase: .none, momentum: .none, moves: true, at: key.timestamp)   // `SP-R`: a notch's phases
        return true
    }
}
