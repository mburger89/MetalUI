#!/bin/zsh
# SwiftUI probe: is there a public SwiftUI API that shows a file in the system's file viewer? (ruling AS-Y,
# record 520). A static probe of the macOS SDK's SwiftUI and SwiftUICore interfaces, the authority for what is
# public. HOW TO RUN: zsh docs/probes/swiftui-reveal-file.sh
# RECORDED OUTPUT (two identical runs, macOS 27.2 SDK):
#   SwiftUI: 0 reveal or file-viewer lines
#   SwiftUICore: 0 reveal or file-viewer lines
#   control, SwiftUICore OpenURLAction lines: 11
# So SwiftUI has no reveal action (class M, name free); AppKit's is NSWorkspace.activateFileViewerSelecting.
sdk=$(xcrun --show-sdk-path)/System/Library/Frameworks
for m in SwiftUI SwiftUICore; do
  f=$sdk/$m.framework/Versions/A/Modules/$m.swiftmodule/arm64e-apple-macos.swiftinterface
  echo "$m: $(grep -ciE 'revealFile|revealIn|func reveal|fileViewer|showInFinder|RevealFileAction' $f) reveal or file-viewer lines"
done
echo "control, SwiftUICore OpenURLAction lines: $(grep -c 'OpenURLAction' $sdk/SwiftUICore.framework/Versions/A/Modules/SwiftUICore.swiftmodule/arm64e-apple-macos.swiftinterface)"
