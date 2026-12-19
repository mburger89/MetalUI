#if os(macOS)
import AppKit
import Quartz
import MetalUIPlatform

// Quick Look on AppKit (ruling `SV-BD`, record 512; probe
// `docs/probes/swiftui-quick-look-preview.swift`). The window's content view
// answers `QLPreviewPanelController` for the responder chain while a preview is
// requested; the data source and delegate are one object, `AppKitQuickLook`,
// that also watches the shared panel (`isVisible`, `currentPreviewItemIndex`)
// and reports what the user does there as `InputEvent.quickLook`, queued after
// the panel's callback returns. It reports nothing for what the window itself
// drove (`isDriving`).

extension HostContainerView {
    /// The preview this window shows, `nil` while none: the responder chain
    /// answers for it (`SV-BD`).
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel?) -> Bool {
        quickLookControl != nil
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel?) {
        if let panel { quickLookControl?.take(panel) }
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel?) {
        if let panel { quickLookControl?.lose(panel) }
    }
}

/// One window's preview (`SV-BD`): the panel's data source and delegate, and its observer.
@MainActor
final class AppKitQuickLook: NSObject, @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    private(set) var preview: PlatformQuickLook
    /// Reports the user's paging or closing; the window queues it as input.
    private let report: @MainActor (QuickLookEvent) -> Void
    private weak var panel: QLPreviewPanel?
    private var observations: [NSKeyValueObservation] = []
    /// `true` while the window itself changes the panel: its observers stay silent.
    private var isDriving = false
    private var hasReportedClose = false

    init(_ preview: PlatformQuickLook, report: @escaping @MainActor (QuickLookEvent) -> Void) {
        self.preview = preview
        self.report = report
    }

    // MARK: Panel data source

    func numberOfPreviewItems(in panel: QLPreviewPanel?) -> Int { preview.urls.count }

    func previewPanel(_ panel: QLPreviewPanel?, previewItemAt index: Int) -> (any QLPreviewItem)? {
        preview.urls.indices.contains(index) ? preview.urls[index] as NSURL : nil
    }

    // MARK: Driving

    /// Opens the shared panel on `preview`, or moves it. `makeKeyAndOrderFront` asks the responder chain, whose
    /// content view answers for this object; when the app is inactive and the chain is not asked, the panel
    /// is handed the data source directly (probe `Q7`).
    func show(_ new: PlatformQuickLook) {
        isDriving = true
        defer { isDriving = false }
        let replaced = new.urls != preview.urls
        preview = new
        hasReportedClose = false
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.dataSource !== self { adopt(panel) }
        if panel.isVisible {
            if replaced { panel.reloadData() }
            panel.currentPreviewItemIndex = new.index
        } else {
            panel.makeKeyAndOrderFront(nil)
            if panel.dataSource !== self { adopt(panel) }   // the chain did not offer control
            panel.currentPreviewItemIndex = new.index
        }
        observe(panel)
    }

    /// Orders the panel out, silently, when it is still this object's.
    func hide() {
        isDriving = true
        defer { isDriving = false }
        observations = []
        if let panel, panel.dataSource === self {
            panel.orderOut(nil)
            panel.dataSource = nil
            panel.delegate = nil
        }
    }

    private func adopt(_ panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    private func observe(_ panel: QLPreviewPanel) {
        self.panel = panel
        guard observations.isEmpty else { return }
        observations = [
            panel.observe(\.currentPreviewItemIndex, options: [.new]) { [weak self] panel, _ in
                MainActor.assumeIsolated { self?.indexChanged(panel.currentPreviewItemIndex) }
            },
            panel.observe(\.isVisible, options: [.new]) { [weak self] panel, _ in
                MainActor.assumeIsolated { if !panel.isVisible { self?.closed() } }
            }
        ]
    }

    private func indexChanged(_ index: Int) {
        guard !isDriving, index != preview.index, preview.urls.indices.contains(index) else { return }
        preview.index = index
        report(.index(index))
    }

    private func closed() {
        guard !isDriving, !hasReportedClose else { return }
        hasReportedClose = true
        report(.closed)
    }

    // MARK: Responder chain

    /// `beginPreviewPanelControl`: this object is the panel's source.
    func take(_ panel: QLPreviewPanel) { adopt(panel) }

    /// `endPreviewPanelControl`: another owner took the panel, or it went away.
    func lose(_ panel: QLPreviewPanel) {
        guard !isDriving, panel.isVisible else { return }
        closed()
    }
}

extension AppKitWindow {
    /// Shows `preview` in the shared `QLPreviewPanel` (ruling `SV-BD`), answering `true`.
    func showQuickLook(_ preview: PlatformQuickLook) -> Bool {
        if let quickLook {
            quickLook.show(preview)
            return true
        }
        let control = AppKitQuickLook(preview) { [weak self] event in
            // After the panel's callback returns, in every run-loop mode (`SV-B` item 2).
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { _ = self?.onInput?(.quickLook(event)) }
            }
        }
        quickLook = control
        container?.quickLookControl = control
        control.show(preview)
        return true
    }

    /// Closes the preview, silently (ruling `SV-BD`).
    func hideQuickLook() {
        quickLook?.hide()
        quickLook = nil
        container?.quickLookControl = nil
    }

    private var container: HostContainerView? { hostView.superview as? HostContainerView }
}
#endif
