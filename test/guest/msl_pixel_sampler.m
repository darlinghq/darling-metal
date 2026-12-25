// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Copyright (C) 2026 Lubos Dolezel
//
// A fragment function samples a texture through a constant sampler that takes coordinates in texels
// (coord::pixel). The Metal Shading Language specification allows such a sampler with sample() and reads the base
// level with it. The texture has two levels with different contents; every fragment must get the texel of level 0
// at its own position.
// Prints PASS/FAIL lines; exits 77 without a Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdint.h>

static NSString* const source = @
	"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"struct Out { float4 position [[position]]; };\n"
	"vertex Out fullscreen(uint id [[vertex_id]]) {\n"
	"	float2 p = float2((id << 1) & 2, id & 2);\n"
	"	Out out;\n"
	"	out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);\n"
	"	return out;\n"
	"}\n"
	"fragment float4 copyTexels(Out in [[stage_in]], texture2d<float> image [[texture(0)]]) {\n"
	"	constexpr sampler texels(coord::pixel, filter::nearest, address::clamp_to_edge);\n"
	"	return image.sample(texels, in.position.xy);\n"
	"}\n";

enum { size = 8 };

static int failures = 0;

static void expect(BOOL condition, const char* what)
{
	printf("%s: %s\n", condition ? "PASS" : "FAIL", what);
	if (!condition) {
		failures++;
	}
}

static uint32_t texel(uint32_t level, uint32_t x, uint32_t y)
{
	return 0xff000000u | ((level ? 0xffu : 0x00u) << 16) | ((y * 32) << 8) | (x * 32);
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}
		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource: source options: nil error: &error];
		expect(library != nil, "the library compiles");
		if (library == nil) {
			printf("  %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		MTLRenderPipelineDescriptor* pipelineDescriptor = [MTLRenderPipelineDescriptor new];
		pipelineDescriptor.vertexFunction = [library newFunctionWithName: @"fullscreen"];
		pipelineDescriptor.fragmentFunction = [library newFunctionWithName: @"copyTexels"];
		pipelineDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
		id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor: pipelineDescriptor error: &error];
		[pipelineDescriptor release];
		expect(pipeline != nil, "the pipeline is created");
		if (pipeline == nil) {
			printf("  %s\n", error.localizedDescription.UTF8String);
			return 1;
		}

		MTLTextureDescriptor* imageDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
			width: size height: size mipmapped: YES];
		imageDescriptor.mipmapLevelCount = 2;
		imageDescriptor.storageMode = MTLStorageModeShared;
		id<MTLTexture> image = [device newTextureWithDescriptor: imageDescriptor];
		uint32_t pixels[size * size];
		for (uint32_t level = 0; level < 2; level++) {
			uint32_t side = size >> level;
			for (uint32_t y = 0; y < side; y++) {
				for (uint32_t x = 0; x < side; x++) {
					pixels[y * side + x] = texel(level, x, y);
				}
			}
			[image replaceRegion: MTLRegionMake2D(0, 0, side, side) mipmapLevel: level withBytes: pixels bytesPerRow: side * 4];
		}

		MTLTextureDescriptor* targetDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
			width: size height: size mipmapped: NO];
		targetDescriptor.usage = MTLTextureUsageRenderTarget;
		targetDescriptor.storageMode = MTLStorageModeShared;
		id<MTLTexture> target = [device newTextureWithDescriptor: targetDescriptor];

		MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = target;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLCommandBuffer> commandBuffer = [queue commandBuffer];
		id<MTLRenderCommandEncoder> encoder = [commandBuffer renderCommandEncoderWithDescriptor: pass];
		[encoder setRenderPipelineState: pipeline];
		[encoder setFragmentTexture: image atIndex: 0];
		[encoder drawPrimitives: MTLPrimitiveTypeTriangle vertexStart: 0 vertexCount: 3];
		[encoder endEncoding];
		[commandBuffer commit];
		[commandBuffer waitUntilCompleted];
		expect(commandBuffer.status == MTLCommandBufferStatusCompleted, "the command buffer completes");

		[target getBytes: pixels bytesPerRow: size * 4 fromRegion: MTLRegionMake2D(0, 0, size, size) mipmapLevel: 0];
		BOOL same = YES;
		for (uint32_t y = 0; y < size && same; y++) {
			for (uint32_t x = 0; x < size && same; x++) {
				if (pixels[y * size + x] != texel(0, x, y)) {
					printf("  (%u, %u): %08x, expected %08x\n", x, y, pixels[y * size + x], texel(0, x, y));
					same = NO;
				}
			}
		}
		expect(same, "every fragment gets the level 0 texel at its position");
	}
	return failures == 0 ? 0 : 1;
}
