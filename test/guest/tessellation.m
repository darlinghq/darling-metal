// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Draws tess-2.4.metallib from the task fixtures. Pass its path as the first argument.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

#include <stdint.h>
#include <stdio.h>

typedef struct {
	float position[4];
	float uv[2];
} ControlPoint;

int main(int argc, char** argv) {
	@autoreleasepool {
		if (argc != 2) return 2;
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) return 77;
		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithURL: [NSURL fileURLWithPath: @(argv[1])] error: &error];
		if (library == nil) {
			NSLog(@"FAIL library: %@", error);
			return 1;
		}
		MTLRenderPipelineDescriptor* descriptor = [[MTLRenderPipelineDescriptor alloc] init];
		descriptor.vertexFunction = [library newFunctionWithName: @"triPatch"];
		descriptor.fragmentFunction = [library newFunctionWithName: @"shade"];
		descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
		descriptor.tessellationPartitionMode = MTLTessellationPartitionModeInteger;
		descriptor.tessellationFactorStepFunction = MTLTessellationFactorStepFunctionPerPatch;
		descriptor.tessellationOutputWindingOrder = MTLWindingClockwise;
		MTLVertexDescriptor* vertex = [MTLVertexDescriptor vertexDescriptor];
		vertex.attributes[0].format = MTLVertexFormatFloat4;
		vertex.attributes[0].bufferIndex = 0;
		vertex.attributes[1].format = MTLVertexFormatFloat2;
		vertex.attributes[1].offset = 16;
		vertex.attributes[1].bufferIndex = 0;
		vertex.attributes[2].format = MTLVertexFormatFloat4;
		vertex.attributes[2].bufferIndex = 1;
		vertex.layouts[0].stride = sizeof(ControlPoint);
		vertex.layouts[0].stepFunction = MTLVertexStepFunctionPerPatchControlPoint;
		vertex.layouts[1].stride = 4 * sizeof(float);
		vertex.layouts[1].stepFunction = MTLVertexStepFunctionPerPatch;
		descriptor.vertexDescriptor = vertex;
		id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor: descriptor error: &error];
		if (pipeline == nil) {
			NSLog(@"FAIL pipeline: %@", error);
			return 1;
		}
		const ControlPoint points[] = {
			{ { -3, -3, 0, 1 }, { 0, 0 } }, { { -2, -3, 0, 1 }, { 0, 0 } }, { { -3, -2, 0, 1 }, { 0, 0 } },
			{ { -1, -1, 0, 1 }, { 0, 0 } }, { { 1, -1, 0, 1 }, { 1, 0 } }, { { 0, 1, 0, 1 }, { .5f, 1 } },
		};
		const float tints[] = { 0, 0, 0, 1, 0, 0, 0, 1 };
		const uint16_t factors[] = { 0, 0, 0, 0, 0x3c00, 0x3c00, 0x3c00, 0x3c00 };
		id<MTLBuffer> pointBuffer = [device newBufferWithBytes: points length: sizeof(points) options: MTLResourceStorageModeShared];
		id<MTLBuffer> tintBuffer = [device newBufferWithBytes: tints length: sizeof(tints) options: MTLResourceStorageModeShared];
		id<MTLBuffer> factorBuffer = [device newBufferWithBytes: factors length: sizeof(factors) options: MTLResourceStorageModeShared];
		MTLTextureDescriptor* textureDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:
			MTLPixelFormatRGBA8Unorm width: 16 height: 16 mipmapped: NO];
		textureDescriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
		textureDescriptor.storageMode = MTLStorageModeManaged;
		id<MTLTexture> target = [device newTextureWithDescriptor: textureDescriptor];
		MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = target;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor: pass];
		[encoder setRenderPipelineState: pipeline];
		[encoder setVertexBuffer: pointBuffer offset: 0 atIndex: 0];
		[encoder setVertexBuffer: tintBuffer offset: 0 atIndex: 1];
		[encoder setTessellationFactorBuffer: factorBuffer offset: 0 instanceStride: 0];
		[encoder drawPatches: 3 patchStart: 1 patchCount: 1 patchIndexBuffer: nil
			patchIndexBufferOffset: 0 instanceCount: 1 baseInstance: 0];
		[encoder endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		uint32_t pixels[16 * 16];
		[target getBytes: pixels bytesPerRow: 16 * sizeof(uint32_t)
			fromRegion: MTLRegionMake2D(0, 0, 16, 16) mipmapLevel: 0];
		size_t red = 0;
		for (size_t i = 0; i < 16 * 16; ++i) red += pixels[i] == 0xff0000ffu;
		if (commands.status != MTLCommandBufferStatusCompleted || red != 128) {
			printf("FAIL tessellation draw: status=%lu red=%zu\n", (unsigned long)commands.status, red);
			return 1;
		}
		puts("PASS tessellation draw");
		return 0;
	}
}
