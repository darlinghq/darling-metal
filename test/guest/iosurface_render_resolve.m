// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// Render passes that end in an IOSurface whose memory goes on after the image:
// 1. a pass with four samples resolves into the surface; every pixel arrives, and what is after the image stays;
// 2. a pass whose first attachment is smaller than the surface, its second attachment, draws only the common part; the
//    rest of the surface stays, as it was loaded.
// Exits 77 when there is no Metal device. Passes on macOS too.
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: %s: ", __LINE__, #c); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static NSString* const source = @"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"vertex float4 corner(uint id [[vertex_id]]) { return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.0, 1.0); }\n"
	"static float4 code(float4 position) {\n"
	"	uint2 p = uint2(position.xy);\n"
	"	return float4(p.x & 255, p.y & 255, (p.x >> 8) | ((p.y >> 8) << 4), 255.0) / 255.0;\n"
	"}\n"
	"fragment float4 one(float4 position [[position]]) { return code(position); }\n"
	"struct Two { float4 first [[color(0)]]; float4 second [[color(1)]]; };\n"
	"fragment Two two(float4 position [[position]]) { return { float4(1.0), code(position) }; }\n";

enum { ROOM_ROWS = 3, FILL = 0x5a };

static id<MTLDevice> device;
static id<MTLCommandQueue> queue;
static id<MTLLibrary> library;

static IOSurfaceRef makeSurface(size_t width, size_t height, size_t* rowBytes) {
	*rowBytes = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, width * 4);
	IOSurfaceRef surface = IOSurfaceCreate((CFDictionaryRef)@{
		(id)kIOSurfaceWidth: @(width), (id)kIOSurfaceHeight: @(height), (id)kIOSurfaceBytesPerElement: @4,
		(id)kIOSurfaceBytesPerRow: @(*rowBytes), (id)kIOSurfacePixelFormat: @((uint32_t)'BGRA'),
		(id)kIOSurfaceAllocSize: @(*rowBytes * (height + ROOM_ROWS)),
	});
	if (surface) {
		IOSurfaceLock(surface, 0, NULL);
		memset(IOSurfaceGetBaseAddress(surface), FILL, *rowBytes * (height + ROOM_ROWS));
		IOSurfaceUnlock(surface, 0, NULL);
	}
	return surface;
}

static id<MTLTexture> makeTexture(size_t width, size_t height, NSUInteger samples) {
	MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatBGRA8Unorm width: width height: height mipmapped: NO];
	d.textureType = samples > 1 ? MTLTextureType2DMultisample : MTLTextureType2D;
	d.sampleCount = samples;
	d.storageMode = MTLStorageModePrivate;
	d.usage = MTLTextureUsageRenderTarget;
	return [[device newTextureWithDescriptor: d] autorelease];
}

static id<MTLTexture> surfaceTexture(IOSurfaceRef surface) {
	MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatBGRA8Unorm width: IOSurfaceGetWidth(surface) height: IOSurfaceGetHeight(surface) mipmapped: NO];
	d.storageMode = MTLStorageModeShared;
	d.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
	return [[device newTextureWithDescriptor: d iosurface: surface plane: 0] autorelease];
}

static void draw(MTLRenderPassDescriptor* pass, NSString* fragment, NSUInteger samples, NSUInteger attachments) {
	NSError* error = nil;
	MTLRenderPipelineDescriptor* d = [[[MTLRenderPipelineDescriptor alloc] init] autorelease];
	d.vertexFunction = [[library newFunctionWithName: @"corner"] autorelease];
	d.fragmentFunction = [[library newFunctionWithName: fragment] autorelease];
	d.rasterSampleCount = samples;
	for (NSUInteger i = 0; i < attachments; i++) {
		d.colorAttachments[i].pixelFormat = MTLPixelFormatBGRA8Unorm;
	}
	id<MTLRenderPipelineState> pipeline = [[device newRenderPipelineStateWithDescriptor: d error: &error] autorelease];
	CHECK(pipeline != nil, "%s", error.localizedDescription.UTF8String);
	if (!pipeline) {
		return;
	}
	id<MTLCommandBuffer> commandBuffer = [queue commandBuffer];
	id<MTLRenderCommandEncoder> encoder = [commandBuffer renderCommandEncoderWithDescriptor: pass];
	[encoder setRenderPipelineState: pipeline];
	[encoder drawPrimitives: MTLPrimitiveTypeTriangle vertexStart: 0 vertexCount: 3];
	[encoder endEncoding];
	[commandBuffer commit];
	[commandBuffer waitUntilCompleted];
	CHECK(commandBuffer.status == MTLCommandBufferStatusCompleted, "%s", commandBuffer.error.localizedDescription.UTF8String);
}

// the first `width` x `height` pixels were drawn; everything else still has the bytes from makeSurface()
static void checkSurface(const char* what, IOSurfaceRef surface, size_t rowBytes, size_t width, size_t height) {
	const size_t surfaceWidth = IOSurfaceGetWidth(surface), surfaceHeight = IOSurfaceGetHeight(surface);
	size_t wrong = 0, touched = 0, touchedAfter = 0;
	IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
	const uint8_t* base = IOSurfaceGetBaseAddress(surface);
	for (size_t y = 0; y < surfaceHeight; y++) {
		const uint8_t* p = base + y * rowBytes;
		for (size_t x = 0; x < surfaceWidth; x++, p += 4) {
			if (x < width && y < height) {
				wrong += p[2] != (x & 255) || p[1] != (y & 255) || p[0] != ((x >> 8) | ((y >> 8) << 4)) || p[3] != 255;
			} else {
				touched += p[0] != FILL || p[1] != FILL || p[2] != FILL || p[3] != FILL;
			}
		}
	}
	for (size_t i = surfaceHeight * rowBytes; i < (surfaceHeight + ROOM_ROWS) * rowBytes; i++) {
		touchedAfter += base[i] != FILL;
	}
	IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
	printf("%s %zux%zu: %zu wrong pixels, %zu changed outside the drawing, %zu bytes changed after the image\n", what,
		surfaceWidth, surfaceHeight, wrong, touched, touchedAfter);
	CHECK(wrong == 0 && touched == 0 && touchedAfter == 0, "%s", what);
}

static void resolve(size_t width, size_t height) {
	size_t rowBytes;
	IOSurfaceRef surface = makeSurface(width, height, &rowBytes);
	id<MTLTexture> target = surface ? surfaceTexture(surface) : nil;
	CHECK(target != nil, "no texture on the surface");
	if (target) {
		MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = makeTexture(width, height, 4);
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].storeAction = MTLStoreActionMultisampleResolve;
		pass.colorAttachments[0].resolveTexture = target;
		draw(pass, @"one", 4, 1);
		checkSurface("resolve", surface, rowBytes, width, height);
	}
	if (surface) {
		CFRelease(surface);
	}
}

static void smallerFirstAttachment(void) {
	size_t rowBytes;
	IOSurfaceRef surface = makeSurface(200, 120, &rowBytes);
	id<MTLTexture> target = surface ? surfaceTexture(surface) : nil;
	CHECK(target != nil, "no texture on the surface");
	if (target) {
		MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = makeTexture(128, 64, 1);
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		pass.colorAttachments[1].texture = target;
		pass.colorAttachments[1].loadAction = MTLLoadActionLoad;
		pass.colorAttachments[1].storeAction = MTLStoreActionStore;
		draw(pass, @"two", 1, 2);
		checkSurface("smaller first attachment", surface, rowBytes, 128, 64);
	}
	if (surface) {
		CFRelease(surface);
	}
}

int main(void) {
	@autoreleasepool {
		device = MTLCreateSystemDefaultDevice();
		if (!device) {
			printf("SKIP no Metal device\n");
			return 77;
		}
		printf("%s\n", device.name.UTF8String);
		NSError* error = nil;
		queue = [device newCommandQueue];
		library = [device newLibraryWithSource: source options: nil error: &error];
		if (!library) {
			printf("FAIL no library: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		smallerFirstAttachment();
		resolve(61, 23);
		resolve(1206, 21);
		resolve(1206, 2622);
		[library release];
		[queue release];
		[device release];
	}
	printf("%s\n", failures ? "FAILED" : "ALL PASSED");
	return failures ? 1 : 0;
}
