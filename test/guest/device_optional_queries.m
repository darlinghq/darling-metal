// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// Device queries that applications send without checking for them, and asynchronous library compilation, as Apple's
// public documentation of MTLDevice describes them. Prints OK, or the failures, with exit status 0 for OK.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void compile(id<MTLDevice> device, NSString *source, BOOL succeeds)
{
	dispatch_semaphore_t done = dispatch_semaphore_create(0);
	__block BOOL gotLibrary = NO, gotError = NO;
	[device newLibraryWithSource:source options:nil completionHandler:^(id<MTLLibrary> library, NSError *error) {
		gotLibrary = library != nil;
		gotError = error != nil;
		dispatch_semaphore_signal(done);
	}];
	CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC)) == 0);
	CHECK(gotLibrary == succeeds);
	if (!succeeds)
		CHECK(gotError);
	dispatch_release(done);
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		CHECK(device != nil);
		if (!device)
			return 1;

		MTLSamplePosition positions[4];
		[device getDefaultSamplePositions:positions count:1];
		CHECK(positions[0].x == 0.5f && positions[0].y == 0.5f);
		[device getDefaultSamplePositions:positions count:4];
		for (int i = 0; i < 4; i++)
			CHECK(positions[i].x > 0 && positions[i].x < 1 && positions[i].y > 0 && positions[i].y < 1);

		NSUInteger alignment = [device minimumTextureBufferAlignmentForPixelFormat:MTLPixelFormatRGBA8Unorm];
		CHECK(alignment > 0 && (alignment & (alignment - 1)) == 0);

		if (device.peerGroupID == 0) {
			CHECK(device.peerCount == 0);
		}

		compile(device, @"kernel void f() {}", YES);
		compile(device, @"not a program", NO);
	}

	if (!failures)
		printf("OK\n");
	return failures != 0;
}
