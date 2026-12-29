// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// Verifies -[MTLCommandBuffer presentDrawable:] ignores nil, non-drawable objects,
// and uninitialized MTLDrawableInternal (null Indium drawable) without retaining or crashing.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL sDummyDeallocated = NO;

@interface DummyDrawable : NSObject
@end

@implementation DummyDrawable
- (void)dealloc {
	sDummyDeallocated = YES;
	[super dealloc];
}
@end

@interface RecordingDrawable : NSObject
{
@public
	dispatch_semaphore_t presented;
	unsigned calls;
	unsigned timing;
	CFTimeInterval argument;
}
@end

@implementation RecordingDrawable
- (void)recordTiming: (unsigned)kind argument: (CFTimeInterval)value {
	++calls;
	timing = kind;
	argument = value;
	dispatch_semaphore_signal(presented);
}
- (void)present {
	[self recordTiming: 0 argument: 0];
}
- (void)presentAtTime: (CFTimeInterval)value {
	[self recordTiming: 1 argument: value];
}
- (void)presentAfterMinimumDuration: (CFTimeInterval)value {
	[self recordTiming: 2 argument: value];
}
@end

static void checkPresentationSelectors(id<MTLCommandQueue> queue) {
	for (unsigned timing = 0; timing < 3; ++timing) {
		RecordingDrawable* drawable = [RecordingDrawable new];
		drawable->presented = dispatch_semaphore_create(0);
		id<MTLCommandBuffer> cb = [queue commandBuffer];
		switch (timing) {
			case 0: [cb presentDrawable: (id<MTLDrawable>)drawable]; break;
			case 1: [cb presentDrawable: (id<MTLDrawable>)drawable atTime: 0]; break;
			case 2: [cb presentDrawable: (id<MTLDrawable>)drawable afterMinimumDuration: 0]; break;
		}
		[cb commit];
		BOOL notified = dispatch_semaphore_wait(drawable->presented, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0;
		CHECK(notified);
		[cb waitUntilCompleted];
		if (notified) {
			CHECK(drawable->calls == 1 && drawable->timing == timing && drawable->argument == 0);
			dispatch_release(drawable->presented);
		}
		[drawable release];
	}
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLCommandBuffer> cb = [queue commandBuffer];

		[cb presentDrawable: nil];

		@autoreleasepool {
			DummyDrawable *dummy = [[DummyDrawable alloc] init];
			[cb presentDrawable: (id<MTLDrawable>)dummy];
			[dummy release];
		}
		CHECK(sDummyDeallocated);

		Class drawableCls = NSClassFromString(@"MTLDrawableInternal");
		if (drawableCls != Nil) {
			id emptyDrawable = class_createInstance(drawableCls, 0);
			[cb presentDrawable: (id<MTLDrawable>)emptyDrawable];
			[emptyDrawable release];
		}

		[cb commit];
		[cb waitUntilCompleted];
		CHECK(cb.status == MTLCommandBufferStatusCompleted);
		checkPresentationSelectors(queue);

		[queue release];
		[device release];
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
