#if canImport(UIKit)
import UIKit
import QuartzCore
import MetalUICore
import MetalUIPlatform

/// The keyboard's overlap with the window, read from a view pinned to the host's keyboard layout guide (`UT-H`, spec L8).
///
/// The 1-point probe view has an animating presentation layer while the keyboard moves (840 to 546 over 0.38 s), so the height is read
/// from the **presentation** top, not the model's, and the core samples it on each display tick. `isMoving` runs from
/// `keyboardWillChangeFrame` until the model and the presentation agree and `keyboardDidChangeFrame` came. A floating or split iPad
/// keyboard gives 0 (`followsUndockedKeyboard` is false).
@MainActor
final class UIKitKeyboardTracker {
    /// Called when the keyboard starts or ends a change, so a sleeping display link wakes.
    var onChange: (() -> Void)?
    /// The clock `isMoving` measures its time-out with; a test replaces it.
    var clock: () -> Double = { CACurrentMediaTime() }

    private unowned let host: UIView
    private let probe = UIView()
    private var pendingSince: Double?
    private var tokens: [any NSObjectProtocol] = []

    init(host: UIView) {
        self.host = host
        probe.translatesAutoresizingMaskIntoConstraints = false
        probe.isUserInteractionEnabled = false
        probe.isAccessibilityElement = false
        probe.backgroundColor = .clear
        host.addSubview(probe)
        let guide = host.keyboardLayoutGuide
        guide.usesBottomSafeArea = false
        guide.followsUndockedKeyboard = false
        NSLayoutConstraint.activate([
            probe.topAnchor.constraint(equalTo: guide.topAnchor),
            probe.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            probe.widthAnchor.constraint(equalToConstant: 1),
            probe.heightAnchor.constraint(equalToConstant: 1)
        ])
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.willChange() }
        })
        tokens.append(center.addObserver(forName: UIResponder.keyboardDidChangeFrameNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didChange() }
        })
    }

    isolated deinit {
        tokens.forEach { NotificationCenter.default.removeObserver($0) }
        probe.removeFromSuperview()
    }

    private func willChange() {
        pendingSince = clock()
        onChange?()
    }

    private func didChange() {
        pendingSince = nil
        onChange?()
    }

    /// The probe, for a test that animates its layer.
    var probeView: UIView { probe }

    var overlap: KeyboardOverlap {
        let model = probe.frame.minY
        let presentation = probe.layer.presentation()?.frame.minY ?? model
        return Self.overlap(hostHeight: host.bounds.height, modelTop: model, presentationTop: presentation,
                            pendingElapsed: pendingSince.map { clock() - $0 })
    }

    /// The overlap as plain values, for a test in another package that cannot name `KeyboardOverlap`.
    var reading: (height: Float, isMoving: Bool) { (overlap.height.value, overlap.isMoving) }

    static func reading(hostHeight: CGFloat, modelTop: CGFloat, presentationTop: CGFloat, pendingElapsed: Double?) -> (height: Float, isMoving: Bool) {
        let result = overlap(hostHeight: hostHeight, modelTop: modelTop, presentationTop: presentationTop, pendingElapsed: pendingElapsed)
        return (result.height.value, result.isMoving)
    }

    /// How long a `keyboardWillChangeFrame` with no `keyboardDidChangeFrame` counts as moving.
    static let pendingTimeout: Double = 1.5

    /// The overlap for plain values: the window's bottom less the presentation top, never negative; moving while the presentation and
    /// the model disagree or a change was announced and not yet finished.
    static func overlap(hostHeight: CGFloat, modelTop: CGFloat, presentationTop: CGFloat, pendingElapsed: Double?) -> KeyboardOverlap {
        // A probe not yet laid out sits at 0; no keyboard covers the whole window.
        guard modelTop > 0 || presentationTop > 0 else { return KeyboardOverlap(height: Pixels(0), isMoving: pendingElapsed.map { $0 < pendingTimeout } ?? false) }
        let height = max(0, hostHeight - presentationTop)
        let agree = abs(modelTop - presentationTop) < 0.5
        let pending = pendingElapsed.map { $0 < pendingTimeout } ?? false
        return KeyboardOverlap(height: Pixels(Float(height)), isMoving: !agree || pending)
    }
}
#endif
