// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Copyright (C) 2026 Lubos Dolezel
//
// Texture copies of a blit encoder and a multisample resolve into a mipmapped texture, as the Metal documentation
// describes them:
// - copyFromTexture:toTexture: copies every level, and each level of a 2D texture is one texel deep;
// - copyFromTexture:sourceSlice:sourceLevel:toTexture:destinationSlice:destinationLevel:sliceCount:levelCount:
//   copies the levels it names;
// - a region of a texture copied to another region of the same level of the same texture;
// - a region copied onto itself leaves the texture as it was;
// - a render pass that resolves a multisample attachment writes the resolve texture's level 0 and leaves its other
//   levels alone.
// Prints PASS/FAIL lines; exits 77 without a Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>

enum { size = 16, levels = 4 };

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
	return 0xff000000u | (level << 16) | (y << 8) | x;
}

static id<MTLTexture> makeTexture(id<MTLDevice> device, NSUInteger mipmapLevels, BOOL fill)
{
	MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
		width: size height: size mipmapped: mipmapLevels > 1];
	descriptor.mipmapLevelCount = mipmapLevels;
	descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
	descriptor.storageMode = MTLStorageModeShared;
	id<MTLTexture> texture = [device newTextureWithDescriptor: descriptor];
	uint32_t pixels[size * size];
	for (NSUInteger level = 0; level < mipmapLevels; level++) {
		NSUInteger side = size >> level;
		for (NSUInteger y = 0; y < side; y++) {
			for (NSUInteger x = 0; x < side; x++) {
				pixels[y * side + x] = fill ? texel((uint32_t)level, (uint32_t)x, (uint32_t)y) : 0;
			}
		}
		[texture replaceRegion: MTLRegionMake2D(0, 0, side, side) mipmapLevel: level withBytes: pixels bytesPerRow: side * 4];
	}
	return texture;
}

// Whether `level` of `texture` holds the pattern texel(sourceLevel, x, y), shifted right by `shift` texels in the
// columns from `fromX` on (a region copied within the level).
static BOOL levelHolds(id<MTLTexture> texture, NSUInteger level, uint32_t sourceLevel, NSUInteger fromX, NSUInteger shift)
{
	NSUInteger side = size >> level;
	uint32_t pixels[size * size];
	memset(pixels, 0, sizeof(pixels));
	[texture getBytes: pixels bytesPerRow: side * 4 fromRegion: MTLRegionMake2D(0, 0, side, side) mipmapLevel: level];
	for (NSUInteger y = 0; y < side; y++) {
		for (NSUInteger x = 0; x < side; x++) {
			NSUInteger from = x >= fromX ? x - shift : x;
			if (pixels[y * side + x] != texel(sourceLevel, (uint32_t)from, (uint32_t)y)) {
				printf("  level %u (%u, %u): %08x, expected %08x\n", (unsigned)level, (unsigned)x, (unsigned)y,
					pixels[y * side + x], texel(sourceLevel, (uint32_t)from, (uint32_t)y));
				return NO;
			}
		}
	}
	return YES;
}

static BOOL run(id<MTLCommandQueue> queue, void (^encode)(id<MTLBlitCommandEncoder>))
{
	id<MTLCommandBuffer> commandBuffer = [queue commandBuffer];
	id<MTLBlitCommandEncoder> blit = [commandBuffer blitCommandEncoder];
	encode(blit);
	[blit endEncoding];
	[commandBuffer commit];
	[commandBuffer waitUntilCompleted];
	return commandBuffer.status == MTLCommandBufferStatusCompleted && commandBuffer.error == nil;
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];

		// every level of the whole texture
		id<MTLTexture> source = makeTexture(device, levels, YES);
		id<MTLTexture> whole = makeTexture(device, levels, NO);
		expect(run(queue, ^(id<MTLBlitCommandEncoder> blit) {
			[blit copyFromTexture: source toTexture: whole];
		}), "a copy of a whole mipmapped texture completes");
		for (NSUInteger level = 0; level < levels; level++) {
			char what[96];
			snprintf(what, sizeof(what), "the copy of the whole texture has level %u", (unsigned)level);
			expect(levelHolds(whole, level, (uint32_t)level, size, 0), what);
		}

		// some of the levels
		id<MTLTexture> some = makeTexture(device, levels, NO);
		expect(run(queue, ^(id<MTLBlitCommandEncoder> blit) {
			[blit copyFromTexture: source sourceSlice: 0 sourceLevel: 1 toTexture: some destinationSlice: 0 destinationLevel: 1
				sliceCount: 1 levelCount: 3];
		}), "a copy of three levels completes");
		expect(levelHolds(some, 0, 0, size, 0) == NO, "level 0 is not copied when the copy starts at level 1");
		for (NSUInteger level = 1; level < levels; level++) {
			char what[96];
			snprintf(what, sizeof(what), "the copy of levels 1 to 3 has level %u", (unsigned)level);
			expect(levelHolds(some, level, (uint32_t)level, size, 0), what);
		}

		// within one level of one texture: the left half to the right half
		id<MTLTexture> halves = makeTexture(device, 1, YES);
		expect(run(queue, ^(id<MTLBlitCommandEncoder> blit) {
			[blit copyFromTexture: halves sourceSlice: 0 sourceLevel: 0 sourceOrigin: MTLOriginMake(0, 0, 0)
				sourceSize: MTLSizeMake(size / 2, size, 1) toTexture: halves destinationSlice: 0 destinationLevel: 0
				destinationOrigin: MTLOriginMake(size / 2, 0, 0)];
		}), "a copy between two regions of one texture level completes");
		expect(levelHolds(halves, 0, 0, size / 2, size / 2), "the right half holds the left half");

		// a region onto itself
		id<MTLTexture> same = makeTexture(device, levels, YES);
		expect(run(queue, ^(id<MTLBlitCommandEncoder> blit) {
			[blit copyFromTexture: same sourceSlice: 0 sourceLevel: 0 sourceOrigin: MTLOriginMake(0, 0, 0)
				sourceSize: MTLSizeMake(size, size, 1) toTexture: same destinationSlice: 0 destinationLevel: 0
				destinationOrigin: MTLOriginMake(0, 0, 0)];
		}), "a copy of a region onto itself completes");
		expect(levelHolds(same, 0, 0, size, 0), "a region copied onto itself is unchanged");

		// a multisample resolve into level 0 of a mipmapped texture
		if ([device supportsTextureSampleCount: 4]) {
			MTLTextureDescriptor* msaaDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
				width: size height: size mipmapped: NO];
			msaaDescriptor.textureType = MTLTextureType2DMultisample;
			msaaDescriptor.sampleCount = 4;
			msaaDescriptor.usage = MTLTextureUsageRenderTarget;
			msaaDescriptor.storageMode = MTLStorageModePrivate;
			id<MTLTexture> msaa = [device newTextureWithDescriptor: msaaDescriptor];
			id<MTLTexture> resolved = makeTexture(device, levels, YES);

			MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
			pass.colorAttachments[0].texture = msaa;
			pass.colorAttachments[0].loadAction = MTLLoadActionClear;
			pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 1, 0, 1);
			pass.colorAttachments[0].storeAction = MTLStoreActionMultisampleResolve;
			pass.colorAttachments[0].resolveTexture = resolved;
			id<MTLCommandBuffer> commandBuffer = [queue commandBuffer];
			id<MTLRenderCommandEncoder> encoder = [commandBuffer renderCommandEncoderWithDescriptor: pass];
			[encoder endEncoding];
			[commandBuffer commit];
			[commandBuffer waitUntilCompleted];
			expect(commandBuffer.status == MTLCommandBufferStatusCompleted, "a pass that resolves into a mipmapped texture completes");

			uint32_t pixels[size * size];
			[resolved getBytes: pixels bytesPerRow: size * 4 fromRegion: MTLRegionMake2D(0, 0, size, size) mipmapLevel: 0];
			BOOL green = YES;
			for (NSUInteger i = 0; i < size * size; i++) {
				green = green && pixels[i] == 0xff00ff00u;
			}
			expect(green, "the resolve writes level 0 of the resolve texture");
			BOOL kept = YES;
			for (NSUInteger level = 1; level < levels; level++) {
				kept = kept && levelHolds(resolved, level, (uint32_t)level, size, 0);
			}
			expect(kept, "the resolve leaves the other levels of the resolve texture alone");
		} else {
			printf("SKIP: no 4x multisampling\n");
		}
	}
	return failures == 0 ? 0 : 1;
}
