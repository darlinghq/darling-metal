// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// Capture is unavailable without a capture engine. Scopes retain their identity and delimit work without side effects.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}
		MTLCaptureManager* manager = [MTLCaptureManager sharedCaptureManager];
		CHECK(manager == [MTLCaptureManager sharedCaptureManager]);
		CHECK(!manager.isCapturing);
		CHECK(![manager supportsDestination: MTLCaptureDestinationDeveloperTools]);
		CHECK(![manager supportsDestination: MTLCaptureDestinationGPUTraceDocument]);

		id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
		id<MTLCaptureScope> deviceScope = [[manager newCaptureScopeWithDevice: device] autorelease];
		id<MTLCaptureScope> queueScope = [[manager newCaptureScopeWithCommandQueue: queue] autorelease];
		CHECK(deviceScope.device == device && deviceScope.commandQueue == nil);
		CHECK(queueScope.device == device && queueScope.commandQueue == queue);
		deviceScope.label = @"frame";
		CHECK([deviceScope.label isEqualToString: @"frame"]);
		[deviceScope beginScope];
		[deviceScope endScope];

		MTLCaptureDescriptor* descriptor = [[[MTLCaptureDescriptor alloc] init] autorelease];
		descriptor.captureObject = queue;
		descriptor.destination = MTLCaptureDestinationGPUTraceDocument;
		descriptor.outputURL = [NSURL fileURLWithPath: @"/tmp/capture.gputrace"];
		NSError* error = nil;
		CHECK(![manager startCaptureWithDescriptor: descriptor error: &error]);
		CHECK([error.domain isEqualToString: MTLCaptureErrorDomain]);
		CHECK(error.code == MTLCaptureErrorNotSupported);
		CHECK(error.localizedDescription.length != 0);
		CHECK(!manager.isCapturing);
		[manager startCaptureWithDevice: device];
		[manager startCaptureWithCommandQueue: queue];
		[manager startCaptureWithScope: queueScope];
		[manager stopCapture];
		CHECK(!manager.isCapturing);
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures ? 1 : 0;
}
