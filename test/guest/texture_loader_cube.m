// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// A vertical cube image loads as +X, -X, +Y, -Y, +Z, -Z, including mipmaps, sRGB and per-face origin flips.
// Invalid dimensions and layouts return MTKTextureLoaderErrorDomain errors. Exits 77 without a Metal device.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CGImageRef makeImage(size_t width, size_t height)
{
	uint32_t* pixels = calloc(width * height, sizeof(*pixels));
	for (size_t y = 0; y < height; y++) {
		const uint8_t face = (uint8_t)(y / width);
		const uint8_t row = (uint8_t)(y % width);
		for (size_t x = 0; x < width; x++) {
			pixels[y * width + x] = 0xff000000u | ((uint32_t)(30 + face * 30) << 16) | ((uint32_t)(40 + row * 80) << 8) | (10 + x);
		}
	}
	CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, colorSpace,
		kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
	CGColorSpaceRelease(colorSpace);
	CGImageRef image = CGBitmapContextCreateImage(context);
	CGContextRelease(context);
	free(pixels);
	return image;
}

static NSData* faceBytes(id<MTLTexture> texture, NSUInteger slice)
{
	NSMutableData* data = [NSMutableData dataWithLength: texture.width * texture.height * 4];
	[texture getBytes: data.mutableBytes bytesPerRow: texture.width * 4 bytesPerImage: data.length
	       fromRegion: MTLRegionMake2D(0, 0, texture.width, texture.height) mipmapLevel: 0 slice: slice];
	return data;
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) {
			MTKTextureLoader* loader = [[[MTKTextureLoader alloc] initWithDevice: nil] autorelease];
			CGImageRef image = makeImage(2, 12);
			NSError* error = nil;
			CHECK([loader newTextureWithCGImage: image options: nil error: &error] == nil);
			CHECK([error.domain isEqualToString: MTKTextureLoaderErrorDomain]);
			CGImageRelease(image);
			printf(failures ? "FAIL no-device error\n" : "SKIP no Metal device\n");
			return failures ? 1 : 77;
		}
		MTKTextureLoader* loader = [[[MTKTextureLoader alloc] initWithDevice: device] autorelease];
		CGImageRef image = makeImage(2, 12);
		NSError* error = nil;
		NSDictionary* options = @{
			MTKTextureLoaderOptionCubeLayout: MTKTextureLoaderCubeLayoutVertical,
			MTKTextureLoaderOptionGenerateMipmaps: @YES,
			MTKTextureLoaderOptionSRGB: @YES,
			MTKTextureLoaderOptionOrigin: MTKTextureLoaderOriginTopLeft,
		};
		id<MTLTexture> cube = [loader newTextureWithCGImage: image options: options error: &error];
		CHECK(cube != nil && error == nil);
		if (cube) {
			CHECK(cube.textureType == MTLTextureTypeCube);
			CHECK(cube.width == 2 && cube.height == 2 && cube.mipmapLevelCount == 2);
			CHECK(cube.pixelFormat == MTLPixelFormatBGRA8Unorm_sRGB);
			for (NSUInteger slice = 0; slice < 6; slice++) {
				const uint8_t* bytes = [faceBytes(cube, slice) bytes];
				CHECK(bytes != NULL && bytes[2] == 30 + slice * 30);
			}
		}

		NSMutableDictionary* flippedOptions = [options mutableCopy];
		flippedOptions[MTKTextureLoaderOptionOrigin] = MTKTextureLoaderOriginFlippedVertically;
		id<MTLTexture> flipped = [loader newTextureWithCGImage: image options: flippedOptions error: &error];
		CHECK(flipped != nil);
		if (cube && flipped) {
			for (NSUInteger slice = 0; slice < 6; slice++) {
				const uint8_t* normal = [faceBytes(cube, slice) bytes];
				const uint8_t* reverse = [faceBytes(flipped, slice) bytes];
				CHECK(memcmp(normal, reverse + 8, 8) == 0);
				CHECK(memcmp(normal + 8, reverse, 8) == 0);
			}
		}
		[flippedOptions release];
		[cube release];
		[flipped release];
		CGImageRelease(image);

		CGImageRef wrong = makeImage(2, 10);
		error = nil;
		id<MTLTexture> invalid = [loader newTextureWithCGImage: wrong
			options: @{ MTKTextureLoaderOptionCubeLayout: MTKTextureLoaderCubeLayoutVertical } error: &error];
		CHECK(invalid == nil && [error.domain isEqualToString: MTKTextureLoaderErrorDomain]);
		CGImageRelease(wrong);

		image = makeImage(2, 12);
		error = nil;
		invalid = [loader newTextureWithCGImage: image
			options: @{ MTKTextureLoaderOptionCubeLayout: @"unknown" } error: &error];
		CHECK(invalid == nil && [error.domain isEqualToString: MTKTextureLoaderErrorDomain]);
		CGImageRelease(image);
	}
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures ? 1 : 0;
}
