// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// GPU rendering into a texture made from a global IOSurface is in the surface's memory, for
// another process that looks the surface up and reads it, once the command buffer has
// completed, without any lock by the process that rendered, whether Metal renders into the
// surface's memory or into a copy of it (in Darling, where the host driver cannot import the
// memory, or with DMABuf off in the org.darlinghq.iosurface defaults). Cases: three sizes and
// row strides, waitUntilCompleted and a completed handler. The reader is this program run again
// with the surface's ID. Prints SKIP without a Metal device.
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#include <dispatch/dispatch.h>
#include <mach-o/dyld.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>

extern char** environ;

static int g_failures;
#define CHECKF(cond, ...) do { if (!(cond)) { printf("FAIL %d: %s: ", __LINE__, #cond); printf(__VA_ARGS__); printf("\n"); g_failures++; } } while (0)

// BGRA bytes of the clear colour (1, 0, 0.5, 1).
static const uint8_t kExpected[4] = { 0x80, 0x00, 0xFF, 0xFF };

static int sameTexel(const uint8_t* a, const uint8_t* b)
{
	for (int i = 0; i < 4; i++)
		if (a[i] != b[i] && a[i] + 1 != b[i] && a[i] != b[i] + 1)
			return 0;
	return 1;
}

// Reader: counts the texels of the surface that do not hold the clear colour.
static int readSurface(IOSurfaceID surfaceID)
{
	IOSurfaceRef surface = IOSurfaceLookup(surfaceID);
	if (surface == NULL) {
		printf("reader: no surface %u\n", surfaceID);
		return 2;
	}
	size_t width = IOSurfaceGetWidth(surface), height = IOSurfaceGetHeight(surface);
	size_t stride = IOSurfaceGetBytesPerRow(surface);
	IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
	const uint8_t* base = IOSurfaceGetBaseAddress(surface);
	size_t bad = 0;
	for (size_t y = 0; y < height; y++)
		for (size_t x = 0; x < width; x++)
			if (!sameTexel(base + y * stride + x * 4, kExpected)) {
				if (bad == 0)
					printf("reader: first bad texel (%zu,%zu): %02x%02x%02x%02x\n", x, y, base[y * stride + x * 4],
						base[y * stride + x * 4 + 1], base[y * stride + x * 4 + 2], base[y * stride + x * 4 + 3]);
				bad++;
			}
	IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
	CFRelease(surface);
	return bad == 0 ? 0 : 1;
}

static int runReader(IOSurfaceID surfaceID)
{
	char path[4096];
	uint32_t size = sizeof(path);
	if (_NSGetExecutablePath(path, &size) != 0)
		return -1;
	char idText[32];
	snprintf(idText, sizeof(idText), "%u", surfaceID);
	char* args[] = { path, "read", idText, NULL };
	pid_t pid;
	if (posix_spawn(&pid, path, NULL, NULL, args, environ) != 0)
		return -1;
	int status = 0;
	if (waitpid(pid, &status, 0) != pid || !WIFEXITED(status))
		return -1;
	return WEXITSTATUS(status);
}

static void checkCase(id<MTLDevice> device, id<MTLCommandQueue> queue, size_t width, size_t stride, int useHandler)
{
	char tag[64];
	snprintf(tag, sizeof(tag), "%zux4 stride %zu %s", width, stride, useHandler ? "handler" : "wait");
	const size_t height = 4;
	NSDictionary* properties = @{ (id)kIOSurfaceWidth: @(width), (id)kIOSurfaceHeight: @(height),
		(id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(stride),
		(id)kIOSurfacePixelFormat: @((uint32_t)0x42475241), (id)kIOSurfaceIsGlobal: @YES };
	IOSurfaceRef surface = IOSurfaceCreate((CFDictionaryRef)properties);
	CHECKF(surface != NULL, "%s: surface", tag);
	if (surface == NULL)
		return;
	IOSurfaceLock(surface, 0, NULL);
	memset(IOSurfaceGetBaseAddress(surface), 0x11, IOSurfaceGetBytesPerRow(surface) * height);
	IOSurfaceUnlock(surface, 0, NULL);

	MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatBGRA8Unorm
		width: width height: height mipmapped: NO];
	descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
	descriptor.storageMode = MTLStorageModeShared;
	id<MTLTexture> texture = [device newTextureWithDescriptor: descriptor iosurface: surface plane: 0];
	CHECKF(texture != nil, "%s: texture", tag);
	if (texture == nil) {
		CFRelease(surface);
		return;
	}

	MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = texture;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	pass.colorAttachments[0].clearColor = MTLClearColorMake(1.0, 0.0, 0.5, 1.0);
	id<MTLCommandBuffer> buffer = [queue commandBuffer];
	[[buffer renderCommandEncoderWithDescriptor: pass] endEncoding];
	dispatch_semaphore_t done = dispatch_semaphore_create(0);
	if (useHandler)
		[buffer addCompletedHandler: ^(id<MTLCommandBuffer> completed) { dispatch_semaphore_signal(done); }];
	[buffer commit];
	if (useHandler)
		dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
	else
		[buffer waitUntilCompleted];
	CHECKF(buffer.status == MTLCommandBufferStatusCompleted, "%s: status %d", tag, (int)buffer.status);

	int result = runReader(IOSurfaceGetID(surface));
	CHECKF(result == 0, "%s: the other process read %s", tag, result == 1 ? "texels without the rendering" : "nothing");
	dispatch_release(done);
	[texture release];
	CFRelease(surface);
}

int main(int argc, char** argv)
{
	if (argc == 3 && strcmp(argv[1], "read") == 0)
		return readSurface((IOSurfaceID)strtoul(argv[2], NULL, 10));
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];
		static const size_t widths[] = { 5, 16, 100 };
		static const size_t strides[] = { 32, 64, 448 };
		for (int i = 0; i < 3; i++)
			for (int handler = 0; handler < 2; handler++)
				checkCase(device, queue, widths[i], strides[i], handler);
		[queue release];
		[device release];
	}
	if (g_failures == 0)
		printf("PASS\n");
	else
		printf("FAILED (%d)\n", g_failures);
	return g_failures ? 1 : 0;
}
