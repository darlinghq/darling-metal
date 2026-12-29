// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>

static NSString* const source =
	@"#include <metal_stdlib>\n"
	"#include <metal_pack>\n"
	"using namespace metal;\n"
	"kernel void convert(const device float* input [[buffer(0)]],\n"
	"                    device uint* packed [[buffer(1)]], device float* unpacked [[buffer(2)]]) {\n"
	"  float4 v(input[0], input[1], input[2], input[3]);\n"
	"  half2 h(v.xy);\n"
	"  packed[0] = pack_float_to_unorm4x8(v);\n"
	"  packed[1] = pack_float_to_snorm4x8(v);\n"
	"  packed[2] = pack_half_to_unorm2x16(h);\n"
	"  packed[3] = pack_half_to_snorm2x16(h);\n"
	"  float4 a = unpack_unorm4x8_to_float(packed[0]);\n"
	"  float4 b = unpack_snorm4x8_to_float(packed[1]);\n"
	"  float2 c = float2(unpack_unorm2x16_to_half(packed[2]));\n"
	"  float2 d = float2(unpack_snorm2x16_to_half(packed[3]));\n"
	"  for (uint i = 0; i < 4; ++i) { unpacked[i] = a[i]; unpacked[4 + i] = b[i]; }\n"
	"  for (uint i = 0; i < 2; ++i) { unpacked[8 + i] = c[i]; unpacked[10 + i] = d[i]; }\n"
	"}\n";

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) return 77;

		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource: source options: nil error: &error];
		id<MTLFunction> function = [library newFunctionWithName: @"convert"];
		id<MTLComputePipelineState> pipeline = function ? [device newComputePipelineStateWithFunction: function error: &error] : nil;
		if (pipeline == nil) {
			printf("FAIL creating packing pipeline: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}

		const float values[] = { 0.5f, -0.5f, 1, -1 };
		const uint32_t expectedPacked[] = { 0x00ff0080, 0x817fc040, 0x00008000, 0xc0004000 };
		const float expectedUnpacked[] = { 128 / 255.0f, 0, 1, 0, 64 / 127.0f, -64 / 127.0f, 1, -1,
			0.5f, 0, 0.5f, -0.5f };
		id<MTLBuffer> input = [device newBufferWithBytes: values length: sizeof(values) options: MTLResourceStorageModeShared];
		id<MTLBuffer> packed = [device newBufferWithLength: sizeof(expectedPacked) options: MTLResourceStorageModeShared];
		id<MTLBuffer> unpacked = [device newBufferWithLength: sizeof(expectedUnpacked) options: MTLResourceStorageModeShared];
		id<MTLCommandQueue> queue = [device newCommandQueue];
		if (!input || !packed || !unpacked || !queue) {
			puts("FAIL allocating packing resources");
			return 1;
		}
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
		[encoder setComputePipelineState: pipeline];
		[encoder setBuffer: input offset: 0 atIndex: 0];
		[encoder setBuffer: packed offset: 0 atIndex: 1];
		[encoder setBuffer: unpacked offset: 0 atIndex: 2];
		[encoder dispatchThreadgroups: MTLSizeMake(1, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
		[encoder endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		if (commands.status != MTLCommandBufferStatusCompleted) {
			puts("FAIL executing packing commands");
			return 1;
		}

		const uint32_t* words = (const uint32_t*)packed.contents;
		const float* samples = (const float*)unpacked.contents;
		for (unsigned i = 0; i < sizeof(expectedPacked) / sizeof(expectedPacked[0]); ++i) {
			if (words[i] != expectedPacked[i]) {
				printf("FAIL packed slot %u: %#x != %#x\n", i, words[i], expectedPacked[i]);
				return 1;
			}
		}
		for (unsigned i = 0; i < sizeof(expectedUnpacked) / sizeof(expectedUnpacked[0]); ++i) {
			// A widened half can keep excess precision. Use half a binary16 ULP at 0.5.
			const float tolerance = i < 8 || i == 9 ? 1e-6f : 0x1p-12f;
			if (!(fabsf(samples[i] - expectedUnpacked[i]) <= tolerance)) {
				printf("FAIL unpacked slot %u: %.9g != %.9g\n", i, samples[i], expectedUnpacked[i]);
				return 1;
			}
		}
		puts("PASS normalized pack and unpack");
		return 0;
	}
}
