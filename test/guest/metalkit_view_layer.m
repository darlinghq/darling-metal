// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// A new MTKView gives its layer the frame and the opacity of the view, so that what is drawn into it shows without
// anybody touching the view again. The same for a subclass, and for both initializers with a frame. Needs neither a
// window nor a Metal device.
#import <AppKit/AppKit.h>
#import <MetalKit/MetalKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface SubclassedView : MTKView
@end
@implementation SubclassedView
@end

static void checkLayer(MTKView *view, NSRect frame, const char *what) {
	CHECK([view.layer isKindOfClass:[CAMetalLayer class]], "%s: the layer is a CAMetalLayer", what);
	CHECK(view.layer.opacity == 1, "%s: the opacity of the layer is %g", what, view.layer.opacity);
	CHECK(NSEqualRects(NSRectFromCGRect(view.layer.frame), frame), "%s: the frame of the layer is %s", what,
	      [NSStringFromRect(NSRectFromCGRect(view.layer.frame)) UTF8String]);
	CHECK(view.drawableSize.width > 0 && view.drawableSize.height > 0, "%s: the drawable is %gx%g", what,
	      view.drawableSize.width, view.drawableSize.height);
}

int main(void) {
	@autoreleasepool {
		const NSRect frame = NSMakeRect(3, 4, 50, 60);
		checkLayer([[[MTKView alloc] initWithFrame:frame] autorelease], frame, "initWithFrame:");
		checkLayer([[[MTKView alloc] initWithFrame:frame device:nil] autorelease], frame, "initWithFrame:device:");
		checkLayer([[[SubclassedView alloc] initWithFrame:frame device:nil] autorelease], frame, "a subclass");
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
