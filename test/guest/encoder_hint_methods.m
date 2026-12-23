// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// Debugging and optimization-hint messages of command queues, command buffers, buffers and blit encoders, and the
// barriers of a render encoder, as Apple's public documentation describes them: they are accepted and do not change
// the results. Prints OK, or the failures, with exit status 0 for OK.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		CHECK(device != nil);
		if (!device)
			return 1;
		id<MTLCommandQueue> queue = [device newCommandQueue];
		[queue insertDebugCaptureBoundary];

		id<MTLBuffer> buffer = [device newBufferWithLength:16 options:MTLResourceStorageModeShared];
		[buffer addDebugMarker:@"data" range:NSMakeRange(0, 16)];
		[buffer removeAllDebugMarkers];

		MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:4 height:4 mipmapped:NO];
		descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
		id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];

		id<MTLCommandBuffer> commands = [queue commandBuffer];
		[commands pushDebugGroup:@"frame"];

		MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = texture;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].clearColor = MTLClearColorMake(1, 0, 0, 1);
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		id<MTLRenderCommandEncoder> render = [commands renderCommandEncoderWithDescriptor:pass];
		id<MTLResource> resources[] = { buffer };
		[render memoryBarrierWithResources:resources count:1 afterStages:MTLRenderStageVertex beforeStages:MTLRenderStageFragment];
		[render endEncoding];

		id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
		[blit optimizeContentsForGPUAccess:texture];
		[blit optimizeContentsForGPUAccess:texture slice:0 level:0];
		[blit optimizeContentsForCPUAccess:texture];
		[blit optimizeContentsForCPUAccess:texture slice:0 level:0];
		[blit synchronizeResource:texture];
		[blit endEncoding];

		[commands popDebugGroup];
		[commands commit];
		[commands waitUntilCompleted];
		CHECK(commands.status == MTLCommandBufferStatusCompleted);

		NSUInteger messages = 0;
		for (id message in commands.logs)
			messages++;
		CHECK(messages == 0);

		uint8_t pixel[4];
		[texture getBytes:pixel bytesPerRow:16 fromRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0];
		CHECK(pixel[0] == 255 && pixel[1] == 0 && pixel[3] == 255);
	}

	if (!failures)
		printf("OK\n");
	return failures != 0;
}
