// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MTKTextureLoader with MTKTextureLoaderOptionGenerateMipmaps and MTKTextureLoaderOptionAllocateMipmaps: the texture has
// the full chain of levels (4x2, 2x1 and 1x1 for a 4x2 image), the generated last level holds the average of the image,
// and a texture without either option has one level. The documentation of the two options says the same. The levels are
// read back through a blit into a buffer, which works for shared and for private storage.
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

// The bytes of one level of a texture, through a blit into a shared buffer
static NSData* readLevel(id<MTLDevice> device, id<MTLTexture> texture, NSUInteger level, size_t width, size_t height) {
	const size_t bytesPerRow = width * 4;
	id<MTLBuffer> buffer = [device newBufferWithLength: bytesPerRow * height options: MTLResourceStorageModeShared];
	id<MTLCommandQueue> queue = [device newCommandQueue];
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
	[blit copyFromTexture: texture sourceSlice: 0 sourceLevel: level sourceOrigin: MTLOriginMake(0, 0, 0) sourceSize: MTLSizeMake(width, height, 1)
	             toBuffer: buffer destinationOffset: 0 destinationBytesPerRow: bytesPerRow destinationBytesPerImage: bytesPerRow * height];
	[blit endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	NSData* data = commands.status == MTLCommandBufferStatusCompleted ? [NSData dataWithBytes: buffer.contents length: bytesPerRow * height] : nil;
	[queue release];
	[buffer release];
	return data;
}

static void checkGenerated(id<MTLDevice> device, MTKTextureLoader* loader, NSData* png, MTLStorageMode storage) {
	NSError* error = nil;
	NSDictionary* options = @{
		MTKTextureLoaderOptionGenerateMipmaps: @YES,
		MTKTextureLoaderOptionTextureStorageMode: @(storage),
		MTKTextureLoaderOptionSRGB: @NO,
	};
	id<MTLTexture> texture = [loader newTextureWithData: png options: options error: &error];
	CHECK(texture != nil, "a texture with generated mipmaps loads in storage mode %lu: %s", (unsigned long) storage, error.description.UTF8String);
	if (texture == nil)
		return;
	CHECK(texture.mipmapLevelCount == 3, "three levels, not %lu", (unsigned long) texture.mipmapLevelCount);
	NSData* first = readLevel(device, texture, 0, kWidth, kHeight);
	const uint8_t* level0 = first.bytes;
	CHECK(level0 != NULL && level0[2] == 255 && level0[0] == 0, "level 0 is the image: left red");
	NSData* last = readLevel(device, texture, 2, 1, 1);
	const uint8_t* level2 = last.bytes;
	// half red and half blue averages to 128 in both, give or take the rounding of the filter
	CHECK(level2 != NULL && abs((int) level2[0] - 128) <= 4 && abs((int) level2[2] - 128) <= 4 && level2[1] <= 2 && level2[3] == 255,
	      "the last level is the average: %u %u %u %u", level2 ? level2[0] : 0, level2 ? level2[1] : 0, level2 ? level2[2] : 0, level2 ? level2[3] : 0);
	[texture release];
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

		checkGenerated(device, loader, png, MTLStorageModeShared);
		checkGenerated(device, loader, png, MTLStorageModePrivate);

		NSError* error = nil;
		id<MTLTexture> allocated = [loader newTextureWithData: png options: @{ MTKTextureLoaderOptionAllocateMipmaps: @YES } error: &error];
		CHECK(allocated != nil && allocated.mipmapLevelCount == 3, "AllocateMipmaps allocates the chain");
		[allocated release];

		id<MTLTexture> plain = [loader newTextureWithData: png options: nil error: &error];
		CHECK(plain != nil && plain.mipmapLevelCount == 1, "without the options there is one level");
		[plain release];
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
