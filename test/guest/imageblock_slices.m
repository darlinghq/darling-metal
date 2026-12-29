// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static NSString* const source =
	@"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"struct Cell { float other; half2 value; };\n"
	"kernel void copySlice(imageblock<Cell> block, texture2d<half, access::write> texture [[texture(0)]],\n"
	"  device float2* output [[buffer(0)]], ushort2 local [[thread_position_in_threadgroup]]) {\n"
	"  threadgroup_imageblock Cell* cell = block.data(local);\n"
	"  cell->value = half2(local + ushort2(1));\n"
	"  threadgroup_barrier(mem_flags::mem_threadgroup_imageblock);\n"
	"  output[4 * local.y + local.x] = float2(cell->value);\n"
	"  if (all(local == 0)) texture.write(block.slice(cell->value, ushort2(2, 3)), uint2(1));\n"
	"}\n";

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) return 77;

		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource: source options: nil error: &error];
		id<MTLFunction> function = [library newFunctionWithName: @"copySlice"];
		id<MTLComputePipelineState> pipeline = function ? [device newComputePipelineStateWithFunction: function error: &error] : nil;
		if (pipeline == nil) {
			printf("FAIL creating imageblock pipeline: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}

		MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA32Float
			width: 5 height: 5 mipmapped: NO];
		descriptor.storageMode = MTLStorageModeShared;
		descriptor.usage = MTLTextureUsageShaderWrite;
		id<MTLTexture> texture = [device newTextureWithDescriptor: descriptor];
		id<MTLBuffer> buffer = [device newBufferWithLength: 4 * 4 * 2 * sizeof(float) options: MTLResourceStorageModeShared];
		if (texture == nil || buffer == nil) {
			puts("FAIL allocating imageblock outputs");
			return 1;
		}
		float pixels[5][5][4] = { 0 };
		const MTLRegion region = MTLRegionMake2D(0, 0, 5, 5);
		[texture replaceRegion: region mipmapLevel: 0 withBytes: pixels bytesPerRow: sizeof(pixels[0])];

		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
		[encoder setComputePipelineState: pipeline];
		[encoder setImageblockWidth: 4 height: 4];
		[encoder setBuffer: buffer offset: 0 atIndex: 0];
		[encoder setTexture: texture atIndex: 0];
		[encoder dispatchThreadgroups: MTLSizeMake(1, 1, 1) threadsPerThreadgroup: MTLSizeMake(4, 4, 1)];
		[encoder endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		if (commands.status != MTLCommandBufferStatusCompleted) {
			puts("FAIL executing imageblock commands");
			return 1;
		}
		[texture getBytes: pixels bytesPerRow: sizeof(pixels[0]) fromRegion: region mipmapLevel: 0];
		const float (*values)[4][2] = (const float (*)[4][2])buffer.contents;
		for (unsigned y = 0; y < 4; ++y) {
			for (unsigned x = 0; x < 4; ++x) {
				if (values[y][x][0] != x + 1 || values[y][x][1] != y + 1) {
					printf("FAIL buffer cell %u,%u\n", x, y);
					return 1;
				}
			}
		}
		for (unsigned y = 0; y < 5; ++y) {
			for (unsigned x = 0; x < 5; ++x) {
				const BOOL inside = x >= 1 && x < 3 && y >= 1 && y < 4;
				if (pixels[y][x][0] != (inside ? x : 0) || pixels[y][x][1] != (inside ? y : 0)
						|| pixels[y][x][2] != 0 || pixels[y][x][3] != (inside ? 1 : 0)) {
					printf("FAIL texture pixel %u,%u\n", x, y);
					return 1;
				}
			}
		}
		puts("OK");
		return 0;
	}
}
