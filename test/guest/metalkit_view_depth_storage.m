// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// The depth and stencil texture of an MTKView follows depthStencilStorageMode for every sample count. Apple's default is
// Private for sample counts 1 and 4, and Shared is accepted with a sampleCount of 4: the texture is then a Shared
// 2DMultisample texture that getBytes reads without raising (black-box probe P7 on macOS 26.1; Chess depends on it),
// giving every sample of every pixel (probes P8 and P11: the depth only, also for Depth32Float_Stencil8).
// Needs a window system. Exits 77 when there is no Metal device or no screen.
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		[NSApplication sharedApplication];
		if (device == nil || [[NSScreen screens] count] == 0) {
			printf("no Metal device or screen\n");
			return 77;
		}
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 64, 32) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
		MTKView *view = [[[MTKView alloc] initWithFrame:NSMakeRect(0, 0, 64, 32) device:device] autorelease];
		[[window contentView] addSubview:view];
		[window makeKeyAndOrderFront:nil];
		view.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
		view.drawableSize = CGSizeMake(64, 32);

		CHECK(view.depthStencilStorageMode == MTLStorageModePrivate, "the default storage mode is Private: %lu", (unsigned long) view.depthStencilStorageMode);

		MTLPixelFormat formats[2] = { MTLPixelFormatDepth32Float, MTLPixelFormatDepth32Float_Stencil8 };
		for (int i = 0; i < 2; i++) {
			view.depthStencilPixelFormat = formats[i];
			view.sampleCount = 4;
			view.depthStencilStorageMode = MTLStorageModePrivate;
			view.depthStencilStorageMode = MTLStorageModeShared;
			CHECK(view.depthStencilStorageMode == MTLStorageModeShared, "Shared is accepted");
			(void) view.currentRenderPassDescriptor;
			id<MTLTexture> depth = view.depthStencilTexture;
			CHECK(depth != nil, "format %d: a depth texture", i);
			if (depth == nil) {
				continue;
			}
			CHECK(depth.storageMode == MTLStorageModeShared, "format %d: the texture is Shared: %lu", i, (unsigned long) depth.storageMode);
			CHECK(depth.textureType == MTLTextureType2DMultisample && depth.sampleCount == 4, "format %d: a 4 sample 2DMultisample texture", i);

			// Clear the depth to 0.25 and read two pixels back. getBytes gives every sample of a pixel, adjacent, so a
			// row of two pixels is 2 * 4 floats and bytesPerRow 32 packs them densely (black-box probe P8 on macOS 26.1).
			MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
			pass.depthAttachment.texture = depth;
			pass.depthAttachment.loadAction = MTLLoadActionClear;
			pass.depthAttachment.storeAction = MTLStoreActionStore;
			pass.depthAttachment.clearDepth = 0.25;
			if (i == 1) {
				pass.stencilAttachment.texture = depth;
				pass.stencilAttachment.loadAction = MTLLoadActionClear;
				pass.stencilAttachment.storeAction = MTLStoreActionStore;
			}
			id<MTLCommandBuffer> commands = [[device newCommandQueue] commandBuffer];
			[[commands renderCommandEncoderWithDescriptor:pass] endEncoding];
			[commands commit];
			[commands waitUntilCompleted];

			float samples[8];
			for (int s = 0; s < 8; s++) {
				samples[s] = -7.0f;
			}
			@try {
				[depth getBytes:samples bytesPerRow:32 fromRegion:MTLRegionMake2D(3, 2, 2, 1) mipmapLevel:0];
			} @catch (NSException *e) {
				CHECK(0, "format %d: getBytes raised %s", i, e.description.UTF8String);
			}
			for (int s = 0; s < 8; s++) {
				CHECK(samples[s] == 0.25f, "format %d: sample %d reads %g, not the cleared 0.25", i, s, samples[s]);
			}

			CHECK(view.depthStencilTexture == depth, "format %d: the texture is kept", i);

			// back to Private: the texture is made again
			view.depthStencilStorageMode = MTLStorageModePrivate;
			(void) view.currentRenderPassDescriptor;
			CHECK(view.depthStencilTexture.storageMode == MTLStorageModePrivate && view.depthStencilTexture != depth, "format %d: Private again", i);
		}
		[window close];
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
