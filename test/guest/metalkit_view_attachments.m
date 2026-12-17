// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// The render pass descriptor of an MTKView draws into the depth and stencil texture the view makes for its
// depthStencilPixelFormat, and, with a sampleCount above 1, into a multisample color texture that is resolved into the
// drawable. The textures follow the drawable size. The expectations follow Apple's public documentation of MTKView
// (currentRenderPassDescriptor, depthStencilTexture, multisampleColorTexture, depthStencilPixelFormat, sampleCount).
// Needs a window system. Exits 77 when there is no Metal device or no screen.
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface QuietDelegate : NSObject <MTKViewDelegate>
@end
@implementation QuietDelegate
- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {}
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
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 64, 32) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
		MTKView *view = [[[MTKView alloc] initWithFrame:NSMakeRect(0, 0, 64, 32) device:device] autorelease];
		[[window contentView] addSubview:view];
		[window makeKeyAndOrderFront:nil];
		view.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
		view.drawableSize = CGSizeMake(64, 32);

		// no depth format: no depth texture, no depth attachment
		MTLRenderPassDescriptor *plain = view.currentRenderPassDescriptor;
		CHECK(plain != nil && view.depthStencilTexture == nil && plain.depthAttachment.texture == nil && view.multisampleColorTexture == nil,
		      "a plain view has no depth or multisample texture");
		CHECK(plain.colorAttachments[0].texture != nil && plain.colorAttachments[0].resolveTexture == nil, "the color attachment is the drawable");

		// a depth format
		view.depthStencilPixelFormat = MTLPixelFormatDepth32Float;
		view.clearDepth = 0.25;
		MTLRenderPassDescriptor *withDepth = view.currentRenderPassDescriptor;
		id<MTLTexture> depth = view.depthStencilTexture;
		CHECK(depth != nil && depth.pixelFormat == MTLPixelFormatDepth32Float && depth.width == 64 && depth.height == 32, "a depth texture of the drawable size");
		CHECK(withDepth.depthAttachment.texture == depth && withDepth.depthAttachment.loadAction == MTLLoadActionClear && withDepth.depthAttachment.clearDepth == 0.25,
		      "the depth attachment clears to clearDepth");
		CHECK(withDepth.stencilAttachment.texture == nil, "no stencil attachment for a depth-only format");
		CHECK(view.depthStencilTexture == depth, "the texture is kept from one call to the next");

		// a combined format has a stencil attachment too
		view.depthStencilPixelFormat = MTLPixelFormatDepth32Float_Stencil8;
		view.clearStencil = 7;
		MTLRenderPassDescriptor *withStencil = view.currentRenderPassDescriptor;
		CHECK(withStencil.stencilAttachment.texture != nil && withStencil.stencilAttachment.clearStencil == 7 && withStencil.depthAttachment.texture == withStencil.stencilAttachment.texture,
		      "a depth and stencil format fills both attachments");

		// the texture follows the drawable
		// the drawable of a frame is kept until the frame is drawn
		QuietDelegate *delegate = [[[QuietDelegate alloc] init] autorelease];
		view.delegate = delegate;
		view.paused = YES;
		view.enableSetNeedsDisplay = NO;
		[view draw];
		view.drawableSize = CGSizeMake(80, 40);
		view.depthStencilPixelFormat = MTLPixelFormatDepth32Float;
		id<MTLTexture> resized = view.currentRenderPassDescriptor.depthAttachment.texture;
		CHECK(resized != nil && resized.width == 80 && resized.height == 40, "the depth texture follows the drawable size: %lux%lu", (unsigned long) resized.width, (unsigned long) resized.height);

		// multisampling
		view.sampleCount = 4;
		MTLRenderPassDescriptor *multi = view.currentRenderPassDescriptor;
		id<MTLTexture> color = view.multisampleColorTexture;
		CHECK(color != nil && color.sampleCount == 4 && color.textureType == MTLTextureType2DMultisample && color.width == 80, "a multisample color texture");
		CHECK(multi.colorAttachments[0].texture == color && multi.colorAttachments[0].resolveTexture != nil && multi.colorAttachments[0].storeAction == MTLStoreActionMultisampleResolve,
		      "the multisample texture resolves into the drawable");
		CHECK(multi.depthAttachment.texture.sampleCount == 4, "the depth texture has the sample count");

		// the descriptor draws: clear and present
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:multi];
		[encoder endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		CHECK(commands.status == MTLCommandBufferStatusCompleted, "a pass with the descriptor completes: %s", commands.error.description.UTF8String);
		[window close];
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
