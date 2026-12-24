// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// What 32-bit programs get from Metal on macOS 10.14: the framework has an i386 slice with its public descriptor
// classes and error domains, but the GPU drivers are 64-bit only, so there is no device. Evidence: Mach-O
// architectures of the framework and the driver bundles, and the framework's i386 symbol table (macOS 10.14.4).
// Build for i386 and x86_64.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
	@autoreleasepool {
#ifndef __LP64__
		CHECK(MTLCreateSystemDefaultDevice() == nil);
		NSArray* devices = MTLCopyAllDevices();
		CHECK(devices != nil && devices.count == 0);
		[devices release];
#endif
		CHECK([MTLCommandBufferErrorDomain isEqualToString: @"MTLCommandBufferErrorDomain"]);

		MTLArgumentDescriptor* argument = [MTLArgumentDescriptor argumentDescriptor];
		argument.index = 3;
		argument.arrayLength = 5;
		MTLArgumentDescriptor* argumentCopy = [[argument copy] autorelease];
		CHECK(argumentCopy.index == 3 && argumentCopy.arrayLength == 5);

		MTLCommandQueueDescriptor* queue = [[[MTLCommandQueueDescriptor alloc] init] autorelease];
		CHECK(queue.maxCommandBufferCount == 64);
		queue.maxCommandBufferCount = 8;
		CHECK(queue.maxCommandBufferCount == 8);

		MTLHeapDescriptor* heap = [[[MTLHeapDescriptor alloc] init] autorelease];
		CHECK(heap.storageMode == MTLStorageModePrivate);
		heap.size = 4096;
		heap.storageMode = MTLStorageModeShared;
		MTLHeapDescriptor* heapCopy = [[heap copy] autorelease];
		CHECK(heapCopy.size == 4096 && heapCopy.storageMode == MTLStorageModeShared);

		MTLIndirectCommandBufferDescriptor* commands = [[[MTLIndirectCommandBufferDescriptor alloc] init] autorelease];
		commands.maxVertexBufferBindCount = 2;
		commands.inheritBuffers = YES;
		MTLIndirectCommandBufferDescriptor* commandsCopy = [[commands copy] autorelease];
		CHECK(commandsCopy.maxVertexBufferBindCount == 2 && commandsCopy.inheritBuffers);

		CHECK([MTLCaptureManager sharedCaptureManager] != nil);
		CHECK(![MTLCaptureManager sharedCaptureManager].isCapturing);

		MTLSharedEventListener* listener = [[[MTLSharedEventListener alloc] init] autorelease];
		CHECK(listener != nil && listener.dispatchQueue != NULL);
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
