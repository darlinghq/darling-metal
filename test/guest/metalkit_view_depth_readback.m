// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// The depth that a pass draws into the depth texture of an MTKView, with the store action of the pass set to store, can be
// read back with getBytes on view.depthStencilTexture after the frame has completed: the view returns the texture it
// drew into, not a new one, when asked outside of a draw. The drawn triangle covers the view at depth 0.25 over a clear of
// 1.0. Needs a window system. Exits 77 when there is no Metal device or no screen.
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static NSString *const source =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "vertex float4 fullscreen(uint i [[vertex_id]]) {\n"
    "    float2 p = float2((i << 1) & 2, i & 2);\n"
    "    return float4(p * 2.0f - 1.0f, 0.25f, 1.0f);\n"
    "}\n"
    "fragment float4 shade() { return float4(0.0f, 1.0f, 0.0f, 1.0f); }\n";

@interface DepthDelegate : NSObject <MTKViewDelegate> {
@public
	id<MTLCommandQueue> queue;
	id<MTLRenderPipelineState> pipeline;
	id<MTLDepthStencilState> state;
	int frames;
}
@end
@implementation DepthDelegate
- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {}
- (void)drawInMTKView:(MTKView *)view {
	MTLRenderPassDescriptor *pass = view.currentRenderPassDescriptor;
	if (pass == nil) {
		return;
	}
	pass.depthAttachment.storeAction = MTLStoreActionStore;
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:pass];
	[encoder setRenderPipelineState:pipeline];
	[encoder setDepthStencilState:state];
	[encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
	[encoder endEncoding];
	[commands presentDrawable:view.currentDrawable];
	[commands commit];
	[commands waitUntilCompleted];
	frames++;
}
@end

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		[NSApplication sharedApplication];
		if (device == nil || [[NSScreen screens] count] == 0) {
			printf("no Metal device or screen\n");
			return 77;
		}
		NSError *error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource:source options:nil error:&error];
		CHECK(library != nil, "the source compiles: %s", error.description.UTF8String);
		if (library == nil) {
			return 1;
		}
		NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 64, 32) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
		MTKView *view = [[[MTKView alloc] initWithFrame:NSMakeRect(0, 0, 64, 32) device:device] autorelease];
		[[window contentView] addSubview:view];
		[window makeKeyAndOrderFront:nil];
		view.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
		view.depthStencilPixelFormat = MTLPixelFormatDepth32Float;
		view.depthStencilStorageMode = MTLStorageModeShared;
		view.clearDepth = 1.0;
		view.drawableSize = CGSizeMake(64, 32);

		MTLRenderPipelineDescriptor *pipelineDescriptor = [[MTLRenderPipelineDescriptor alloc] init];
		pipelineDescriptor.vertexFunction = [library newFunctionWithName:@"fullscreen"];
		pipelineDescriptor.fragmentFunction = [library newFunctionWithName:@"shade"];
		pipelineDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
		pipelineDescriptor.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
		MTLDepthStencilDescriptor *stateDescriptor = [[MTLDepthStencilDescriptor alloc] init];
		stateDescriptor.depthCompareFunction = MTLCompareFunctionLess;
		stateDescriptor.depthWriteEnabled = YES;
		DepthDelegate *delegate = [[[DepthDelegate alloc] init] autorelease];
		delegate->queue = [device newCommandQueue];
		delegate->pipeline = [device newRenderPipelineStateWithDescriptor:pipelineDescriptor error:&error];
		delegate->state = [device newDepthStencilStateWithDescriptor:stateDescriptor];
		CHECK(delegate->pipeline != nil && delegate->state != nil, "the pipeline is made: %s", error.description.UTF8String);
		if (delegate->pipeline == nil) {
			return 1;
		}
		view.delegate = delegate;
		view.paused = YES;
		view.enableSetNeedsDisplay = NO;
		[view draw];
		[view draw];
		CHECK(delegate->frames == 2, "two frames were drawn (%d)", delegate->frames);

		float value = -1;
		id<MTLTexture> depth = view.depthStencilTexture;
		CHECK(depth != nil && depth.width == 64 && depth.height == 32, "the depth texture is the drawable's size");
		[depth getBytes:&value bytesPerRow:64 * 4 fromRegion:MTLRegionMake2D(20, 10, 1, 1) mipmapLevel:0];
		CHECK(value > 0.249f && value < 0.251f, "the depth of the last frame is 0.25 (got %f)", value);
		// asking again, outside of a draw, gives the same texture
		CHECK(view.depthStencilTexture == depth, "the view returns the texture it drew into");
		[window close];
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
