// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Every command encoder takes debug groups and signposts (-[MTLCommandEncoder pushDebugGroup:], popDebugGroup and
// insertDebugSignpost:), which name spans of commands for capture tools and change nothing about the commands. The
// encoders of a blit, a compute and a render pass, and a parallel render pass, accept them around real commands, and the
// command buffer still completes. The expectations follow Apple's public documentation of MTLCommandEncoder.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static void annotate(id<MTLCommandEncoder> encoder, const char *kind) {
	CHECK([encoder respondsToSelector:@selector(pushDebugGroup:)] && [encoder respondsToSelector:@selector(popDebugGroup)] &&
	      [encoder respondsToSelector:@selector(insertDebugSignpost:)], "%s takes debug groups and signposts", kind);
	[encoder pushDebugGroup:@"outer"];
	[encoder insertDebugSignpost:@"a marker"];
	[encoder pushDebugGroup:@"inner"];
	[encoder popDebugGroup];
	[encoder popDebugGroup];
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("no Metal device\n");
			return 77;
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLBuffer> buffer = [device newBufferWithLength:64 options:MTLResourceStorageModeShared];
		MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:4 height:4 mipmapped:NO];
		descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
		id<MTLTexture> target = [device newTextureWithDescriptor:descriptor];

		id<MTLCommandBuffer> commands = [queue commandBuffer];

		id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
		[blit pushDebugGroup:@"fill"];
		[blit fillBuffer:buffer range:NSMakeRange(0, 64) value:0x5A];
		annotate(blit, "a blit encoder");
		[blit popDebugGroup];
		[blit endEncoding];

		id<MTLComputeCommandEncoder> compute = [commands computeCommandEncoder];
		annotate(compute, "a compute encoder");
		[compute endEncoding];

		MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = target;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].clearColor = MTLClearColorMake(1, 0, 0, 1);
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		id<MTLRenderCommandEncoder> render = [commands renderCommandEncoderWithDescriptor:pass];
		annotate(render, "a render encoder");
		[render endEncoding];

		id<MTLParallelRenderCommandEncoder> parallel = [commands parallelRenderCommandEncoderWithDescriptor:pass];
		annotate(parallel, "a parallel render encoder");
		[parallel endEncoding];

		[commands commit];
		[commands waitUntilCompleted];
		CHECK(commands.status == MTLCommandBufferStatusCompleted, "the command buffer completed: %s", commands.error.description.UTF8String);
		CHECK(((const uint8_t *) buffer.contents)[7] == 0x5A, "the commands in a debug group ran");
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
