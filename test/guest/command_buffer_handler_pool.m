// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// Scheduled and completed handlers run inside an autorelease pool, as blocks on a dispatch queue do: what a
// handler autoreleases is released soon after.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdatomic.h>
#include <unistd.h>

static atomic_int released;

@interface Sentinel : NSObject
@end
@implementation Sentinel
- (void)dealloc {
	atomic_fetch_add(&released, 1);
	[super dealloc];
}
@end

static const int buffers = 20;

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];
		for (int i = 0; i < buffers; i++) {
			@autoreleasepool {
				id<MTLCommandBuffer> commands = [queue commandBuffer];
				[commands addScheduledHandler: ^(id<MTLCommandBuffer> cb) {
					[[[Sentinel alloc] init] autorelease];
				}];
				[commands addCompletedHandler: ^(id<MTLCommandBuffer> cb) {
					[[[Sentinel alloc] init] autorelease];
				}];
				[commands commit];
				[commands waitUntilCompleted];
			}
		}
		// the wait can return before the handlers have
		for (int attempt = 0; attempt < 200 && atomic_load(&released) != 2 * buffers; attempt++) {
			usleep(10000);
		}
		int count = atomic_load(&released);
		printf("released %d of %d\n", count, 2 * buffers);
		[queue release];
		[device release];
		printf("%s\n", count == 2 * buffers ? "PASS" : "FAIL");
		return count == 2 * buffers ? 0 : 1;
	}
}
