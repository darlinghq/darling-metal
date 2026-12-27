// Copyright (C) 2026 Lubos Dolezel
// Kernels that write textures of an sRGB pixel format give linear values and the texture stores them encoded, whether the
// library is compiled from source or is a precompiled one (srgb_shader_write_metallib.h, the hand-written AIR of indium's
// srgb-shader-write test). A chain of levels, each written through a view from the one before, keeps its colour, and
// for a view the pixel format of the view decides. On macOS build it with -DSOURCE_ONLY, as macOS does not accept the hand-written library. Exits 77 when
// there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>

#include "srgb_shader_write_metallib.h"

static int failures;
enum { SIZE = 16 };
static const float color[4] = { 0.25f, 0.6f, 0.002f, 0.4f };

static NSString* const source = @"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"kernel void fill(texture2d<float, access::write> image [[texture(0)]], constant float4& color [[buffer(0)]],\n"
	"	uint2 at [[thread_position_in_grid]]) { image.write(color, at); }\n"
	"kernel void halve(texture2d<float, access::read> from [[texture(0)]], texture2d<float, access::write> to [[texture(1)]],\n"
	"	uint2 at [[thread_position_in_grid]]) { to.write(from.read(at * 2), at); }\n";

static void expectColor(id<MTLTexture> texture, NSUInteger level, const uint8_t* want, const char* library, const char* what) {
	const NSUInteger size = SIZE >> level;
	uint8_t bytes[SIZE * SIZE * 4];
	[texture getBytes: bytes bytesPerRow: size * 4 fromRegion: MTLRegionMake2D(0, 0, size, size) mipmapLevel: level];
	for (NSUInteger i = 0; i < size * size * 4; i++) {
		if (abs(bytes[i] - want[i % 4]) > 1) {
			printf("FAIL %s, %s, level %lu: byte %lu is %u, expected %u\n", library, what, (unsigned long)level, (unsigned long)i, bytes[i], want[i % 4]);
			failures++;
			return;
		}
	}
}

static id<MTLComputePipelineState> pipeline(id<MTLLibrary> library, NSString* name) {
	NSError* error = nil;
	id<MTLComputePipelineState> state = [library.device newComputePipelineStateWithFunction: [library newFunctionWithName: name] error: &error];
	if (state == nil) {
		printf("FAIL pipeline %s: %s\n", name.UTF8String, error.localizedDescription.UTF8String);
		failures++;
	}
	return state;
}

static void run(id<MTLLibrary> library, const char* libraryName) {
	id<MTLComputePipelineState> fill = pipeline(library, @"fill"), halve = pipeline(library, @"halve");
	if (fill == nil || halve == nil) {
		return;
	}
	id<MTLCommandQueue> queue = [library.device newCommandQueue];
	const struct { MTLPixelFormat texture, view; uint8_t want[4]; const char* what; } cases[] = {
		{ MTLPixelFormatRGBA8Unorm_sRGB, MTLPixelFormatRGBA8Unorm_sRGB, { 137, 203, 6, 102 }, "RGBA8Unorm_sRGB" },
		{ MTLPixelFormatBGRA8Unorm_sRGB, MTLPixelFormatBGRA8Unorm_sRGB, { 6, 203, 137, 102 }, "BGRA8Unorm_sRGB" },
		{ MTLPixelFormatRGBA8Unorm, MTLPixelFormatRGBA8Unorm, { 64, 153, 1, 102 }, "RGBA8Unorm" },
		{ MTLPixelFormatRGBA8Unorm, MTLPixelFormatRGBA8Unorm_sRGB, { 137, 203, 6, 102 }, "an sRGB view of RGBA8Unorm" },
		{ MTLPixelFormatRGBA8Unorm_sRGB, MTLPixelFormatRGBA8Unorm, { 64, 153, 1, 102 }, "an RGBA8Unorm view of an sRGB texture" },
	};
	for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
		MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: cases[i].texture width: SIZE height: SIZE mipmapped: YES];
		descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsagePixelFormatView;
		descriptor.storageMode = MTLStorageModeShared;
		id<MTLTexture> texture = [library.device newTextureWithDescriptor: descriptor];
		id<MTLCommandBuffer> commandBuffer = [queue commandBuffer];
		id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
		[encoder setComputePipelineState: fill];
		[encoder setTexture: cases[i].view == cases[i].texture ? texture : [texture newTextureViewWithPixelFormat: cases[i].view] atIndex: 0];
		[encoder setBytes: color length: sizeof(color) atIndex: 0];
		[encoder dispatchThreadgroups: MTLSizeMake(SIZE, SIZE, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
		[encoder setComputePipelineState: halve];
		for (NSUInteger level = 1; level <= 3; level++) {
			for (NSUInteger k = 0; k < 2; k++) {
				[encoder setTexture: [texture newTextureViewWithPixelFormat: cases[i].view textureType: MTLTextureType2D
					levels: NSMakeRange(level - 1 + k, 1) slices: NSMakeRange(0, 1)] atIndex: k];
			}
			[encoder dispatchThreadgroups: MTLSizeMake(SIZE >> level, SIZE >> level, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
		}
		[encoder endEncoding];
		[commandBuffer commit];
		[commandBuffer waitUntilCompleted];
		if (commandBuffer.status != MTLCommandBufferStatusCompleted) {
			printf("FAIL %s, %s: %s\n", libraryName, cases[i].what, commandBuffer.error.localizedDescription.UTF8String);
			failures++;
			continue;
		}
		expectColor(texture, 0, cases[i].want, libraryName, cases[i].what);
		expectColor(texture, 3, cases[i].want, libraryName, cases[i].what);
	}
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			return 77;
		}
		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource: source options: nil error: &error];
		if (library == nil) {
			printf("FAIL library from source: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		run(library, "from source");
#ifndef SOURCE_ONLY
		dispatch_data_t data = dispatch_data_create(srgb_shader_write_metallib, srgb_shader_write_metallib_len, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
		library = [device newLibraryWithData: data error: &error];
		if (library == nil) {
			printf("FAIL precompiled library: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		run(library, "precompiled");
#endif
	}
	if (failures == 0) {
		printf("PASS\n");
	}
	return failures != 0;
}
