// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

#include <stdint.h>
#include <stdio.h>

#define CHECK(condition) do { \
	if (!(condition)) { fprintf(stderr, "FAIL %s\n", #condition); return 1; } \
} while (0)

int main(int argc, char **argv)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) {
			puts("SKIP no Metal device");
			return 0;
		}
		NSString *directory = [[NSString stringWithUTF8String:argv[0]] stringByDeletingLastPathComponent];
		NSString *path = argc > 1 ? [NSString stringWithUTF8String:argv[1]]
			: [directory stringByAppendingPathComponent:@"texture-atomics-3.2.metallib"];
		NSError *error = nil;
		id<MTLLibrary> library = [device newLibraryWithFile:path error:&error];
		CHECK(library && !error);
		id<MTLFunction> function = [library newFunctionWithName:@"a_2d_uint"];
		CHECK(function);
		id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:function error:&error];
		CHECK(pipeline && !error);

		MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Uint
			width:2 height:2 mipmapped:NO];
		descriptor.storageMode = MTLStorageModeShared;
		descriptor.usage = MTLTextureUsageShaderAtomic;
		id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
		CHECK(texture);

		uint32_t value = 7;
		id<MTLBuffer> input = [device newBufferWithBytes:&value length:sizeof(value) options:MTLResourceStorageModeShared];
		id<MTLBuffer> output = [device newBufferWithLength:12 * sizeof(uint32_t) options:MTLResourceStorageModeShared];
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLCommandBuffer> command = [queue commandBuffer];
		id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
		[encoder setComputePipelineState:pipeline];
		[encoder setTexture:texture atIndex:0];
		[encoder setBuffer:output offset:0 atIndex:0];
		[encoder setBuffer:input offset:0 atIndex:1];
		[encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
		[encoder endEncoding];
		[command commit];
		[command waitUntilCompleted];
		CHECK(command.status == MTLCommandBufferStatusCompleted);
		const uint32_t *results = (const uint32_t *)output.contents;
		CHECK(results[2] == 7 && results[3] == 14);
		uint32_t texel = 0;
		[texture getBytes:&texel bytesPerRow:sizeof(texel) fromRegion:MTLRegionMake2D(0, 1, 1, 1) mipmapLevel:0];
		CHECK(texel == 5);

		descriptor.pixelFormat = MTLPixelFormatRGBA8Unorm;
		CHECK([device newTextureWithDescriptor:descriptor] == nil);
		puts("PASS texture atomic add, texel readback and unsupported format");
	}
	return 0;
}
