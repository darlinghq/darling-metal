// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Copyright (C) 2026 Lubos Dolezel
//
// Creating a texture does not depend on how long the GPU takes for command buffers already committed. The
// Metal documentation puts no time limit on either: newTextureWithDescriptor: returns a texture or nil, and a
// command buffer completes when its work is done. Twelve compute command buffers, committed together, keep the
// queue busy for a few seconds (calibrated, longer than one second), and textures are created while they run: a
// private one, a shared one and one backed by an IOSurface. Each must be created, and the command buffers must
// still complete with the expected results. The work is split so that no single dispatch runs longer than about
// half a second: GPUs end a dispatch that runs for seconds (Metal reports MTLCommandBufferErrorTimeout, NVIDIA's
// Linux driver loses the device), and that is not what this test is about.
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdint.h>

static NSString* const source = @
	"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"kernel void spin(device uint* out [[buffer(0)]], constant uint& count [[buffer(1)]],\n"
	"                 uint id [[thread_position_in_grid]]) {\n"
	"	uint x = id;\n"
	"	for (uint i = 0; i < count; i++) {\n"
	"		x = x * 1664525u + 1013904223u;\n"
	"	}\n"
	"	out[id] = x;\n"
	"}\n";

enum { threadCount = 64, busyCount = 12 };

// The kernel applies x -> a * x + c `count` times; the composition of such maps is computed by squaring.
static uint32_t expected(uint32_t id, uint32_t count)
{
	uint32_t a = 1, c = 0;                          // the map applied so far
	uint32_t stepA = 1664525u, stepC = 1013904223u; // the map applied 2^k times
	while (count != 0) {
		if (count & 1) {
			a = stepA * a;
			c = stepA * c + stepC;
		}
		stepC = stepA * stepC + stepC;
		stepA = stepA * stepA;
		count >>= 1;
	}
	return a * id + c;
}

static id<MTLCommandBuffer> dispatch(id<MTLCommandQueue> queue, id<MTLComputePipelineState> pipeline,
	id<MTLBuffer> out, uint32_t count)
{
	id<MTLCommandBuffer> commandBuffer = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
	[encoder setComputePipelineState: pipeline];
	[encoder setBuffer: out offset: 0 atIndex: 0];
	[encoder setBytes: &count length: sizeof(count) atIndex: 1];
	[encoder dispatchThreads: MTLSizeMake(threadCount, 1, 1) threadsPerThreadgroup: MTLSizeMake(threadCount, 1, 1)];
	[encoder endEncoding];
	[commandBuffer commit];
	return commandBuffer;
}

static int failures = 0;

static void expect(BOOL condition, const char* what)
{
	printf("%s: %s\n", condition ? "PASS" : "FAIL", what);
	if (!condition) {
		failures++;
	}
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}

		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource: source options: nil error: &error];
		id<MTLFunction> function = [library newFunctionWithName: @"spin"];
		id<MTLComputePipelineState> pipeline = function ?
			[device newComputePipelineStateWithFunction: function error: &error] : nil;
		if (pipeline == nil) {
			printf("FAIL: compute pipeline: %s\n", error.description.UTF8String);
			return 1;
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLBuffer> out = [device newBufferWithLength: threadCount * sizeof(uint32_t) options: MTLResourceStorageModeShared];

		// Calibrate: grow the loop until one dispatch takes a quarter of a second, then commit twelve of those.
		uint32_t count = 1u << 16;
		double seconds = 0;
		while (count < (1u << 30)) {
			NSDate* start = [NSDate date];
			id<MTLCommandBuffer> commandBuffer = dispatch(queue, pipeline, out, count);
			[commandBuffer waitUntilCompleted];
			seconds = -[start timeIntervalSinceNow];
			if (commandBuffer.status != MTLCommandBufferStatusCompleted) {
				printf("FAIL: calibration command buffer status %ld\n", (long)commandBuffer.status);
				return 1;
			}
			if (seconds >= 0.25) {
				break;
			}
			count *= 2;
		}
		printf("calibration: %u iterations took %.3f s; %d command buffers run that many each\n", count, seconds, busyCount);

		NSDate* start = [NSDate date];
		id<MTLCommandBuffer> busy[busyCount];
		id<MTLBuffer> busyOut[busyCount];
		for (int i = 0; i < busyCount; i++) {
			busyOut[i] = [device newBufferWithLength: threadCount * sizeof(uint32_t) options: MTLResourceStorageModeShared];
			busy[i] = [dispatch(queue, pipeline, busyOut[i], count) retain];
		}

		MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:
			MTLPixelFormatBGRA8Unorm width: 256 height: 256 mipmapped: YES];
		descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
		descriptor.storageMode = MTLStorageModePrivate;
		id<MTLTexture> privateTexture = [device newTextureWithDescriptor: descriptor];
		expect(privateTexture != nil, "a private texture is created while a long command buffer runs");

		descriptor.storageMode = MTLStorageModeShared;
		descriptor.mipmapLevelCount = 1;
		id<MTLTexture> sharedTexture = [device newTextureWithDescriptor: descriptor];
		expect(sharedTexture != nil, "a shared texture is created while a long command buffer runs");

		NSDictionary* properties = @{
			(id)kIOSurfaceWidth: @512,
			(id)kIOSurfaceHeight: @512,
			(id)kIOSurfaceBytesPerElement: @4,
			(id)kIOSurfaceBytesPerRow: @(512 * 4),
			(id)kIOSurfacePixelFormat: @((uint32_t)'BGRA'),
		};
		IOSurfaceRef surface = IOSurfaceCreate((CFDictionaryRef)properties);
		expect(surface != NULL, "IOSurfaceCreate");
		if (surface != NULL) {
			MTLTextureDescriptor* surfaceDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:
				MTLPixelFormatBGRA8Unorm width: 512 height: 512 mipmapped: NO];
			surfaceDescriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
			id<MTLTexture> surfaceTexture = [device newTextureWithDescriptor: surfaceDescriptor iosurface: surface plane: 0];
			expect(surfaceTexture != nil, "an IOSurface texture is created while a long command buffer runs");
			[surfaceTexture release];
			CFRelease(surface);
		}
		double created = -[start timeIntervalSinceNow];

		BOOL completed = YES, correct = YES;
		for (int i = 0; i < busyCount; i++) {
			[busy[i] waitUntilCompleted];
			if (busy[i].status != MTLCommandBufferStatusCompleted) {
				printf("command buffer %d: status %ld, error %s\n", i, (long)busy[i].status,
					busy[i].error.description.UTF8String);
				completed = NO;
			}
			const uint32_t* values = (const uint32_t*)busyOut[i].contents;
			for (uint32_t id = 0; id < threadCount; id++) {
				if (values[id] != expected(id, count)) {
					correct = NO;
				}
			}
			[busy[i] release];
			[busyOut[i] release];
		}
		double total = -[start timeIntervalSinceNow];
		printf("textures created after %.3f s; the command buffers completed after %.3f s\n", created, total);
		expect(completed, "the command buffers that kept the queue busy complete");
		expect(correct, "the command buffers that kept the queue busy wrote the expected values");

		[privateTexture release];
		[sharedTexture release];
	}
	printf("%s\n", failures == 0 ? "ALL PASSED" : "FAILED");
	return failures == 0 ? 0 : 1;
}
