// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MTKTextureLoader with MTKTextureLoaderOptionTextureStorageMode set to MTLStorageModePrivate: the texture is created
// in private storage, which the CPU cannot read or write, and holds the pixels of the image, as the documentation of the
// option says. The pixels are read back through a blit into a buffer. A texture of shared storage still loads.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static const size_t kWidth = 4, kHeight = 2;

// A PNG of kWidth x kHeight pixels, the left half red and the right half blue
static NSData* makePNG(void) {
	CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(NULL, kWidth, kHeight, 8, 0, colorSpace, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
	CGColorSpaceRelease(colorSpace);
	CGContextSetRGBFillColor(context, 1, 0, 0, 1);
	CGContextFillRect(context, CGRectMake(0, 0, kWidth / 2, kHeight));
	CGContextSetRGBFillColor(context, 0, 0, 1, 1);
	CGContextFillRect(context, CGRectMake(kWidth / 2, 0, kWidth / 2, kHeight));
	CGImageRef image = CGBitmapContextCreateImage(context);
	CGContextRelease(context);
	NSMutableData* data = [NSMutableData data];
	CGImageDestinationRef destination = CGImageDestinationCreateWithData((CFMutableDataRef)data, CFSTR("public.png"), 1, NULL);
	CGImageDestinationAddImage(destination, image, NULL);
	BOOL ok = CGImageDestinationFinalize(destination);
	CFRelease(destination);
	CGImageRelease(image);
	return ok ? data : nil;
}

// The bytes of a texture, through a blit into a shared buffer
static NSData* readBack(id<MTLDevice> device, id<MTLTexture> texture) {
	const size_t bytesPerRow = kWidth * 4;
	id<MTLBuffer> buffer = [device newBufferWithLength: bytesPerRow * kHeight options: MTLResourceStorageModeShared];
	id<MTLCommandQueue> queue = [device newCommandQueue];
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
	[blit copyFromTexture: texture sourceSlice: 0 sourceLevel: 0 sourceOrigin: MTLOriginMake(0, 0, 0) sourceSize: MTLSizeMake(kWidth, kHeight, 1)
	             toBuffer: buffer destinationOffset: 0 destinationBytesPerRow: bytesPerRow destinationBytesPerImage: bytesPerRow * kHeight];
	[blit endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	NSData* data = commands.status == MTLCommandBufferStatusCompleted ? [NSData dataWithBytes: buffer.contents length: bytesPerRow * kHeight] : nil;
	[queue release];
	[buffer release];
	return data;
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("no Metal device\n");
			return 77;
		}
		MTKTextureLoader* loader = [[[MTKTextureLoader alloc] initWithDevice: device] autorelease];
		NSData* png = makePNG();
		CHECK(png != nil, "the PNG was made");

		NSError* error = nil;
		NSDictionary* privateOptions = @{
			MTKTextureLoaderOptionTextureStorageMode: @(MTLStorageModePrivate),
			MTKTextureLoaderOptionTextureUsage: @(MTLTextureUsageShaderRead),
			MTKTextureLoaderOptionSRGB: @NO,
		};
		id<MTLTexture> texture = [loader newTextureWithData: png options: privateOptions error: &error];
		CHECK(texture != nil, "a private texture loads: %s", error.description.UTF8String);
		if (texture != nil) {
			CHECK(texture.storageMode == MTLStorageModePrivate, "the storage mode is private, not %lu", (unsigned long) texture.storageMode);
			CHECK(texture.width == kWidth && texture.height == kHeight, "the size of the image");
			NSData* pixels = readBack(device, texture);
			CHECK(pixels != nil, "the pixels can be read back");
			const uint8_t* bytes = pixels.bytes;
			// BGRA: red is 0 0 255 255 and blue is 255 0 0 255
			CHECK(bytes != NULL && bytes[0] == 0 && bytes[1] == 0 && bytes[2] == 255 && bytes[3] == 255, "the left pixel is red");
			CHECK(bytes != NULL && bytes[4 * 3] == 255 && bytes[4 * 3 + 1] == 0 && bytes[4 * 3 + 2] == 0 && bytes[4 * 3 + 3] == 255, "the right pixel is blue");
			[texture release];
		}

		id<MTLTexture> shared = [loader newTextureWithData: png options: @{ MTKTextureLoaderOptionTextureStorageMode: @(MTLStorageModeShared) } error: &error];
		CHECK(shared != nil && shared.storageMode == MTLStorageModeShared, "a shared texture still loads");
		[shared release];
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
