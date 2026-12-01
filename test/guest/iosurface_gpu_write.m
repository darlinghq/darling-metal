// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Texels written by the GPU into a texture made from an IOSurface whose bytes per row exceed
// width * 4 are seen by a CPU reader of the surfaces memory at the surfaces own row stride,
// whether the GPU writes with a compute kernel (per-texel pattern) or a render pass (clear, then a
// draw covering part of the target). The reader locks the surface and reads through
// IOSurfaceGetBaseAddress. The padding bytes after each row are not guaranteed by the IOSurface
// contract, and some drivers write them (Honeykrisp, when a LINEAR image is cleared with no draw),
// so they are reported (INFO) and not checked; the texels must be exact and the bytes after the
// last row, up to the end of the allocation, are reported the same way. A texture
// getBytes (tight and padded caller strides) taken after the GPU write must agree with the memory.
// Prints SKIP without a Metal device.
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <string.h>

static int g_failures;
#define CHECKF(cond, ...) do { if (!(cond)) { printf("FAIL %d: %s: ", __LINE__, #cond); printf(__VA_ARGS__); printf("\n"); g_failures++; } } while (0)

static id<MTLDevice> g_device;
static id<MTLCommandQueue> g_queue;
static id<MTLLibrary> g_library;

// BGRA8: bytes b, g, r, a of the texel (x, y) that the kernel writes.
static void expectedKernel(size_t x, size_t y, uint8_t out[4])
{
	out[0] = (uint8_t)(x * 5 + 1); out[1] = (uint8_t)(y * 9 + 2); out[2] = (uint8_t)(x * 3 + y * 7 + 3); out[3] = 0xFF;
}

// the float to 8-bit conversion of a GPU may differ from the expected byte by one
static int sameTexel(const uint8_t* a, const uint8_t* b)
{
	for (int i = 0; i < 4; i++)
		if (a[i] != b[i] && a[i] + 1 != b[i] && a[i] != b[i] + 1)
			return 0;
	return 1;
}

static void fillSentinel(IOSurfaceRef s, size_t stride, size_t h)
{
	IOSurfaceLock(s, 0, NULL);
	memset(IOSurfaceGetBaseAddress(s), 0xEE, stride * h);
	IOSurfaceUnlock(s, 0, NULL);
}

static void waitFor(id<MTLCommandBuffer> cb)
{
	[cb commit];
	[cb waitUntilCompleted];
	CHECKF(cb.status == MTLCommandBufferStatusCompleted, "status %d", (int)cb.status);
}

// kind 0: exact per-texel pattern; kind 1: whole target cleared; kind 2: cleared, then the left
// half (x < w/2) drawn over with a second colour.
static void expected(int kind, size_t w, size_t x, size_t y, uint8_t out[4])
{
	if (kind == 0) { expectedKernel(x, y, out); return; }
	if (kind == 2 && x < w / 2) { out[0] = 0x40; out[1] = 0x80; out[2] = 0xFF; out[3] = 0xFF; return; }
	out[0] = 0x80; out[1] = 0x00; out[2] = 0xFF; out[3] = 0xFF;   // clear colour (1, 0, 0.5) as BGRA bytes
}

static void checkCase(size_t w, size_t h, size_t stride, int kind)
{
	char tag[96];
	snprintf(tag, sizeof(tag), "%zux%zu stride %zu kind %d", w, h, stride, kind);
	NSDictionary* props = @{ (id)kIOSurfaceWidth: @(w), (id)kIOSurfaceHeight: @(h), (id)kIOSurfaceBytesPerElement: @4,
		(id)kIOSurfaceBytesPerRow: @(stride), (id)kIOSurfacePixelFormat: @((uint32_t)0x42475241) };
	IOSurfaceRef s = IOSurfaceCreate((CFDictionaryRef)props);
	CHECKF(s != NULL, "%s: surface", tag);
	if (!s) return;
	size_t actual = IOSurfaceGetBytesPerRow(s);
	fillSentinel(s, actual, h);

	MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:w height:h mipmapped:NO];
	d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsageRenderTarget;
	d.storageMode = MTLStorageModeShared;
	id<MTLTexture> tex = [g_device newTextureWithDescriptor:d iosurface:s plane:0];
	CHECKF(tex != nil, "%s: texture", tag);
	if (!tex) { CFRelease(s); return; }

	id<MTLCommandBuffer> cb = [g_queue commandBuffer];
	if (kind == 0) {
		id<MTLComputePipelineState> ps = [g_device newComputePipelineStateWithFunction:[g_library newFunctionWithName:@"writePattern"] error:NULL];
		id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
		[e setComputePipelineState:ps];
		[e setTexture:tex atIndex:0];
		[e dispatchThreads:MTLSizeMake(w, h, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
		[e endEncoding];
		[ps release];
	} else {
		MTLRenderPassDescriptor* rp = [MTLRenderPassDescriptor renderPassDescriptor];
		rp.colorAttachments[0].texture = tex;
		rp.colorAttachments[0].loadAction = MTLLoadActionClear;
		rp.colorAttachments[0].storeAction = MTLStoreActionStore;
		rp.colorAttachments[0].clearColor = MTLClearColorMake(1.0, 0.0, 0.5, 1.0);
		id<MTLRenderCommandEncoder> e = [cb renderCommandEncoderWithDescriptor:rp];
		if (kind == 2) {
			MTLRenderPipelineDescriptor* pd = [[MTLRenderPipelineDescriptor alloc] init];
			pd.vertexFunction = [g_library newFunctionWithName:@"fullVertex"];
			pd.fragmentFunction = [g_library newFunctionWithName:@"halfFragment"];
			pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
			id<MTLRenderPipelineState> ps = [g_device newRenderPipelineStateWithDescriptor:pd error:NULL];
			[e setRenderPipelineState:ps];
			[e setScissorRect:(MTLScissorRect){0, 0, w / 2, h}];
			[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
			[ps release]; [pd release];
		}
		[e endEncoding];
	}
	waitFor(cb);

	// CPU read through the surface memory
	IOSurfaceLock(s, kIOSurfaceLockReadOnly, NULL);
	const uint8_t* base = IOSurfaceGetBaseAddress(s);
	size_t bad = 0, badPad = 0, badPast = 0;
	for (size_t y = 0; y < h; y++) {
		for (size_t x = 0; x < w; x++) {
			uint8_t e4[4]; expected(kind, w, x, y, e4);
			if (!sameTexel(base + y * actual + x * 4, e4)) {
				if (bad == 0) printf("  first bad texel (%zu,%zu): %02x%02x%02x%02x expected %02x%02x%02x%02x\n", x, y,
					base[y*actual+x*4], base[y*actual+x*4+1], base[y*actual+x*4+2], base[y*actual+x*4+3], e4[0], e4[1], e4[2], e4[3]);
				bad++;
			}
		}
		for (size_t i = w * 4; i < actual; i++)
			if (base[y * actual + i] != 0xEE) badPad++;
	}
	for (size_t i = actual * h; i < IOSurfaceGetAllocSize(s) && i < actual * h + 4096; i++)
		if (base[i] != 0xEE && base[i] != 0x00) badPast++;
	IOSurfaceUnlock(s, kIOSurfaceLockReadOnly, NULL);
	CHECKF(bad == 0, "%s: %zu bad texels read through the base address", tag, bad);
	if (badPad != 0)
		printf("INFO %s: %zu padding bytes changed (not guaranteed by the contract)\n", tag, badPad);
	if (badPast != 0)
		printf("INFO %s: %zu bytes after the last row changed\n", tag, badPast);

	// getBytes after the GPU write, tight and padded
	size_t strides[2] = { w * 4, w * 4 + 28 };
	for (int i = 0; i < 2; i++) {
		uint8_t* buf = malloc(strides[i] * h);
		memset(buf, 0xAB, strides[i] * h);
		[tex getBytes:buf bytesPerRow:strides[i] fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
		size_t b2 = 0, pad2 = 0;
		for (size_t y = 0; y < h; y++) {
			for (size_t x = 0; x < w; x++) {
				uint8_t e4[4]; expected(kind, w, x, y, e4);
				if (!sameTexel(buf + y * strides[i] + x * 4, e4)) b2++;
			}
			for (size_t k = w * 4; k < strides[i]; k++) if (buf[y * strides[i] + k] != 0xAB) pad2++;
		}
		CHECKF(b2 == 0, "%s: getBytes stride %zu: %zu bad texels", tag, strides[i], b2);
		CHECKF(pad2 == 0, "%s: getBytes stride %zu: %zu caller padding bytes written", tag, strides[i], pad2);
		free(buf);
	}
	[tex release];
	CFRelease(s);
}

int main(void)
{
	@autoreleasepool {
		g_device = MTLCreateSystemDefaultDevice();
		if (g_device == nil) { printf("SKIP: no Metal device\n"); return 77; }
		g_queue = [g_device newCommandQueue];
		NSError* error = nil;
		g_library = [g_device newLibraryWithSource:
			@"#include <metal_stdlib>\nusing namespace metal;\n"
			"kernel void writePattern(texture2d<float, access::write> t [[texture(0)]], uint2 g [[thread_position_in_grid]]) {\n"
			"	float4 c = float4(float((g.x * 3 + g.y * 7 + 3) & 255u) / 255.0, float((g.y * 9 + 2) & 255u) / 255.0, float((g.x * 5 + 1) & 255u) / 255.0, 1.0);\n"
			"	t.write(c, g);\n}\n"
			"struct V { float4 position [[position]]; };\n"
			"vertex V fullVertex(uint vid [[vertex_id]]) {\n"
			"	V o; o.position = float4((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0, 0.5, 1.0); return o;\n}\n"
			"fragment float4 halfFragment() { return float4(1.0, 128.0 / 255.0, 64.0 / 255.0, 1.0); }\n"
			options:nil error:&error];
		if (g_library == nil) { printf("FAIL: library: %s\n", [[error description] UTF8String]); return 1; }
		static const size_t widths[] = { 5, 16, 33, 100 };
		static const size_t aligns[] = { 0, 64, 256 };   // 0: tight
		for (size_t i = 0; i < 4; i++)
			for (size_t a = 0; a < 3; a++) {
				size_t w = widths[i], h = 7, stride = w * 4;
				if (aligns[a]) stride = (stride + aligns[a] - 1) / aligns[a] * aligns[a] + (a == 2 ? aligns[a] : 0);
				for (int kind = 0; kind < 3; kind++)
					checkCase(w, h, stride, kind);
			}
	}
	if (g_failures == 0) printf("PASS\n"); else printf("FAILED (%d)\n", g_failures);
	return g_failures ? 1 : 0;
}
