// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/Metal.h>

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = [MTLCreateSystemDefaultDevice() autorelease];
		if (!device) return 77;

		id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLBuffer> buffer = [[device newBufferWithLength: 8 options: MTLResourceStorageModeShared] autorelease];
		if (!buffer) return 1;
		memset(buffer.contents, 0, buffer.length);
		id foreign = [[[NSObject alloc] init] autorelease];
		id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
		[blit optimizeContentsForGPUAccess: (id<MTLTexture>)foreign];
		[blit optimizeContentsForGPUAccess: nil slice: 4 level: 4];
		[blit optimizeContentsForCPUAccess: nil];
		[blit optimizeContentsForCPUAccess: (id<MTLTexture>)foreign slice: 4 level: 4];
		[blit optimizeIndirectCommandBuffer: nil withRange: NSMakeRange(1, 1)];
		[blit fillBuffer: nil range: NSMakeRange(0, 4) value: 0xff];
		[blit fillBuffer: (id<MTLBuffer>)foreign range: NSMakeRange(0, 4) value: 0xff];
		[blit fillBuffer: buffer range: NSMakeRange(5, NSUIntegerMax) value: 0xa5];
		[blit endEncoding];

		MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:
			MTLPixelFormatRGBA8Unorm width: 4 height: 4 mipmapped: NO];
		descriptor.usage = MTLTextureUsageRenderTarget;
		id<MTLTexture> target = [[device newTextureWithDescriptor: descriptor] autorelease];
		MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = target;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		id<MTLRenderCommandEncoder> render = [commands renderCommandEncoderWithDescriptor: pass];
		if (!target || !render) return 1;
		id<MTLResource> resources[] = { foreign };
		[render memoryBarrierWithResources: resources count: 1 afterStages: MTLRenderStageFragment
			beforeStages: MTLRenderStageFragment];
		[render endEncoding];
		[commands commit];
		[commands waitUntilCompleted];

		MTLArgumentDescriptor* argument = [MTLArgumentDescriptor argumentDescriptor];
		argument.dataType = MTLDataTypePointer;
		id<MTLArgumentEncoder> encoder = [[device newArgumentEncoderWithArguments: @[argument]] autorelease];
		if (!encoder) return 1;
		id<MTLBuffer> argumentStorage = [[device newBufferWithLength: encoder.encodedLength
			options: MTLResourceStorageModeShared] autorelease];
		if (!argumentStorage) return 1;
		[encoder setArgumentBuffer: argumentStorage offset: 0];
		[encoder setBuffer: buffer offset: 3 atIndex: 0];
		[encoder setArgumentBuffer: (id<MTLBuffer>)foreign offset: 0];
		[encoder setBuffer: (id<MTLBuffer>)foreign offset: 0 atIndex: 0];
		[encoder setTexture: target atIndex: 0];
		[encoder setSamplerState: nil atIndex: 0];
		[encoder setComputePipelineState: nil atIndex: 0];
		[encoder setRenderPipelineState: nil atIndex: 0];
		[encoder setIndirectCommandBuffer: nil atIndex: 0];

		const uint8_t expected[] = { 0, 0, 0, 0, 0, 0xa5, 0xa5, 0xa5 };
		uint64_t address = 0;
		memcpy(&address, argumentStorage.contents, sizeof(address));
		BOOL ok = commands.status == MTLCommandBufferStatusCompleted
			&& memcmp(buffer.contents, expected, sizeof(expected)) == 0
			&& address == buffer.gpuAddress + 3;
		puts(ok ? "PASS" : "FAIL: encoder compatibility");
		return ok ? 0 : 1;
	}
}
