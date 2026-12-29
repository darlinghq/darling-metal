// Copyright (C) 2026 Lubos Dolezel
// addsat and subsat on 64-bit integers from source: a result that does not saturate keeps all its bits.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
int main(void) { @autoreleasepool {
	id<MTLDevice> d = MTLCreateSystemDefaultDevice();
	NSString* s = @"#include <metal_stdlib>\nusing namespace metal;\n"
		"kernel void k(const device ulong* a [[buffer(0)]], const device ulong* b [[buffer(1)]], device ulong* o [[buffer(2)]], uint i [[thread_position_in_grid]]) {\n"
		" o[i*4] = addsat(a[i], b[i]); o[i*4+1] = subsat(a[i], b[i]);\n"
		" o[i*4+2] = ulong(addsat(long(a[i]), long(b[i]))); o[i*4+3] = ulong(subsat(long(a[i]), long(b[i]))); }\n";
	NSError* e = nil;
	id<MTLLibrary> l = [d newLibraryWithSource: s options: nil error: &e];
	id<MTLComputePipelineState> p = [d newComputePipelineStateWithFunction: [l newFunctionWithName: @"k"] error: &e];
	if (!p) { printf("%s\n", e.description.UTF8String); return 1; }
	uint64_t a[4] = { 0x500000007ULL, ~0ULL, 0x100000000ULL, 3 }, b[4] = { 0x200000003ULL, 5, 0x200000000ULL, 0x900000000ULL };
	id<MTLBuffer> A = [d newBufferWithBytes: a length: 32 options: 0], B = [d newBufferWithBytes: b length: 32 options: 0], O = [d newBufferWithLength: 128 options: 0];
	id<MTLCommandBuffer> c = [[d newCommandQueue] commandBuffer];
	id<MTLComputeCommandEncoder> x = [c computeCommandEncoder];
	[x setComputePipelineState: p]; [x setBuffer: A offset: 0 atIndex: 0]; [x setBuffer: B offset: 0 atIndex: 1]; [x setBuffer: O offset: 0 atIndex: 2];
	[x dispatchThreads: MTLSizeMake(4, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
	[x endEncoding]; [c commit]; [c waitUntilCompleted];
	const uint64_t* o = O.contents; int bad = 0;
	for (int i = 0; i < 4; i++) {
		uint64_t add = a[i] + b[i] < a[i] ? ~0ULL : a[i] + b[i], sub = a[i] < b[i] ? 0 : a[i] - b[i];
		printf("%llx %llx: add %llx (%llx) sub %llx (%llx)\n", a[i], b[i], o[i*4], add, o[i*4+1], sub);
		int64_t x1 = (int64_t)a[i], y1 = (int64_t)b[i], sadd, ssub;
		if (__builtin_add_overflow(x1, y1, &sadd)) sadd = x1 < 0 ? INT64_MIN : INT64_MAX;
		if (__builtin_sub_overflow(x1, y1, &ssub)) ssub = x1 < 0 ? INT64_MIN : INT64_MAX;
		printf("  signed add %llx (%llx) sub %llx (%llx)\n", o[i*4+2], (uint64_t)sadd, o[i*4+3], (uint64_t)ssub);
		bad |= o[i*4] != add || o[i*4+1] != sub || o[i*4+2] != (uint64_t)sadd || o[i*4+3] != (uint64_t)ssub;
	}
	printf(bad ? "FAIL\n" : "PASS\n"); return bad;
} }
