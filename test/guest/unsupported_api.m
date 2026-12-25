// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Needs a window system.
// What this implementation does not do is answered the way Metal documents it: the capability query
// says NO and the factory method returns nil, with an NSError where the method takes one. Also the
// capture manager, residency set of a Metal layer and CAMetalDisplayLink, and the MetalFX queries.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <MetalFX/MetalFX.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } } while (0)
// nil comes back, and an error says why
#define CHECK_FAILS(expr) do { NSError* error = nil; id result = (expr); CHECK(result == nil && error != nil); } while (0)

@interface LinkDelegate : NSObject <CAMetalDisplayLinkDelegate> {
@public
	int updates;
	int badUpdates;
}
@end

@implementation LinkDelegate
- (void)metalDisplayLink: (CAMetalDisplayLink*)link needsUpdate: (CAMetalDisplayLinkUpdate*)update
{
	if (update.drawable == nil || update.drawable.texture == nil || update.targetTimestamp <= 0) {
		badUpdates++;
	}
	updates++;
}
@end

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = [MTLCreateSystemDefaultDevice() autorelease];
		if (device == nil) {
			printf("no Metal device\n");
			return 1;
		}
		NSURL* url = [NSURL fileURLWithPath: @"/nonexistent"];

		CHECK(!device.supportsRaytracing);
		CHECK(!device.supportsDynamicLibraries);
		CHECK_FAILS([device newDynamicLibraryWithURL: url error: &error]);
		CHECK_FAILS([device newIOFileHandleWithURL: url error: &error]);
		CHECK_FAILS([device newIOCommandQueueWithDescriptor: [[MTLIOCommandQueueDescriptor new] autorelease] error: &error]);
		CHECK_FAILS([device newLogStateWithDescriptor: [[MTLLogStateDescriptor new] autorelease] error: &error]);
		CHECK([device newAccelerationStructureWithSize: 4096] == nil);
		CHECK([device newMTL4CommandQueue] == nil);
		CHECK([device.architecture.name isEqualToString: device.name]);
		CHECK(device.queryTimestampFrequency > 0);

		CHECK(MTLIOCreateCompressionContext("/nonexistent", MTLIOCompressionMethodZlib, MTLIOCompressionContextDefaultChunkSize()) == NULL);

		CHECK(![MTLFXSpatialScalerDescriptor supportsDevice: device]);
		CHECK(![MTLFXTemporalScalerDescriptor supportsDevice: device]);
		CHECK([[[MTLFXSpatialScalerDescriptor new] autorelease] newSpatialScalerWithDevice: device] == nil);

		MTLCaptureManager* capture = MTLCaptureManager.sharedCaptureManager;
		CHECK(![capture supportsDestination: MTLCaptureDestinationDeveloperTools]);
		id<MTLCaptureScope> scope = [[capture newCaptureScopeWithDevice: device] autorelease];
		CHECK(scope != nil && scope.device == device && scope.commandQueue == nil);
		scope.label = @"frame";
		[scope beginScope];
		[scope endScope];
		capture.defaultCaptureScope = scope;
		CHECK(capture.defaultCaptureScope == scope && [scope.label isEqualToString: @"frame"]);
		[capture startCaptureWithScope: scope];
		CHECK(!capture.isCapturing);

		CAMetalLayer* layer = [CAMetalLayer layer];
		CHECK(layer.residencySet == nil);
		layer.device = device;
		layer.drawableSize = CGSizeMake(16, 16);
		id<MTLResidencySet> residency = layer.residencySet;
		CHECK(residency != nil && layer.residencySet == residency);

		// drawables come from a layer which is in a window
		[NSApplication sharedApplication];
		NSWindow* window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 64, 64)
			styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
		window.releasedWhenClosed = NO;
		NSView* host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 64, 64)] autorelease];
		host.layer = layer;
		host.wantsLayer = YES;
		window.contentView = host;
		[window makeKeyAndOrderFront: nil];
		[NSRunLoop.currentRunLoop runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];

		LinkDelegate* delegate = [[LinkDelegate new] autorelease];
		CAMetalDisplayLink* link = [[[CAMetalDisplayLink alloc] initWithMetalLayer: layer] autorelease];
		CHECK(!link.paused && link.preferredFrameLatency == 2);
		link.delegate = delegate;
		[link addToRunLoop: NSRunLoop.currentRunLoop forMode: NSDefaultRunLoopMode];
		NSDate* limit = [NSDate dateWithTimeIntervalSinceNow: 5];
		while (delegate->updates < 3 && limit.timeIntervalSinceNow > 0) {
			[NSRunLoop.currentRunLoop runMode: NSDefaultRunLoopMode beforeDate: limit];
		}
		CHECK(delegate->updates >= 3 && delegate->badUpdates == 0);
		if (delegate->updates < 3 || delegate->badUpdates != 0) {
			printf("display link: %d updates, %d bad\n", delegate->updates, delegate->badUpdates);
		}
		[link invalidate];
		int seen = delegate->updates;
		[NSRunLoop.currentRunLoop runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
		CHECK(delegate->updates == seen);
	}
	printf(g_failures ? "FAILED (%d)\n" : "PASS\n", g_failures);
	return g_failures != 0;
}
