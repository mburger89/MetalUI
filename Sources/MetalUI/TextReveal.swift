import MetalUICore
import MetalUIPlatform

// iOS stage 2, Task 10 (`UT-I`, record 520): reveal and dismissal. A hosted window keeps the focused text in view: after focus or the
// caret moves, and while the keyboard rises, the innermost vertical scroller round it scrolls (probe `IOS-P7`); a single-line field's
// Return ends editing (probe `IOS-P4`, `P5`). The drag's side is `ScrollDismissal.swift`. A window with no host does none of this: each
// entry starts with one optional check.

/// Why a reveal is asked for (H12, H13).
enum TextRevealReason: Equatable {
    case caretMoved, focusMoved
}

/// What a hosted window keeps for revealing text and for dismissing the keyboard by a drag (`nil` on `TextInputRuntime` until needed).
struct TextRevealRequest {
    /// A reveal is waiting for the frame that shows what moved.
    var pending = false
    /// The field it is for.
    var field: GlobalElementID?
    /// The focus the last `.focusMoved` saw: the focus is assigned again every frame, and only a change asks for a reveal.
    var focusSeen: GlobalElementID?
    /// `framesDrawn` when it was asked: it is served after a later frame.
    var askedAtFrame = 0
    /// The frame it was last served at: once a frame.
    var servedAtFrame = -1
    /// Frames waited for a client or a caret that was not laid out.
    var attempts = 0
    /// A finger took the scroller: nothing is served until the next edit or focus change.
    var cancelled = false
    /// The keyboard's height at the last tick: a change while text is focused asks for a reveal.
    var seenKeyboardHeight = 0.0
    /// The field's top, and how far the last serve asked to move it: a serve that moved nothing found an end and stops.
    var lastFieldTop: Double?
    var lastAsked = 0.0
    /// The dismissal mode each scroller wrote in its last prepaint (`ScrollDismissal.swift`); absent is `.automatic`.
    var dismissModes: [GlobalElementID: ScrollDismissesKeyboardMode.Kind] = [:]
    /// The drag in flight that may dismiss the keyboard.
    var drag: KeyboardDrag?
}

extension TextRevealRequest {
    /// How far above the keyboard's top a field behind it is scrolled to: `IOS-P7` rows: row 10 landed 112 points above the top (one
    /// measurement; no other offset was seen, the content's end limits the rest).
    static let marginAboveKeyboard = 112.0
    /// The time a reveal glides, in seconds. `IOS-P7` did not measure it; the keyboard's own rise is about this long.
    static let glideDuration = 0.25
}

extension Window {
    /// Notes that the caret or the focus moved while text is hosted (H12, H13): asks for a reveal, served after the frame that shows
    /// the result. A new edit or focus ends a drag's cancel.
    func noteTextReveal(_ reason: TextRevealReason) {
        guard let runtime = stateTable.textInput else { return }
        if reason == .focusMoved {
            if runtime.reveal?.focusSeen == focusedElement && (runtime.reveal != nil || focusedElement == nil) { return }
            if runtime.reveal == nil { runtime.reveal = TextRevealRequest() }
            runtime.reveal?.focusSeen = focusedElement
        }
        guard let id = focusedElement else {
            runtime.reveal?.pending = false
            return
        }
        var request = runtime.reveal ?? TextRevealRequest()
        request.pending = true
        request.field = id
        request.askedAtFrame = framesDrawn
        request.attempts = 0
        request.cancelled = false
        request.lastFieldTop = nil
        request.lastAsked = 0
        runtime.reveal = request
        setNeedsRedraw()
    }

    /// The innermost vertical scroller round the field `id` that has room to scroll, found as `keyScrollTarget()` finds it.
    private func revealScroller(of id: GlobalElementID) -> Hitbox? {
        for ancestor in focusChain {
            if let box = lastHitboxes.last(where: { $0.id == ancestor && $0.scroll == .vertical && $0.scrollTakes.contains(.vertical) }) {
                return box
            }
        }
        return nil
    }

    /// Serves a waiting reveal, at each tick (H2).
    func advanceTextReveal(to time: Double) {
        guard let runtime = stateTable.textInput else { return }
        let overlap = runtime.overlap
        if runtime.reveal == nil && overlap.height.value == 0 { return }
        var request = runtime.reveal ?? TextRevealRequest()
        defer { runtime.reveal = request }
        if let id = focusedElement, Double(overlap.height.value) != request.seenKeyboardHeight {
            request.seenKeyboardHeight = Double(overlap.height.value)
            request.pending = true
            request.field = id
            request.askedAtFrame = framesDrawn
            request.attempts = 0
            request.lastFieldTop = nil
            request.lastAsked = 0
        } else if focusedElement == nil {
            request.seenKeyboardHeight = Double(overlap.height.value)
        }
        guard request.pending else { return }
        // A finger that took a scroller stops the reveal until the next edit or focus change.
        if let session = touchSession, session.state == .scrolling || session.state == .scrollingText {
            request.cancelled = true
        }
        if request.cancelled { request.pending = false; return }
        guard let id = request.field, focusedElement == id else { request.pending = false; return }
        // Served after a frame that shows the result, once a frame; until then the link keeps ticking.
        guard framesDrawn > request.askedAtFrame, framesDrawn > request.servedAtFrame else { setNeedsRedraw(); return }
        guard let region = revealScroller(of: id) else { request.pending = false; return }
        let state = stateTable.stored(region.id, as: ScrollState.self) ?? ScrollState()
        guard state.glide == nil else { setNeedsRedraw(); return }   // our own glide still runs: judge where it lands
        guard let client = runtime.client, runtime.clientField == id,
              let field = lastHitboxes.last(where: { $0.id == id && $0.handlers.textInput != nil }) else {
            request.attempts += 1
            if request.attempts > 2 { request.pending = false } else { setNeedsRedraw() }
            return
        }
        request.servedAtFrame = framesDrawn
        let delta = revealDelta(field: field.bounds, caret: client.caretRect(at: client.selection.upperBound),
                                scroller: region, overlap: overlap)
        guard let delta else {   // the caret is not laid out yet (a row made this update)
            request.attempts += 1
            if request.attempts > 2 { request.pending = false } else { setNeedsRedraw() }
            return
        }
        let top = Double(field.bounds.minY.value)
        if delta == 0 || (request.lastAsked != 0 && request.lastFieldTop.map({ abs($0 - top) < 0.5 }) == true) {
            request.pending = false   // in view, or at the end of the content, where it cannot go further
            return
        }
        request.lastFieldTop = top
        request.lastAsked = delta
        stateTable.withState(region.id, initial: ScrollState()) {
            let base = ScrollChrome.currentOffset($0, now: time)
            let target = max(0, base + delta)
            if overlap.isMoving {
                $0.offset = target   // follows the keyboard step by step
                $0.residue = 0
            } else {
                $0.glide = ScrollGlide(from: base, to: target, start: time,
                                       animation: .easeInOut(duration: TextRevealRequest.glideDuration))
            }
            $0.lastScrollTime = time
        }
        setNeedsRedraw()
    }

    /// How far, in points of scroll offset, the scroller must move to show the field (or, if the field is taller than the room, the
    /// caret line); 0 when it shows already; `nil` when a caret is needed and has no laid-out rect. `IOS-P7`: a field above the
    /// keyboard scrolls nothing; one behind it lands `marginAboveKeyboard` above the keyboard's top (the content's end limits it); one
    /// above the viewport lands at its top.
    func revealDelta(field: Bounds<Pixels>, caret: Bounds<Pixels>, scroller: Hitbox, overlap: KeyboardOverlap) -> Double? {
        let viewport = scroller.unclipped ?? scroller.bounds
        let viewTop = Double(viewport.minY.value)
        let keyboardTop = overlap.height.value > 0 ? Double(platformWindow.contentSize.height.value - overlap.height.value) : .infinity
        let viewBottom = min(Double(viewport.maxY.value), keyboardTop)
        let fieldTop = Double(field.minY.value), fieldBottom = Double(field.maxY.value)
        if fieldBottom - fieldTop <= viewBottom - viewTop {
            if fieldTop >= viewTop && fieldBottom <= viewBottom { return 0 }
            if fieldTop < viewTop { return fieldTop - viewTop }
            let line = keyboardTop.isFinite ? max(keyboardTop - TextRevealRequest.marginAboveKeyboard, viewTop + (fieldBottom - fieldTop))
                                            : viewBottom
            return fieldBottom - line
        }
        guard caret.size.height.value > 0 else { return nil }
        let caretTop = Double(caret.minY.value), caretBottom = Double(caret.maxY.value)
        if caretBottom > viewBottom { return caretBottom - viewBottom }
        if caretTop < viewTop { return caretTop - viewTop }
        return 0
    }

    /// After a single-line field's `onSubmit` (H10): ends editing if the focus is still `focusBefore` (`IOS-P4`: Return resigns the
    /// field unless the submit moved the focus). A vertical field gets here only for a hardware Return (`IOS-P5`).
    func endEditingAfterSubmit(focusBefore: GlobalElementID) {
        guard stateTable.textInput != nil, focusedElement == focusBefore else { return }
        focus(nil)
    }

    /// Whether the key being dispatched came through a call the host made: a software keyboard's Return, as opposed to a hardware
    /// key the host passed on. A vertical field's software Return is a line break, a hardware one submits (`IOS-P5`).
    var textKeyIsFromTheSoftwareKeyboard: Bool { stateTable.textInput?.isServingHost == true }
}
