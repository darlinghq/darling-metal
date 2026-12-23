// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// -newBufferWithLength:options: returns a zero-filled buffer in every storage mode, also when the device
// memory it lies in held another buffer's bytes before; so does a buffer placed in a heap that was just made.
// Private buffers are read back through a blit. Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s (%s, %lu bytes)\n", __LINE__, #c, what, (unsigned long)length); failures++; } } while (0)

static id<MTLDevice> device;
static id<MTLCommandQueue> queue;

// Checks that the buffer reads as zeroes, then leaves a pattern in it.
static void checkAndDirty(id<MTLBuffer> buffer, const char* what) {
	NSUInteger length = buffer.length & ~(NSUInteger)3;
	CHECK(buffer != nil);
	if (buffer == nil) {
		return;
	}
	id<MTLBuffer> readback = [device newBufferWithLength: length options: MTLResourceStorageModeShared];
	memset(readback.contents, 0xff, length);
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
	[blit copyFromBuffer: buffer sourceOffset: 0 toBuffer: readback destinationOffset: 0 size: length];
	[blit fillBuffer: buffer range: NSMakeRange(0, length) value: 0x5a];
	[blit endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	const uint8_t* bytes = readback.contents;
	NSUInteger nonzero = 0;
	for (NSUInteger i = 0; i < length; ++i) {
		nonzero += bytes[i] != 0;
	}
	CHECK(nonzero == 0);
	[readback release];
	[buffer release];
}

static void testBuffers(MTLResourceOptions options, const char* what) {
	const NSUInteger lengths[] = { 64, 1003, 65536, 6 << 20 };
	for (int i = 0; i < 4; ++i) {
		for (int round = 0; round < 3; ++round) {
			@autoreleasepool {
				checkAndDirty([device newBufferWithLength: lengths[i] options: options], what);
			}
		}
	}
}

static void testHeaps(MTLStorageMode mode, MTLResourceOptions options, const char* what) {
	for (int round = 0; round < 3; ++round) {
		@autoreleasepool {
			MTLHeapDescriptor* descriptor = [[MTLHeapDescriptor new] autorelease];
			descriptor.size = 1 << 20;
			descriptor.storageMode = mode;
			id<MTLHeap> heap = [device newHeapWithDescriptor: descriptor];
			checkAndDirty([heap newBufferWithLength: 1 << 19 options: options], what);
			[heap release];
		}
	}
}

int main(void) {
	@autoreleasepool {
		device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			return 77;
		}
		queue = [device newCommandQueue];
		testBuffers(MTLResourceStorageModeShared, "shared");
		testBuffers(MTLResourceStorageModeManaged, "managed");
		testBuffers(MTLResourceStorageModePrivate, "private");
		testHeaps(MTLStorageModeShared, MTLResourceStorageModeShared, "shared heap");
		testHeaps(MTLStorageModePrivate, MTLResourceStorageModePrivate, "private heap");
		[queue release];
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
