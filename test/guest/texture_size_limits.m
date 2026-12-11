// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// -[MTLDevice newTextureWithDescriptor:] returns nil for a texture whose width, height, depth or array
// length is beyond what the device can make, instead of failing inside the driver. The descriptors
// below ask for sizes no device has (2^30 and 2^32-1 texels or slices), which every Metal
// device refuses; the limits of a real device are at most 16384 (1D, 2D, cube) and 2048 (3D, array
// layers) in the Metal feature set tables, the Vulkan limits are of the same order. A texture of an ordinary
// size is still created. Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static id<MTLTexture> make(id<MTLDevice> device, MTLTextureType type, NSUInteger w, NSUInteger h, NSUInteger depth, NSUInteger layers) {
	MTLTextureDescriptor *d = [[MTLTextureDescriptor alloc] init];
	d.textureType = type;
	d.pixelFormat = MTLPixelFormatR8Unorm;
	d.width = w;
	d.height = h;
	d.depth = depth;
	d.arrayLength = layers;
	d.storageMode = MTLStorageModePrivate;
	d.usage = MTLTextureUsageShaderRead;
	id<MTLTexture> t = [device newTextureWithDescriptor: d];
	[d release];
	return t;
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) return 77;

		id<MTLTexture> ok = make(device, MTLTextureType2D, 64, 64, 1, 1);
		CHECK(ok != nil);
		[ok release];

		const NSUInteger huge[] = { 1u << 30, 0xFFFFFFFFu };
		for (int i = 0; i < 2; i++) {
			NSUInteger n = huge[i];
			CHECK(make(device, MTLTextureType1D, n, 1, 1, 1) == nil);
			CHECK(make(device, MTLTextureType2D, n, 1, 1, 1) == nil);
			CHECK(make(device, MTLTextureType2D, 1, n, 1, 1) == nil);
			CHECK(make(device, MTLTextureType3D, 1, 1, n, 1) == nil);
			CHECK(make(device, MTLTextureType3D, n, 1, 1, 1) == nil);
			CHECK(make(device, MTLTextureType2DArray, 1, 1, 1, n) == nil);
			CHECK(make(device, MTLTextureType1DArray, 1, 1, 1, n) == nil);
			CHECK(make(device, MTLTextureTypeCube, n, n, 1, 1) == nil);
		}
		printf(failures ? "FAIL\n" : "PASS\n");
	}
	return failures != 0;
}
