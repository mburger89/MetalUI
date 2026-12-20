import MetalUI
import MetalUIPlatform
import MetalUIScene

/// One call a window made to its platform's native-view host (`NV-K`).
package enum NativeViewEvent: Equatable {
    case attached(NativeViewToken)
    case detached(NativeViewToken)
    case placements([NativeViewPlacement])
}

// The headless window as a recorder of native-view hosting (`NV-J`, `NV-K`, record 488): it implements the seam honestly,
// attaches nothing for real and records every call in order, so a test reads what a platform would have been asked.
extension HeadlessPlatformWindow: NativeViewHosting {
    package func attachNativeView(_ view: AnyObject, token: NativeViewToken) {
        attachedNativeViews[token] = view
        nativeViewEvents.append(.attached(token))
    }

    package func detachNativeView(token: NativeViewToken) {
        attachedNativeViews[token] = nil
        nativeViewEvents.append(.detached(token))
    }

    package func setBypassesBackpressure(_ bypasses: Bool) { backpressureBypassCalls.append(bypasses) }

    package func prepareNativeFrame(overlay: SceneCut?, synced: Bool) {
        nativeFrameSyncFlags.append(synced)
        nativeOverlayCuts.append(overlay)
        headlessRenderer.pendingSplit = overlay
    }

    package func applyNativeOverlay(visible: Bool) {
        nativeOverlayVisibility.append(visible)
    }

    package func applyNativePlacements(_ placements: [NativeViewPlacement]) {
        nativeViewPlacementLists.append(placements)
        nativeViewEvents.append(.placements(placements))
    }

    package func focusNativeView(token: NativeViewToken, direction: NativeFocusDirection) -> Bool {
        nativeFocusRequests.append((token, direction))
        return nativeFocusAccepts
    }

    package func resignNativeFocus() { nativeFocusResigns += 1 }
}

// The same recorder as a host of touches on hosted views (`UR-F`): it only stores the window's two closures.
extension HeadlessPlatformWindow: NativeTouchHosting {}
