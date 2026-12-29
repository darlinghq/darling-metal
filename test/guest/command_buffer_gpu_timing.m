// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// GPUStartTime and GPUEndTime are completion-only GPU intervals on the CACurrentMediaTime clock.
// Exits 77 without a Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#import <QuartzCore/CABase.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef struct {
	double hostStart;
	double hostEnd;
	double gpuStart;
	double gpuEnd;
} Measurement;

static Measurement measure(id<MTLCommandQueue> queue, id<MTLBuffer> buffer, NSUInteger fills)
{
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
	for (NSUInteger i = 0; i < fills; i++) {
		[blit fillBuffer: buffer range: NSMakeRange(0, buffer.length) value: (uint8_t)i];
	}
	[blit endEncoding];
	CHECK(commands.GPUStartTime == 0 && commands.GPUEndTime == 0);
	dispatch_semaphore_t handlerDone = dispatch_semaphore_create(0);
	__block double handlerStart = 0;
	__block double handlerEnd = 0;
	dispatch_retain(handlerDone);
	[commands addCompletedHandler: ^(id<MTLCommandBuffer> completed) {
		handlerStart = completed.GPUStartTime;
		handlerEnd = completed.GPUEndTime;
		dispatch_semaphore_signal(handlerDone);
		dispatch_release(handlerDone);
	}];
	Measurement result = { .hostStart = CACurrentMediaTime() };
	[commands commit];
	[commands waitUntilCompleted];
	result.hostEnd = CACurrentMediaTime();
	result.gpuStart = commands.GPUStartTime;
	result.gpuEnd = commands.GPUEndTime;
	const BOOL handled = dispatch_semaphore_wait(handlerDone, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0;
	CHECK(handled && handlerStart == result.gpuStart && handlerEnd == result.gpuEnd);
	dispatch_release(handlerDone);
	CHECK(result.hostStart <= result.gpuStart && result.gpuStart <= result.gpuEnd && result.gpuEnd <= result.hostEnd);
	return result;
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) {
			printf("SKIP no Metal device\n");
			return 77;
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLBuffer> buffer = [device newBufferWithLength: 8 << 20 options: MTLResourceStorageModePrivate];
		Measurement shortWork = measure(queue, buffer, 1);
		Measurement longWork = measure(queue, buffer, 64);
		CHECK(longWork.gpuEnd - longWork.gpuStart > shortWork.gpuEnd - shortWork.gpuStart);
		[buffer release];
		[queue release];
	}
	printf(failures ? "FAIL\n" : "PASS\n");
	return failures ? 1 : 0;
}
