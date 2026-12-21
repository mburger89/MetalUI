#import <CoreGraphics/CoreGraphics.h>
// Synthesizes `fingers` parallel touches (60 pt apart) from `from` to `to` over `dur` seconds (0 = a stationary tap),
// repeated `taps` times `gap` seconds apart. Uses XCSynthesizedEventRecord and XCPointerEventPath (private XCTest API).
void multiTouch(int fingers, CGPoint from, CGPoint to, double dur, int taps, double gap);
