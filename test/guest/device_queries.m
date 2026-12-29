// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// Darling-specific: MTLDevice's argument-buffer tier and barycentric support answers, its threadgroup
// limits, and MTLCommandBuffer enqueue / scheduling waits. Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/message.h>
#include <dispatch/dispatch.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}

		// argumentBuffersSupport returns an 8-byte MTLArgumentBuffersTier.
		CHECK(sizeof(MTLArgumentBuffersTier) == sizeof(NSUInteger));
		NSUInteger tier = ((NSUInteger (*)(id, SEL))objc_msgSend)(device, @selector(argumentBuffersSupport));
		CHECK(tier == MTLArgumentBuffersTier1 || tier == MTLArgumentBuffersTier2);
		CHECK([device respondsToSelector: @selector(argumentBuffersSupport)]);
		CHECK([device respondsToSelector: @selector(supportsShaderBarycentricCoordinates)]);
		BOOL bary = ((BOOL (*)(id, SEL))objc_msgSend)(device, @selector(supportsShaderBarycentricCoordinates));
		CHECK(bary == device.areBarycentricCoordsSupported);

		BOOL limits = [device respondsToSelector: @selector(maxThreadsPerThreadgroup)]
			&& [device respondsToSelector: @selector(maxThreadgroupMemoryLength)];
		CHECK(limits);
		if (limits) {
			// a 24-byte MTLSize, returned through objc_msgSend_stret on x86_64
			MTLSize threads = device.maxThreadsPerThreadgroup;
			NSUInteger memory = device.maxThreadgroupMemoryLength;
			printf("maxThreadsPerThreadgroup %lu x %lu x %lu, maxThreadgroupMemoryLength %lu\n",
				(unsigned long)threads.width, (unsigned long)threads.height, (unsigned long)threads.depth, (unsigned long)memory);
			CHECK(threads.width >= 1 && threads.width <= 1024);
			CHECK(threads.height >= 1 && threads.height <= 1024);
			CHECK(threads.depth >= 1 && threads.depth <= 1024);
			CHECK(memory > 0);
		}

		id<MTLCommandQueue> queue = [device newCommandQueue];
		CHECK(queue != nil);
		id<MTLCommandBuffer> cb = [queue commandBuffer];
		CHECK(cb != nil);

		dispatch_semaphore_t scheduled = dispatch_semaphore_create(0);
		__block int scheduledCalls = 0;
		[cb addScheduledHandler: ^(id<MTLCommandBuffer> b) { scheduledCalls++; dispatch_semaphore_signal(scheduled); }];
		[cb enqueue];
		[cb commit];
		[cb waitUntilScheduled];
		CHECK(dispatch_semaphore_wait(scheduled, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
		CHECK(scheduledCalls == 1);
		[cb waitUntilCompleted];
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
