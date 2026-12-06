#!/bin/zsh
# SwiftUI probe: is there a public view modifier that marks a window's document edited, or an optional-URL
# `navigationDocument`? (ruling AS-V, record 475). A static probe of the macOS SDK's SwiftUI interface, the
# authority for what is public. HOW TO RUN: zsh docs/probes/swiftui-document-edited.sh
# RECORDED OUTPUT (two identical runs, macOS 27.2 SDK):
#   edited-marker declarations: 0
#   navigationDocument overloads: 6 (5 Transferable, 1 non-optional URL), optional URL: 0
# So SwiftUI has no edited modifier outside DocumentGroup (class M, name free) and no optional form.
f=$(xcrun --show-sdk-path)/System/Library/Frameworks/SwiftUI.framework/Versions/A/Modules/SwiftUI.swiftmodule/arm64e-apple-macos.swiftinterface
echo "edited-marker declarations: $(grep -ci 'func [a-zA-Z]*edited\|isDocumentEdited' $f)"
total=$(grep -c 'func navigationDocument' $f)
echo "navigationDocument overloads: $total ($(grep 'func navigationDocument' $f | grep -c Transferable) Transferable, $(grep 'func navigationDocument(_ url: Foundation.URL)' $f | wc -l | tr -d ' ') non-optional URL), optional URL: $(grep -c 'navigationDocument(_ url: Foundation.URL?)' $f)"
