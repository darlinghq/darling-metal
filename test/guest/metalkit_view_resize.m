// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// The drawable of an MTKView follows the size of the view while autoResizeDrawable is YES, whichever way the size changes:
// -setFrame:, -setFrameSize:, and the resizing of the window that holds the view (the view's autoresizing mask makes the
// superview call -setFrameSize:). The delegate hears -mtkView:drawableSizeWillChange: with each new size. With
// autoResizeDrawable NO the drawable keeps the size it was given. The expectations follow Apple's public documentation of
// MTKView (autoResizeDrawable, drawableSize, MTKViewDelegate). Needs a window system. Exits 77 when there is no Metal
// device or no screen.
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface ScaledWindow : NSWindow
@end
@implementation ScaledWindow
- (CGFloat)backingScaleFactor
{
	return 2;
}
@end

@interface SizeDelegate : NSObject <MTKViewDelegate> {
@public
	CGSize lastSize;
	int changes;
}
@end
@implementation SizeDelegate
- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
	lastSize = size;
	changes++;
}
- (void)drawInMTKView:(MTKView *)view {}
@end

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		[NSApplication sharedApplication];
		if (device == nil || [[NSScreen screens] count] == 0) {
			printf("no Metal device or screen\n");
			return 77;
		}
		NSWindow *window = [[ScaledWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
		MTKView *view = [[[MTKView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100) device:device] autorelease];
		const CGFloat screenScale = [NSScreen mainScreen].backingScaleFactor;
		CHECK(view.preferredDrawableSize.width == 200 * screenScale && view.preferredDrawableSize.height == 100 * screenScale,
		      "the preferred size without a window uses the screen scale");
		view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
		SizeDelegate *delegate = [[[SizeDelegate alloc] init] autorelease];
		view.delegate = delegate;
		view.paused = YES;
		view.enableSetNeedsDisplay = NO;
		[[window contentView] addSubview:view];
		[window makeKeyAndOrderFront:nil];
		const CGFloat scale = window.backingScaleFactor;
		CHECK(view.autoResizeDrawable, "autoResizeDrawable is YES by default");
		CHECK(view.preferredDrawableSize.width == 200 * scale && view.preferredDrawableSize.height == 100 * scale, "the preferred size uses the window backing scale: %gx%g", view.preferredDrawableSize.width, view.preferredDrawableSize.height);
		CHECK(view.drawableSize.width == 200 * scale && view.drawableSize.height == 100 * scale, "the drawable starts at the preferred size: %gx%g", view.drawableSize.width, view.drawableSize.height);

		[view setFrame:NSMakeRect(0, 0, 160, 90)];
		CHECK(view.drawableSize.width == 160 * scale && view.drawableSize.height == 90 * scale, "-setFrame: moves the drawable: %gx%g", view.drawableSize.width, view.drawableSize.height);
		CHECK(delegate->lastSize.width == 160 * scale && delegate->lastSize.height == 90 * scale, "the delegate heard the size of -setFrame:");

		[view setFrameSize:NSMakeSize(120, 70)];
		CHECK(view.drawableSize.width == 120 * scale && view.drawableSize.height == 70 * scale, "-setFrameSize: moves the drawable: %gx%g", view.drawableSize.width, view.drawableSize.height);
		CHECK(delegate->lastSize.width == 120 * scale && delegate->lastSize.height == 70 * scale, "the delegate heard the size of -setFrameSize:");

		// the window grows, and the view with it
		[view setFrame:[[window contentView] bounds]];
		int before = delegate->changes;
		[window setContentSize:NSMakeSize(300, 180)];
		CHECK(view.bounds.size.width == 300 && view.bounds.size.height == 180, "the autoresizing view follows the window: %gx%g", view.bounds.size.width, view.bounds.size.height);
		CHECK(view.drawableSize.width == 300 * scale && view.drawableSize.height == 180 * scale, "the window resize moves the drawable: %gx%g", view.drawableSize.width, view.drawableSize.height);
		CHECK(delegate->changes > before && delegate->lastSize.width == 300 * scale && delegate->lastSize.height == 180 * scale, "the delegate heard the window resize");

		// the same size again is not news
		before = delegate->changes;
		[view setFrameSize:NSMakeSize(300, 180)];
		CHECK(delegate->changes == before, "an unchanged size is not reported");

		// a view that does not follow keeps its drawable
		view.autoResizeDrawable = NO;
		view.drawableSize = CGSizeMake(64, 32);
		[view setFrameSize:NSMakeSize(250, 150)];
		CHECK(view.drawableSize.width == 64 && view.drawableSize.height == 32, "with autoResizeDrawable NO the drawable keeps its size: %gx%g", view.drawableSize.width, view.drawableSize.height);
		[window close];
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
