import MetalUICore
import MetalUIPlatform
import MetalUIScene
import MetalUITextSystem

// iOS stage 2, `UT-A` (record 520): `Window`'s side of the text-input seam. Every entry point starts with one optional check of
// `stateTable.textInput` (or `joinedText`), so a window with no host pays nothing (`aWindowWithoutATextHostCostsWhatItDid`).

/// What a host was last told about the client: compared with a fresh reading to find what changed.
struct TextInputSnapshot: Equatable {
    var id: GlobalElementID?
    var length: Int
    /// Of the whole text up to `fullHashLimit` UTF-16 units; above it, of a window of text round the selection (a code view's document
    /// is never read whole per frame) with the length.
    var textHash: Int
    var selection: Range<Int>
    var marked: Range<Int>?
    var caret: Bounds<Pixels>
    var traits: TextInputTraits

    static let fullHashLimit = 4096
    static let windowRadius = 256

    @MainActor init(_ client: any TextInputClient, id: GlobalElementID?) {
        self.id = id
        let length = client.length
        self.length = length
        selection = client.selection
        marked = client.markedRange
        traits = client.traits
        caret = client.caretRect(at: selection.upperBound)
        if length <= Self.fullHashLimit {
            textHash = client.text(in: 0..<length).hashValue
        } else {
            let lower = max(0, selection.lowerBound - Self.windowRadius), upper = min(length, selection.upperBound + Self.windowRadius)
            textHash = client.text(in: lower..<upper).hashValue
        }
    }

    /// What differs from `old`.
    func changes(from old: TextInputSnapshot) -> TextInputChange {
        var change: TextInputChange = []
        if length != old.length || textHash != old.textHash { change.insert(.text) }
        if selection != old.selection { change.insert(.selection) }
        if marked != old.marked { change.insert(.marked) }
        if caret != old.caret { change.insert(.geometry) }
        if traits != old.traits { change.insert(.traits) }
        return change
    }
}

extension Window {
    /// Casts the platform window once (`UT-A`); makes the runtime only for a host that answers `hostsTextInput`, so AppKit, SDL and an
    /// unhosted headless window hold `nil` and every other hook returns at its first line.
    func installTextInputHost() {
        guard let host = platformWindow as? any TextInputHosting, host.hostsTextInput else { return }
        stateTable.textInput = TextInputRuntime(host: host, window: self)
        host.onKeyboardOverlapChange = { [weak self] in
            guard let self, let runtime = self.stateTable.textInput else { return }
            runtime.overlap = runtime.host.keyboardOverlap
            self.setNeedsRedraw()
        }
    }

    /// The kind of text the field `target` is: what decides whether the host needs a new client.
    func textInputKind(of target: TextInputTarget) -> TextInputKind {
        if target.external != nil { return .external }
        if target.codeSession != nil { return .code }
        if target.secure { return .secure }
        if target.verticalField { return .verticalField }
        return target.lines != nil ? .editor : .field
    }

    /// After each frame (H4): gives the host a new client when the focused id or kind changes (directly, with no `nil` between two
    /// fields), `nil` when nothing is focused, and otherwise sends the difference between a fresh snapshot and what it last saw. A
    /// change made inside a call the host made is recorded and not sent.
    func syncTextInputClient() {
        guard let runtime = stateTable.textInput else { return }
        guard let id = focusedElement, let target = lastFocusRegistry.textTarget(for: id) else {
            if runtime.clientField != nil {
                runtime.clientField = nil
                runtime.clientKind = nil
                runtime.reported = nil
                if runtime.client != nil {
                    runtime.client = nil
                    runtime.host.setTextInputClient(nil)
                }
            }
            return
        }
        // A joined selection is one document whichever of its members, or the container, holds the focus (`UT-K`).
        let joinedKey = joinedTextInputKey()
        let key = joinedKey ?? id
        let kind: TextInputKind = joinedKey == nil ? textInputKind(of: target) : .joined
        if runtime.clientField != key || runtime.clientKind != kind {
            runtime.clientField = key
            runtime.clientKind = kind
            let client = makeTextInputClient(for: id, target)
            runtime.reported = client.map { TextInputSnapshot($0, id: key) }
            if client != nil || runtime.client != nil {
                runtime.client = client
                runtime.host.setTextInputClient(client)
            }
            return
        }
        guard let client = runtime.client else { return }
        if let joined = client as? JoinedTextClient, joined.holdsReport() { return }   // `UT-K`: not while the run scrolls or text is marked
        let snapshot = TextInputSnapshot(client, id: key)
        defer { runtime.reported = snapshot }
        guard !runtime.isServingHost, let old = runtime.reported else { return }
        let change = snapshot.changes(from: old)
        if !change.isEmpty { runtime.host.textInputClientDidChange(change) }
    }

    /// A focused element that declares no node of its own but has exactly one directly beneath it (the terminal: its `.focusable()` layer holds
    /// the focus and the leaf below declares the text area) is the tree's focus through that node, **on a window that hosts text input
    /// only** (`UT-N`): XCUITest's `typeText` and the accessibility bridge read the focused element from the tree. Every other window
    /// keeps `focused` nil there, as before; a published focus is never replaced, and several nodes beneath adopt none.
    func adoptFocusedChildNode(into build: inout AccessibilityBuild) {
        guard stateTable.textInput != nil, build.tree.focused == nil, let focus = focusedElement else { return }
        var only: AccessibilityNodeID?
        for id in build.tree.nodes.keys where (id.base.base as? GlobalElementID)?.parent == focus {
            if only != nil { return }   // several: a dictionary's order must not pick one, so none is adopted
            only = id
        }
        build.tree.focused = only
    }

    /// At each display tick (H2): follows the keyboard's height while it moves, then the touch and reveal work of Tasks 7 and 10.
    func advanceTextInput(to time: Double) {
        guard let runtime = stateTable.textInput else { return }
        if runtime.overlap.isMoving {
            runtime.overlap = runtime.host.keyboardOverlap
            setNeedsRedraw()
        }
        advanceJoinedAutoscroll(to: time)   // `UT-K`
        advanceTextTouch(to: time)
        advanceTextReveal(to: time)
    }

    /// Stage 4's entry: a client for any field the last frame produced (its edits focus the field first).
    package func textInputClient(for node: AccessibilityNodeID) -> (any TextInputClient)? {
        guard stateTable.textInput != nil, let id = node.base.base as? GlobalElementID,
              let target = lastFocusRegistry.textTarget(for: id) else { return nil }
        return makeTextInputClient(for: id, target)
    }

    /// The client for the field `id`: joined, external, code, else a plain field's.
    func makeTextInputClient(for id: GlobalElementID, _ target: TextInputTarget) -> (any TextInputClient)? {
        if let make = stateTable.textInput?.testingClientFactory { return make(id, target) }
        if let registry = stateTable.joinedText, let client = makeJoinedClient(registry) { return client }
        if target.external != nil { return makeExternalClient(id, target) }
        if target.codeSession != nil { return makeCodeClient(id, target) }
        return makeFieldClient(id, target)
    }
}

extension PrepaintPass {
    /// What a hosted or joined field leaves on its target (`UT-A`): `nil` unless this window hosts text input or has a joined
    /// selection, so a desktop field adds one optional check to its prepaint.
    func hostedTextExtras(content: Bounds<Pixels>, bounds: Bounds<Pixels>, font: FontKey, system: any TextSystem,
                          wrapWidth: Double?, secure: Bool, plain: Bool = false) -> HostedTextExtras? {
        let table = frame.stateTable
        guard table.textInput != nil || table.joinedText != nil else { return nil }
        // Recorded where the field's hitbox is (the scroll translation applied), as the target's own origins are (`UT-D`).
        let metrics = table.textInput == nil ? nil : TextInputMetrics(
            content: frame.scrolled(content), bounds: frame.scrolled(bounds), font: font, system: system, wrapWidth: wrapWidth,
            traits: environment.textInputTraits(secure: secure, plain: plain), dismissal: environment.scrollDismissesKeyboard.kind)
        return HostedTextExtras(metrics: metrics, joined: joinedMember(in: environment))
    }
}

extension PaintPass {
    /// Whether the host draws the caret of the field `id`, which MetalUI then leaves out (`UT-C`): only the field the host's client is
    /// for. One optional check on a window with no host.
    func hostDrawsCaret(for id: GlobalElementID) -> Bool {
        guard let runtime = frame.stateTable.textInput else { return false }
        if runtime.clientKind == .joined { return runtime.client != nil && frame.stateTable.joinedText?.members[id] != nil }   // `UT-K`
        return runtime.client != nil && runtime.clientField == id
    }
}
