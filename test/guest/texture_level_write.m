// Copyright (C) 2026 Lubos Dolezel
// A kernel (texture_level_write.metal, precompiled into texture_level_write_metallib.h) that writes to a mipmap level of a
// texture with write(color, coordinates, level), the level being a kernel argument (only known when it runs) or a constant
// other than 0. Each texel of the level that was written holds what the kernel computed for it, and no other level or texel
// is changed. Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <string.h>

#include "texture_level_write_metallib.h"

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { SIZE = 8, LEVELS = 4 };

static id<MTLDevice> device;
static id<MTLCommandQueue> queue;
static id<MTLLibrary> library;

static id<MTLTexture> newTexture(void) {
	MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA32Float
		width: SIZE height: SIZE mipmapped: YES];
	descriptor.usage = MTLTextureUsageShaderWrite | MTLTextureUsageShaderRead;
	descriptor.storageMode = MTLStorageModeShared;
	CHECK(descriptor.mipmapLevelCount == LEVELS);
	id<MTLTexture> texture = [device newTextureWithDescriptor: descriptor];
	// start every texel at -1 so that a texel that was not written shows
	float minusOne[SIZE * 4];
	for (int i = 0; i < SIZE * 4; i++) {
		minusOne[i] = -1;
	}
	for (NSUInteger level = 0; level < LEVELS; level++) {
		NSUInteger size = SIZE >> level;
		for (NSUInteger y = 0; y < size; y++) {
			[texture replaceRegion: MTLRegionMake2D(0, y, size, 1) mipmapLevel: level withBytes: minusOne bytesPerRow: size * 16];
		}
	}
	return texture;
}

static void dispatch(NSString* name, id<MTLTexture> texture, int levelArgument, NSUInteger size) {
	NSError* error = nil;
	id<MTLFunction> function = [library newFunctionWithName: name];
	CHECK(function != nil);
	id<MTLComputePipelineState> pso = function ? [device newComputePipelineStateWithFunction: function error: &error] : nil;
	CHECK(pso != nil);
	if (pso == nil) {
		printf("  pipeline %s: %s\n", name.UTF8String, error.localizedDescription.UTF8String);
		return;
	}
	id<MTLCommandBuffer> commandBuffer = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
	[encoder setComputePipelineState: pso];
	[encoder setTexture: texture atIndex: 0];
	if (levelArgument >= 0) {
		uint32_t level = levelArgument;
		[encoder setBytes: &level length: sizeof(level) atIndex: 0];
	}
	[encoder dispatchThreads: MTLSizeMake(size, size, 1) threadsPerThreadgroup: MTLSizeMake(size < 4 ? size : 4, size < 4 ? size : 4, 1)];
	[encoder endEncoding];
	[commandBuffer commit];
	[commandBuffer waitUntilCompleted];
	CHECK(commandBuffer.status == MTLCommandBufferStatusCompleted);
}

// Checks that `level` holds the kernel's output (red `red`, green and blue the coordinates) or, for `written` NO, untouched texels
static void verifyLevel(id<MTLTexture> texture, NSUInteger level, BOOL written, float red) {
	NSUInteger size = SIZE >> level;
	float texels[SIZE * SIZE * 4];
	[texture getBytes: texels bytesPerRow: size * 16 fromRegion: MTLRegionMake2D(0, 0, size, size) mipmapLevel: level];
	BOOL ok = YES;
	for (NSUInteger y = 0; y < size; y++) {
		for (NSUInteger x = 0; x < size; x++) {
			const float* t = texels + (y * size + x) * 4;
			if (written) {
				ok = ok && t[0] == red && t[1] == (float)x && t[2] == (float)y && t[3] == 1;
			} else {
				ok = ok && t[0] == -1 && t[1] == -1 && t[2] == -1 && t[3] == -1;
			}
		}
	}
	if (!ok) {
		printf("  level %lu %s\n", (unsigned long)level, written ? "does not hold the kernel's output" : "was changed");
	}
	CHECK(ok);
}

// The level is a kernel argument: each level is written in turn, and only that level changes.
static void testRuntimeLevel(void) {
	for (int level = 0; level < LEVELS; level++) {
		id<MTLTexture> texture = newTexture();
		dispatch(@"write_level", texture, level, SIZE >> level);
		for (NSUInteger other = 0; other < LEVELS; other++) {
			verifyLevel(texture, other, other == (NSUInteger)level, level + 1);
		}
	}
}

// A constant level other than 0
static void testConstantLevel(void) {
	id<MTLTexture> texture = newTexture();
	dispatch(@"write_level_one", texture, -1, SIZE >> 1);
	for (NSUInteger level = 0; level < LEVELS; level++) {
		verifyLevel(texture, level, level == 1, 0.5);
	}
}

int main(void) {
	@autoreleasepool {
		device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("no Metal device\n");
			return 77;
		}
		queue = [device newCommandQueue];
		dispatch_data_t data = dispatch_data_create(texture_level_write_metallib, texture_level_write_metallib_len, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
		NSError* error = nil;
		library = [device newLibraryWithData: data error: &error];
		CHECK(library != nil);
		if (library == nil) {
			printf("newLibraryWithData failed: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		testRuntimeLevel();
		testConstantLevel();
	}
	if (failures) {
		printf("%d failures\n", failures);
		return 1;
	}
	printf("PASS\n");
	return 0;
}
