import MetalUICodeBuffer
import MetalUICore
import MetalUILayout
import MetalUITextSystem

/// A read-only view of a ``CodeBuffer`` for source code (`CV-` rulings, record 227): a monospaced gutter of
/// line numbers, syntax colours and tints from ``CodeDecorations``, mouse selection and copy, and its own
/// vertical and horizontal scrolling.
///
/// It is **one leaf element**, not a view per line: only the visible rows are shaped, through a two-frame
/// cache keyed by line content (`CV-M`), so opening a 100 000-line file costs the visible rows, and a
/// scroll costs the rows that entered. It sizes to its proposal, **never reads the buffer when measured**
/// (so a keystroke in a buffer invalidates no ancestor's layout memo, `CV-N`) and scrolls itself:
///
/// ```swift
/// let buffer = CodeBuffer(utf8: fileBytes)
/// let decorations = CodeDecorations(buffer: buffer)
/// CodeView(buffer: buffer, decorations: decorations)
///     .font(size: 12)
///     .frame(width: Pixels(600), height: Pixels(400))
/// ```
///
/// Line pitch and every row origin are whole device pixels (a fractional scale such as Windows' 1.25
/// included), which is what lets cached glyphs be placed by an integer translation. Tabs are expanded to
/// multiples of ``tabWidth(_:)`` space advances. Code ignores the layout direction: the gutter stays on the
/// left. MetalUI-only (class `M`, no divergence).
public struct CodeView: Element, StyledElement {
    public var style: Style
    public var decoration: Decoration
    public var elementID: ElementID?
    public var handlers: Handlers = Handlers()

    /// The text shown.
    public let buffer: CodeBuffer
    /// The highlights and line decorations drawn over it.
    public let decorations: CodeDecorations
    var fontRequest: TextFontRequest = .legacy(family: nil, size: 12)
    var fontIsMonospaceDefault = true
    var showsNumbers = true
    var tabColumns = 4
    var isEditable = true
    var indentsWithSpaces = false
    var scrollStateObject: CodeScrollState?
    var selectionStateObject: CodeSelectionState?
    var onScrollAction: (@MainActor (CodeScrollPosition) -> Void)?
    var gutterClick: (@MainActor (CodeGutterHit) -> Void)?
    var textClick: (modifiers: EventModifiers, action: @MainActor (CodeHit) -> Void)?
    var textHover: CodeTextHover?
    var gutterMenu: (@MainActor (CodeGutterHit) -> MenuItems)?
    var gutterHelpText: (@MainActor (CodeGutterHit) -> String?)?
    var caretBlink = CodeCaretBlink.on
    var markerLane: Bool?
    var changeLaneReserved: Bool?
    var markerLaneAdvances = 2
    var geometryObject: CodeViewGeometry?
    var foldStateObject: CodeFoldState?
    var foldGutterConfig: CodeFoldGutter?
    /// Where each chained text-anchored popover or suggestion overlay points, resolved in prepaint (`CV-AQ`, `CV-BC`).
    /// Empty (no allocation) for a view with none.
    var textAnchorBoxes: [CodeTextAnchorBox] = []

    /// A view of `buffer` drawn with `decorations`, whose buffer must be the same.
    public init(buffer: CodeBuffer, decorations: CodeDecorations) {
        precondition(decorations.buffer === buffer, "CodeView: the decorations belong to another buffer")
        self.style = Style()
        self.decoration = Decoration()
        self.buffer = buffer
        self.decorations = decorations
    }

    /// The face: a family (`nil`: the system's monospaced face) at `size` points.
    public func font(family: String? = nil, size: Double) -> CodeView {
        var copy = self
        copy.fontRequest = .legacy(family: family, size: size)
        copy.fontIsMonospaceDefault = family == nil
        return copy
    }

    /// Whether the gutter of line numbers is shown; on by default.
    public func showsLineNumbers(_ shown: Bool) -> CodeView {
        var copy = self
        copy.showsNumbers = shown
        return copy
    }

    /// The columns a tab advances to, as multiples of the space's advance; 4 by default.
    public func tabWidth(_ columns: Int) -> CodeView {
        var copy = self
        copy.tabColumns = max(1, columns)
        return copy
    }

    /// Whether typing, deleting, pasting, Return, Tab and undo change the buffer; on by default (`CV-W`). A view
    /// that is not editable, like a view of a read-only buffer (``CodeBuffer/isReadOnly``), still selects,
    /// copies, moves its caret and scrolls, and leaves Tab to move focus.
    public func codeViewEditable(_ editable: Bool) -> CodeView {
        var copy = self
        copy.isEditable = editable
        return copy
    }

    /// Whether Tab inserts spaces (up to the next tab stop of ``tabWidth(_:)``) and indents lines by that many;
    /// off by default, where Tab inserts a tab character.
    public func indentUsingSpaces(_ spaces: Bool) -> CodeView {
        var copy = self
        copy.indentsWithSpaces = spaces
        return copy
    }

    /// Shares the view's scroll position with `state`: the view publishes where it is scrolled after each
    /// change (a wheel, a drag, an edit above it), and scrolls to a value assigned to
    /// ``CodeScrollState/position``. The vertical position is in display rows (`CV-T`).
    public func scrollState(_ state: CodeScrollState) -> CodeView {
        var copy = self
        copy.scrollStateObject = state
        return copy
    }

    /// Gives this view its own selections over the buffer (`CV-AY`, record 329): its caret, range, reveal, find,
    /// copy, undo target and caret-anchored overlays are `state`'s, so two views of one buffer can each have a
    /// caret, as two text views over one text storage do. An edit in either moves the other's caret by
    /// ``CodeSelectionState``'s rule and never its scroll. A view with no state of its own uses
    /// ``CodeBuffer/selectionState``, the buffer's own selection, so views that do not opt in still share one
    /// caret and nothing changes for them, in element requests or retention. `state.buffer` must be this
    /// view's buffer. A new split: `CodeSelectionState(buffer:selections:)` over the source's selections.
    /// Marked text (an input method's composition) belongs to the view and its state: an edit made through
    /// another view ends it, committing the composed text (`CV-AZ`).
    public func selectionState(_ state: CodeSelectionState) -> CodeView {
        precondition(state.buffer === buffer, "CodeView.selectionState: the state belongs to another buffer")
        var copy = self
        copy.selectionStateObject = state
        return copy
    }

    /// Hides the lines `state` folds (`CV-BM`): a folded range's header stays and the rest of its rows are not laid
    /// out, nor drawn, nor reached by the up and down keys; the header ends in a `⋯` placeholder a press on which
    /// unfolds it (`CodeHit/foldedLines`, the press is consumed), and its gutter marker is the strongest
    /// (`CodeGutterMarker/severity`) of the hidden rows'. Virtual rows between the hidden rows are hidden with them.
    /// The vertical scroll position is in the **shown** display rows. `state.buffer` must be this view's buffer. A view
    /// with no fold state pays one check and nothing else.
    public func foldState(_ state: CodeFoldState) -> CodeView {
        precondition(state.buffer === buffer, "CodeView.foldState: the fold state belongs to another buffer")
        var copy = self
        copy.foldStateObject = state
        return copy
    }

    /// A fold chevron lane (`CV-BN`): between the line numbers and the text, two space advances wide, a ▾ on every line that
    /// starts one of ``CodeFoldState/foldableRanges`` (edit-tracked, so the chevrons follow edits) and a ▸ on one whose fold is
    /// closed. A closed chevron always shows; an open one only while the pointer is over the gutter, unless `showsOnHover`
    /// is false, in which case open chevrons are never shown (a closed one still is, and every chevron still takes the press).
    /// A press on a chevron toggles the innermost foldable range starting on its line (opens the folds starting there, if
    /// any), then calls `onToggle` with the line, from input; it is consumed and never reaches ``onGutterBarClick(_:)``.
    /// The lane is reserved only when ``foldState(_:)`` is also set; without a fold state this does nothing. A view without
    /// it pays nothing; with it, a hover enter or leave is one frame and a move within the gutter none. Accessibility:
    /// a `.button` per chevron, identifier `fold-chevron-<line>`, value `expanded` or `collapsed`. MetalUI-only (class `M`).
    public func foldGutter(showsOnHover: Bool = true, onToggle: (@MainActor (Int) -> Void)? = nil) -> CodeView {
        var copy = self
        copy.foldGutterConfig = CodeFoldGutter(showsOnHover: showsOnHover, onToggle: onToggle)
        return copy
    }

    /// The selections this view reads and writes: its own state, else the buffer's default one.
    var selectionSource: CodeSelectionState { selectionStateObject ?? buffer.selectionState }

    /// Calls `action` after a frame in which the view scrolled by itself: a wheel, a drag, a clamp after the
    /// text shrank, or an edit above that moved the reader's row. It runs outside every frame phase, so it may
    /// write other state (another view's ``CodeScrollState/position``). A position assigned through
    /// ``scrollState(_:)`` is **not** reported, which is what makes two views synced through this callback
    /// settle instead of echoing.
    public func onScroll(_ action: @escaping @MainActor (CodeScrollPosition) -> Void) -> CodeView {
        var copy = self
        copy.onScrollAction = action
        return copy
    }

    /// Calls `action` when the primary button is pressed on a gutter bar (`CV-AB`): the bar of a
    /// ``CodeLineDecoration`` or of a ``CodeVirtualRow``, including the bars beside a diff's removed lines. It
    /// runs from input, never in a frame phase, so it may write state; the press then neither moves the caret
    /// nor selects the line. A press in the gutter where no bar is drawn still selects the line.
    public func onGutterBarClick(_ action: @escaping @MainActor (CodeGutterHit) -> Void) -> CodeView {
        var copy = self
        copy.gutterClick = action
        return copy
    }

    /// Calls `action` when the primary button is pressed on the text of a buffer row while exactly `modifiers` are
    /// held (`CV-AL`): ⌘ on Apple platforms and Ctrl elsewhere by default (``EventModifiers/primary``), the
    /// go-to-definition click. The ``CodeHit`` is what ``CodeViewGeometry/hit(at:)`` answers for the point. The
    /// press is consumed: no caret move, no selection change, no drag. Any other press, including one with extra
    /// modifiers (shift-⌘), one past the end of a line, on a ``CodeVirtualRow`` or in the gutter, behaves as it
    /// does without the handler. It runs from input, never in a frame phase, so it may write state.
    public func onTextClick(modifiers: EventModifiers = .primary,
                            perform action: @escaping @MainActor (CodeHit) -> Void) -> CodeView {
        var copy = self
        copy.textClick = (modifiers, action)
        return copy
    }

    /// A context menu for the gutter bars (`CV-AB`): a secondary press on a bar opens the menu `content` builds
    /// for the ``CodeGutterHit``, evaluated at each open, in input (`MN-D`). A secondary press anywhere else
    /// opens the view's own ``StyledElement/contextMenu(menuItems:)``, if it has one, and nothing otherwise.
    public func gutterBarContextMenu<M: MenuContent>(
        @MenuContentBuilder _ content: @escaping @MainActor (CodeGutterHit) -> M) -> CodeView {
        var copy = self
        copy.gutterMenu = { hit in MenuItems([content(hit)]) }
        return copy
    }

    /// The tooltip of a gutter bar or marker (`CV-BT`): `text` is asked for the ``CodeGutterHit`` under the pointer
    /// and answers the tooltip text, `nil` (or empty) for none. It is the view's model-driven `.help` (`MN-AJ`): it
    /// runs in input only, on each pointer move over the view, against the last frame's plan, so a steady frame
    /// costs nothing; a changed text restarts the usual delay and the same text keeps the bubble. A point outside
    /// the gutter's bars and markers is answered by the view's own ``StyledElement/help(_:)-(String)`` or model-driven
    /// `.help { }`, if it has one, and has no tooltip otherwise. Apply it after the app's own `.help`, which
    /// replaces it as a later `.help` replaces an earlier one.
    public func gutterHelp(_ text: @escaping @MainActor (CodeGutterHit) -> String?) -> CodeView {
        var copy = self
        copy.gutterHelpText = text
        return copy
    }

    /// Whether the gutter reserves a lane for ``CodeLineDecoration/gutterMarker``s (`CV-AP`). By default (not
    /// called) the lane appears once any owner has given a marker and stays, so the text moves right once, by the
    /// lane's width (two space advances), and never again as diagnostics come and go; `true` reserves it from the
    /// first frame, so the text never moves; `false` has no lane and a marker replaces its row's line number.
    public func gutterMarkerLane(_ reserved: Bool) -> CodeView {
        var copy = self
        copy.markerLane = reserved
        return copy
    }

    /// Whether the gutter reserves a lane for ``CodeLineDecoration/changeBar``s (`CV-BS`), 4 pt wide (a 3 pt bar and a
    /// 1 pt gap) between the line numbers and the fold chevrons, so a version-control mark and a ``CodeLineDecoration/gutterBar``
    /// show on one row. By default (not called) the lane appears once any owner has given a change bar and stays, so the
    /// text moves right once; `true` reserves it from the first frame; `false` has no lane and draws no change bars.
    public func changeLane(_ reserved: Bool) -> CodeView {
        var copy = self
        copy.changeLaneReserved = reserved
        return copy
    }

    /// The marker lane's width in space advances (`CV-BU`), clamped to 1...16; two by default, so a view that never
    /// calls this is byte-identical. Reserves the lane like ``gutterMarkerLane(_:)`` with `true` (the text never
    /// moves). Markers stay centred in the lane and are clipped to it; the face is monospaced, so an app pads its
    /// text for a column look. A press anywhere in the wider lane hits the row's marker.
    public func gutterMarkerLane(width: Int) -> CodeView {
        var copy = self
        copy.markerLane = true
        copy.markerLaneAdvances = min(16, max(1, width))
        return copy
    }

    /// Whether the caret blinks while the view has focus; ``CodeCaretBlink/on`` by default. A blinking caret
    /// costs two frames a second while the view is focused and idle (`CV-AC`); tests and screenshots turn it off.
    public func codeCaretBlink(_ blink: CodeCaretBlink) -> CodeView {
        var copy = self
        copy.caretBlink = blink
        return copy
    }

    public struct Layout {
        /// The view's layout node.
        public var node: LayoutNodeID
        /// This frame's geometry and rows, built in prepaint for paint.
        var plan: CodeViewPlan?
    }

    @MainActor
    func resolvedFont(in environment: EnvironmentValues, system: any TextSystem) -> FontKey {
        system.resolveFont(fontDescriptor(in: environment))
    }

    /// The font request the view's own face is resolved from; a style's italic and weight are laid over it (`CV-BY`).
    @MainActor
    func fontDescriptor(in environment: EnvironmentValues) -> FontDescriptor {
        var request = TextStyleRequest(font: fontRequest)
        request.monospaced = fontIsMonospaceDefault
        return resolveTextStyle(request, in: environment).descriptor
    }

    // MARK: Layout

    public mutating func requestLayout(_ id: GlobalElementID,
                                       pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        // Greedy on both axes, like `TextEditor`; a nil axis answers a fixed nominal size. **The measure
        // reads nothing of the buffer, the decorations or the font** (`CV-N`), so its key is empty.
        let node = pass.lowerLegacyLeaf(style, declared: style, site: .textEditor) {
            pass.frame.requestNativeLeaf(key: AnyHashable(CodeViewLeafKey())) { proposal in
                LayoutMeasurement(size: SizeD(width: proposal.width ?? CodeViewLeafKey.nominalWidth,
                                              height: proposal.height ?? CodeViewLeafKey.nominalHeight))
            }
        }
        return (node, Layout(node: node, plan: nil))
    }

    // MARK: Prepaint

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  layout: inout Layout, pass: inout PrepaintPass) {
        let frame = pass.frame
        let stored = pass.readState(id, initial: CodeViewState())   // a read, not a write (`RW-J`)
        let (plan, planState) = makePlan(id, bounds: bounds, stored: stored, environment: pass.environment, frame: frame)
        var state = planState
        // The anchor, the clamps and the measured width are written back in the phase, **compared**: a
        // function of the state, the buffer and the size, so it converges in one frame (`TextEditor`'s precedent).
        if let hover = textHover { advanceTextHover(&state.hover, hover, id: id, plan: plan, frame: frame) }   // `CV-AS`
        if state != stored {
            pass.withState(id, initial: CodeViewState(), unchanged: ==) { $0 = state }
        }
        var handlers = self.handlers
        handlers.isFocusable = true
        // A primary press focuses the view, as a canvas or a text field is (`FC-A`), so the copy key routes to it.
        if handlers.keyboard?.focusInteractions == nil {
            handlers.keyboard = KeyboardAttachment.interactions(.edit, over: handlers.keyboard)
        }
        let table = frame.stateTable
        // A text hover (`CV-AS`): its input side, registered only for a view with a handler.
        var hoverRuntime: CodeTextHoverRuntime?
        if let hover = textHover {
            let runtime = CodeTextHoverRuntime(id: id, table: table, plan: plan, origin: bounds.origin, buffer: buffer,
                                               perform: hover.perform,
                                               boxes: textAnchorBoxes.filter { $0.kind == .popover })
            for box in textAnchorBoxes where box.kind == .popover { box.hover = runtime }
            // The view's own `onHover` and `onContinuousHover` keep their space and run beside it (`CV-AS`).
            let existing = handlers.hover
            handlers.hover = HoverAttachment(onHover: existing?.onHover, onContinuousHover: existing?.onContinuousHover,
                                             coordinateSpace: existing?.coordinateSpace ?? .local,
                                             localContinuous: { phase in MainActor.assumeIsolated { runtime.pointer(phase) } })
            hoverRuntime = runtime
        }
        // The fold gutter's hover (`CV-BN`): attached only by a view that shows open chevrons on hover. The write is compared,
        // so an enter or a leave is one frame and a move within the gutter none.
        if let config = foldGutterConfig, config.showsOnHover, plan.chevronPx > 0 {
            let origin = bounds.origin
            let existing = handlers.hover
            let text = existing?.localContinuous
            handlers.hover = HoverAttachment(onHover: existing?.onHover, onContinuousHover: existing?.onContinuousHover,
                                             coordinateSpace: existing?.coordinateSpace ?? .local,
                                             localContinuous: { [plan] phase in
                MainActor.assumeIsolated {
                    text?(phase)
                    var over = false
                    if case .active(let local) = phase { over = plan.isInGutter(Point(x: local.x + origin.x, y: local.y + origin.y)) }
                    guard table.readState(id, initial: CodeViewState()).gutterHovered != over else { return }
                    table.withState(id, initial: CodeViewState()) { $0.gutterHovered = over }
                }
            })
        }
        handlers.pointer = PointerAttachment.wheel({ [plan, hoverRuntime] event in
            hoverRuntime?.hardEnd()   // a wheel scroll ends a hover (`CV-AS`)
            let scale = Double(plan.scale)
            table.withState(id, initial: CodeViewState()) { state in
                let lineY = Double(plan.topPx) / scale, columnX = Double(plan.scrollXPx) / scale
                let maxY = Double(plan.maxTopPx) / scale, maxX = Double(plan.maxScrollXPx) / scale
                let target = ScrollChrome.wheelOffset(x: columnX + state.pendingX, y: lineY + state.pendingY,
                                                      delta: event.delta, maximum: (maxX, maxY))
                state.pendingX = target.x - columnX
                state.pendingY = target.y - lineY
                state.lastScrollTime = event.timestamp
            }
            return true
        }, over: handlers.pointer)
        // Region cursors (`CV-BO`): asked on input with the view-local point, answered from this frame's plan.
        let origin = bounds.origin
        let linksOnPlainClick = textClick.map { $0.modifiers.isEmpty } ?? false
        handlers.pointer = PointerAttachment.styleProvider({ [plan] local in
            plan.regionCursor(at: Point(x: local.x + origin.x, y: local.y + origin.y), plainClickTargets: linksOnPlainClick)
        }, over: handlers.pointer)
        let buffer = self.buffer
        // The text stage's target: the session does the editing from input (`CV-W`); the caret rect is the input
        // method's area, under the view's own render effects (`GX-I`).
        let session = CodeEditSession(buffer: buffer, id: id, table: table, plan: plan, editable: isEditable,
                                      indentUsingSpaces: indentsWithSpaces, tabColumns: tabColumns, gutterClick: gutterClick, textClick: textClick,
                                      decorations: decorations, hover: hoverRuntime, selectionState: selectionSource)
        if let menu = gutterMenu {
            let existing = handlers.contextual
            // The menu's point is relative to the region's origin (`CI-R` item 3); the plan hits in the view's
            // bounds space, like the press's (`CV-AF`): add the origin back.
            let origin = bounds.origin
            handlers.contextual = ContextualAttachment(locatedMenu: { [plan] point in
                if let point, let hit = plan.gutterHit(at: Point(x: point.x + origin.x, y: point.y + origin.y)) { return menu(hit) }
                return existing?.menu?(point) ?? MenuItems([])
            }, help: existing?.help, helpProvider: existing?.helpProvider)
        }
        if let help = gutterHelpText {
            // `CV-BT`: a gutter point is the app's text for its hit, any other the view's own `.help`. Input only.
            let existing = handlers.contextual
            let origin = bounds.origin
            handlers.contextual = ContextualAttachment(locatedMenu: existing?.menu, help: nil, helpProvider: { [plan] point in
                if let hit = plan.gutterHit(at: Point(x: point.x + origin.x, y: point.y + origin.y)) { return help(hit) }
                if let provider = existing?.helpProvider { return provider(point) }
                return existing?.help
            }, selection: existing?.selection)
        }
        let caret = plan.caretPosition()
        let scaleF = frame.scaleFactor
        let caretRect = Bounds(origin: Point(x: Pixels(Float(caret?.x ?? plan.originX) / scaleF),
                                             y: Pixels(Float(caret?.top ?? plan.originY) / scaleF)),
                               size: Size(width: Pixels(1), height: Pixels(Float(plan.pitchPx) / scaleF)))
        handlers.textInput = TextInputTarget(code: session,
                                             caretRect: frame.effectBoundingBox(of: caretRect, ownEffects: decoration.renderEffects, bounds: bounds),
                                             hosted: pass.hostedTextExtras(content: bounds, bounds: bounds, font: plan.font, system: frame.textSystem,
                                                                                   wrapWidth: nil, secure: false, plain: true))
        handlers = handlers.copyingSelection(of: buffer, state: selectionSource)
        // One `.textArea` node, built only while an accessibility client is present (`CV-U`).
        if frame.collectsAccessibility {
            handlers.axNode.fillControl(role: .textArea, label: nil, value: plan.accessibilityText())
            if plan.foldLayout != nil { plan.recordFoldPlaceholders(id, frame: frame) }   // `CV-BM`: `fold-placeholder-<line>` buttons
            if plan.chevronOpen != nil { plan.recordFoldChevrons(id, frame: frame) }   // `CV-BN`: `fold-chevron-<line>` buttons
        }
        layout.plan = plan
        if let geometry = geometryObject {   // unobserved, like `CodeDecorations.sync()` (`CV-K`)
            geometry.plan = plan
            geometry.origin = bounds.origin
        }
        if !textAnchorBoxes.isEmpty {   // text-anchored presentations (`CV-AQ`, `CV-BC`); unused: this one check
            for box in textAnchorBoxes {
                box.windowRect = plan.textAnchorRect(for: box.anchor, buffer: buffer).map {
                    frame.effectBoundingBox(of: frame.scrolled($0), ownEffects: decoration.renderEffects, bounds: bounds)
                }
            }
        }
        pass.registerAndScope(handlers, decoration, at: bounds, for: id) { }
    }

    // MARK: Paint

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                               layout: inout Layout, prepaint: inout Void,
                               pass: inout PaintPass) {
        guard let plan = layout.plan else { return }
        pass.paintDecoration(decoration, in: bounds, for: id) {
            paintContent(id, bounds: bounds, plan: plan, pass: &pass)
        }
    }
}

extension Handlers {
    /// This layer's copy handler: the view's selection (its state's, `CV-AY`) as plain text, nothing for an empty selection.
    fileprivate func copyingSelection(of buffer: CodeBuffer, state: CodeSelectionState) -> Handlers {
        var copy = self
        copy.keyboard = KeyboardAttachment.clipboard(
            ClipboardAttachment.copying({ () -> [String] in
                MainActor.assumeIsolated {
                    let selection = state.primarySelection.range
                    return selection.isEmpty ? [] : [buffer.snapshot().text(in: selection)]
                }
            }, over: copy.keyboard?.clipboard), over: copy.keyboard)
        return copy
    }
}

/// Whether a ``CodeView``'s caret blinks (`CV-AC`).
public enum CodeCaretBlink: Equatable, Sendable {
    /// The caret is drawn for half a second, hidden for half a second, restarting when it moves or text changes;
    /// the view schedules a frame at each toggle (two a second while it is focused and idle) and nothing else.
    case on
    /// A solid caret: no timer, for tests and screenshots.
    case off

    /// Seconds from one toggle to the next.
    static let halfPeriod = 0.5
}
