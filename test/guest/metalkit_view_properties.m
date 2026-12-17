// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// The properties of an MTKView that Metal keeps in the layer of the view (the color pixel format, the device, the drawable
// size, framebuffer only) hold what they are given, also on a view that was decoded from an archive, as a view of a nib is,
// and before it is in a window. Applications set them while they set the view up, and read them later to make textures
// and pipelines that match the view. The expectations follow Apple's public documentation of MTKView.
// Exits 77 when there is no Metal device or no window system.
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static void exercise(MTKView *view, id<MTLDevice> device, const char *how) {
	view.colorPixelFormat = MTLPixelFormatBGRA8Unorm_sRGB;
	CHECK(view.colorPixelFormat == MTLPixelFormatBGRA8Unorm_sRGB, "%s: the color pixel format reads back: %lu", how, (unsigned long) view.colorPixelFormat);
	view.depthStencilPixelFormat = MTLPixelFormatDepth32Float;
	CHECK(view.depthStencilPixelFormat == MTLPixelFormatDepth32Float, "%s: the depth pixel format reads back", how);
	view.device = device;
	CHECK(view.device == device, "%s: the device reads back", how);
	view.framebufferOnly = NO;
	CHECK(!view.framebufferOnly, "%s: framebufferOnly reads back", how);
	view.drawableSize = CGSizeMake(64, 32);
	CHECK(view.drawableSize.width == 64 && view.drawableSize.height == 32, "%s: the drawable size reads back", how);
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("no Metal device\n");
			return 77;
		}
		[NSApplication sharedApplication];

		MTKView *framed = [[[MTKView alloc] initWithFrame:NSMakeRect(0, 0, 100, 50)] autorelease];
		exercise(framed, device, "initWithFrame:");

		// a view decoded from an archive, as the views of a nib are
		NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 50)] autorelease]];
		NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData:archive] autorelease];
		[unarchiver setClass:[MTKView class] forClassName:@"NSView"];
		MTKView *decoded = [unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey];
		CHECK([decoded isKindOfClass:[MTKView class]], "the archive decodes into an MTKView");
		exercise(decoded, device, "initWithCoder:");
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
