// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// A texture can be made from an IOSurface for every uncompressed linear colour pixel format whose
// element size equals the surface's bytes per element (1, 2, 4, 8 or 16), and its pixels are the
// surface's bytes: getBytes returns what the CPU wrote into the surface, and replaceRegion writes
// into the surface. A surface whose element size differs from the format's, and formats that are
// not uncompressed colour formats (depth/stencil, compressed), give no texture. A format the
// device cannot make a plain texture of is skipped. Prints SKIP without a Metal device.
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int g_failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } } while (0)
#define CHECKF(cond, ...) do { if (!(cond)) { printf("FAIL %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); g_failures++; } } while (0)
#define F(name, size) { #name, name, size }

enum { W = 31, H = 7 };

static const struct { const char* name; MTLPixelFormat format; size_t size; } formats[] = {
	F(MTLPixelFormatA8Unorm, 1), F(MTLPixelFormatR8Unorm, 1), F(MTLPixelFormatR8Unorm_sRGB, 1), F(MTLPixelFormatR8Snorm, 1),
	F(MTLPixelFormatR8Uint, 1), F(MTLPixelFormatR8Sint, 1),
	F(MTLPixelFormatR16Unorm, 2), F(MTLPixelFormatR16Snorm, 2), F(MTLPixelFormatR16Uint, 2), F(MTLPixelFormatR16Sint, 2),
	F(MTLPixelFormatR16Float, 2), F(MTLPixelFormatRG8Unorm, 2), F(MTLPixelFormatRG8Unorm_sRGB, 2), F(MTLPixelFormatRG8Snorm, 2),
	F(MTLPixelFormatRG8Uint, 2), F(MTLPixelFormatRG8Sint, 2), F(MTLPixelFormatB5G6R5Unorm, 2), F(MTLPixelFormatA1BGR5Unorm, 2),
	F(MTLPixelFormatBGR5A1Unorm, 2),
	F(MTLPixelFormatR32Uint, 4), F(MTLPixelFormatR32Sint, 4), F(MTLPixelFormatR32Float, 4), F(MTLPixelFormatRG16Unorm, 4),
	F(MTLPixelFormatRG16Snorm, 4), F(MTLPixelFormatRG16Uint, 4), F(MTLPixelFormatRG16Sint, 4), F(MTLPixelFormatRG16Float, 4),
	F(MTLPixelFormatRGBA8Unorm, 4), F(MTLPixelFormatRGBA8Unorm_sRGB, 4), F(MTLPixelFormatRGBA8Snorm, 4),
	F(MTLPixelFormatRGBA8Uint, 4), F(MTLPixelFormatRGBA8Sint, 4), F(MTLPixelFormatBGRA8Unorm, 4),
	F(MTLPixelFormatBGRA8Unorm_sRGB, 4), F(MTLPixelFormatRGB10A2Unorm, 4), F(MTLPixelFormatRGB10A2Uint, 4),
	F(MTLPixelFormatRG11B10Float, 4), F(MTLPixelFormatRGB9E5Float, 4), F(MTLPixelFormatBGR10A2Unorm, 4),
	F(MTLPixelFormatRG32Uint, 8), F(MTLPixelFormatRG32Sint, 8), F(MTLPixelFormatRG32Float, 8), F(MTLPixelFormatRGBA16Unorm, 8),
	F(MTLPixelFormatRGBA16Snorm, 8), F(MTLPixelFormatRGBA16Uint, 8), F(MTLPixelFormatRGBA16Sint, 8), F(MTLPixelFormatRGBA16Float, 8),
	F(MTLPixelFormatRGBA32Uint, 16), F(MTLPixelFormatRGBA32Sint, 16), F(MTLPixelFormatRGBA32Float, 16),
};

static IOSurfaceRef makeSurface(size_t size)
{
	return IOSurfaceCreate((CFDictionaryRef)@{
		(id)kIOSurfaceWidth: @(W), (id)kIOSurfaceHeight: @(H), (id)kIOSurfaceBytesPerElement: @(size),
	});
}

static uint8_t pattern(size_t x, size_t y, size_t b, unsigned seed)
{
	return (uint8_t)(seed * 41 + x * 7 + y * 29 + b * 5 + 3);
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 0;
		}
		for (size_t i = 0; i < sizeof(formats) / sizeof(formats[0]); i++) {
			const char* name = formats[i].name;
			size_t size = formats[i].size;
			IOSurfaceRef surface = makeSurface(size);
			CHECKF(surface != NULL, "%s: no surface", name);
			if (surface == NULL)
				continue;
			size_t stride = IOSurfaceGetBytesPerRow(surface);
			uint8_t* base = IOSurfaceGetBaseAddress(surface);
			IOSurfaceLock(surface, 0, NULL);
			for (size_t y = 0; y < H; y++)
				for (size_t x = 0; x < W; x++)
					for (size_t b = 0; b < size; b++)
						base[y * stride + x * size + b] = pattern(x, y, b, 1);
			IOSurfaceUnlock(surface, 0, NULL);

			MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:formats[i].format width:W height:H mipmapped:NO];
			d.storageMode = MTLStorageModeShared;
			// A format the device cannot make a texture of at all (some GPUs have no sRGB two-channel or
			// one-channel images, for instance) is not one an IOSurface can back either.
			id<MTLTexture> plain = [device newTextureWithDescriptor:d];
			if (plain == nil) {
				printf("SKIP %s: the device has no texture of this format\n", name);
				CFRelease(surface);
				continue;
			}
			[plain release];
			id<MTLTexture> tex = [device newTextureWithDescriptor:d iosurface:surface plane:0];
			CHECKF(tex != nil, "%s: no texture for a surface with %zu bytes per element", name, size);
			if (tex != nil) {
				CHECKF(tex.pixelFormat == formats[i].format, "%s: pixel format %lu", name, (unsigned long)tex.pixelFormat);
				size_t tight = W * size;
				uint8_t* out = calloc(tight * H, 1);
				[tex getBytes:out bytesPerRow:tight fromRegion:MTLRegionMake2D(0, 0, W, H) mipmapLevel:0];
				size_t bad = 0;
				for (size_t y = 0; y < H; y++)
					for (size_t x = 0; x < W * size; x++)
						if (out[y * tight + x] != pattern(x / size, y, x % size, 1))
							bad++;
				CHECKF(bad == 0, "%s: getBytes: %zu wrong bytes", name, bad);
				for (size_t y = 0; y < H; y++)
					for (size_t x = 0; x < W * size; x++)
						out[y * tight + x] = pattern(x / size, y, x % size, 2);
				[tex replaceRegion:MTLRegionMake2D(0, 0, W, H) mipmapLevel:0 withBytes:out bytesPerRow:tight];
				free(out);
				IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
				bad = 0;
				for (size_t y = 0; y < H; y++)
					for (size_t x = 0; x < W * size; x++)
						if (base[y * stride + x] != pattern(x / size, y, x % size, 2))
							bad++;
				IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
				CHECKF(bad == 0, "%s: replaceRegion: %zu wrong bytes in the surface", name, bad);
				[tex release];
			}

			// An element size other than the format's gives no texture.
			size_t other = size == 1 ? 2 : size / 2;
			IOSurfaceRef wrong = makeSurface(other);
			id<MTLTexture> mismatched = [device newTextureWithDescriptor:d iosurface:wrong plane:0];
			CHECKF(mismatched == nil, "%s: a texture from a surface with %zu bytes per element", name, other);
			[mismatched release];
			CFRelease(wrong);
			CFRelease(surface);
		}

		// Formats that are not uncompressed colour formats give no texture.
		IOSurfaceRef four = makeSurface(4);
		MTLPixelFormat refused[] = { MTLPixelFormatDepth32Float, MTLPixelFormatInvalid, MTLPixelFormatBC1_RGBA };
		for (size_t i = 0; i < sizeof(refused) / sizeof(refused[0]); i++) {
			MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:refused[i] width:W height:H mipmapped:NO];
			id<MTLTexture> tex = [device newTextureWithDescriptor:d iosurface:four plane:0];
			CHECKF(tex == nil, "pixel format %lu: texture created", (unsigned long)refused[i]);
			[tex release];
		}
		CFRelease(four);
	}
	printf(g_failures ? "FAILED: %d\n" : "PASS\n", g_failures);
	return g_failures ? 1 : 0;
}
