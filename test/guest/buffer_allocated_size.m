// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// -[MTLResource allocatedSize] of buffers: at least the length, and a multiple of 16 KiB for a buffer longer than that.
// A kernel dispatched over whole threadgroups writes a little past the end of such a buffer; that leaves the other buffers
// and the later dispatches alone. The sizes were observed on macOS 27.3 (Apple M2), where this file passes as well.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString* const source = @"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"kernel void fill(device packed_float3* out [[buffer(0)]], constant float& value [[buffer(1)]], uint id [[thread_position_in_grid]]) {\n"
	"	out[id] = packed_float3(value, 0.0, -0.0);\n"
	"}\n";

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) {
			printf("SKIP no Metal device\n");
			return 77;
		}

		const struct { NSUInteger length, allocated; } sizes[] = {
			{ 16384, 16384 }, { 20000, 32768 }, { 43224, 49152 }, { 65536, 65536 }, { 100000, 114688 }, { 262144, 262144 }, { 1000000, 1015808 },
		};
		for (size_t i = 0; i < sizeof(sizes) / sizeof(*sizes); i++) {
			for (int shared = 0; shared < 2; shared++) {
				id<MTLBuffer> buffer = [device newBufferWithLength: sizes[i].length options: shared ? MTLResourceStorageModeShared : MTLResourceStorageModePrivate];
				CHECK(buffer.length == sizes[i].length);
				CHECK(buffer.allocatedSize == sizes[i].allocated);
				[buffer release];
			}
		}
		id<MTLBuffer> small = [device newBufferWithLength: 100 options: MTLResourceStorageModeShared];
		CHECK(small.length == 100 && small.allocatedSize >= 100);
		[small release];

		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource: source options: nil error: &error];
		if (!library) {
			printf("FAIL no library: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction: [[library newFunctionWithName: @"fill"] autorelease] error: &error];
		CHECK(pipeline != nil);

		// 3602 vertices of 12 bytes, in threadgroups of 32: the last 14 threads are beyond them
		enum { vertices = 3602, group = 32, groups = (vertices + group - 1) / group, count = 8 };
		id<MTLBuffer> buffers[count];
		for (int i = 0; i < count; i++) {
			buffers[i] = [device newBufferWithLength: vertices * 12 options: MTLResourceStorageModeShared];
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLCommandBuffer> commandBuffer = [queue commandBuffer];
		id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
		[encoder setComputePipelineState: pipeline];
		// the last buffer first, so its overrun comes before the others are used
		for (int i = count - 1; i >= 0; i--) {
			const float value = i + 1;
			[encoder setBuffer: buffers[i] offset: 0 atIndex: 0];
			[encoder setBytes: &value length: sizeof(value) atIndex: 1];
			[encoder dispatchThreadgroups: MTLSizeMake(groups, 1, 1) threadsPerThreadgroup: MTLSizeMake(group, 1, 1)];
			[encoder memoryBarrierWithScope: MTLBarrierScopeBuffers];
		}
		[encoder endEncoding];
		[commandBuffer commit];
		[commandBuffer waitUntilCompleted];
		CHECK(commandBuffer.status == MTLCommandBufferStatusCompleted);

		for (int i = 0; i < count; i++) {
			const float* values = buffers[i].contents;
			BOOL intact = YES;
			for (int v = 0; v < vertices; v++) {
				intact = intact && values[v * 3] == i + 1 && values[v * 3 + 1] == 0 && values[v * 3 + 2] == 0;
			}
			CHECK(intact);
			[buffers[i] release];
		}
		[queue release];
		[pipeline release];
		[library release];
	}
	printf("%s\n", failures ? "FAILED" : "ALL PASSED");
	return failures ? 1 : 0;
}
