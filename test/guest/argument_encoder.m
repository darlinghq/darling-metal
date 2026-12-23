// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// -[MTLFunction newArgumentEncoderWithBufferIndex:] on a function compiled from source: a kernel reads two buffers and
// a texture through an argument buffer and writes their sum through a plain buffer argument. The behaviour is that of
// Apple's public documentation of MTLArgumentEncoder. Prints OK, or the failures, with exit status 0 for OK.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSString *const kSource =
	@"#include <metal_stdlib>\n"
	@"using namespace metal;\n"
	@"struct Inputs {\n"
	@"  device const float *a [[id(0)]];\n"
	@"  texture2d<float, access::read> tex [[id(1)]];\n"
	@"  device const float *b [[id(2)]];\n"
	@"};\n"
	@"kernel void sum(constant Inputs &in [[buffer(1)]], device float *out [[buffer(0)]], uint i [[thread_position_in_grid]]) {\n"
	@"  out[i] = in.a[i] + in.b[i] + in.tex.read(uint2(i, 0)).x;\n"
	@"}\n";

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		NSError *error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource:kSource options:nil error:&error];
		if (!library) {
			printf("FAIL: no library: %s\n", error.description.UTF8String);
			return 1;
		}
		id<MTLFunction> function = [library newFunctionWithName:@"sum"];
		id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:function error:&error];
		if (!pipeline) {
			printf("FAIL: no pipeline: %s\n", error.description.UTF8String);
			return 1;
		}

		id<MTLArgumentEncoder> encoder = [function newArgumentEncoderWithBufferIndex:1];
		CHECK(encoder != nil);
		if (!encoder)
			return 1;
		CHECK(encoder.device != nil);
		CHECK(encoder.encodedLength == 24);
		CHECK(encoder.alignment == 8);

		const float av[4] = {1, 2, 3, 4}, bv[4] = {10, 20, 30, 40}, tv[4] = {100, 200, 300, 400};
		id<MTLBuffer> a = [device newBufferWithBytes:av length:sizeof(av) options:MTLResourceStorageModeShared];
		id<MTLBuffer> b = [device newBufferWithBytes:bv length:sizeof(bv) options:MTLResourceStorageModeShared];
		id<MTLBuffer> out = [device newBufferWithLength:sizeof(av) options:MTLResourceStorageModeShared];
		MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float width:4 height:1 mipmapped:NO];
		id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
		[texture replaceRegion:MTLRegionMake2D(0, 0, 4, 1) mipmapLevel:0 withBytes:tv bytesPerRow:sizeof(tv)];

		id<MTLBuffer> arguments = [device newBufferWithLength:encoder.encodedLength options:MTLResourceStorageModeShared];
		[encoder setArgumentBuffer:arguments offset:0];
		[encoder setBuffer:a offset:0 atIndex:0];
		[encoder setTexture:texture atIndex:1];
		[encoder setBuffer:b offset:0 atIndex:2];

		id<MTLCommandBuffer> commands = [[device newCommandQueue] commandBuffer];
		id<MTLComputeCommandEncoder> compute = [commands computeCommandEncoder];
		[compute setComputePipelineState:pipeline];
		[compute setBuffer:out offset:0 atIndex:0];
		[compute setBuffer:arguments offset:0 atIndex:1];
		[compute useResource:a usage:MTLResourceUsageRead];
		[compute useResource:b usage:MTLResourceUsageRead];
		[compute useResource:texture usage:MTLResourceUsageRead];
		[compute dispatchThreads:MTLSizeMake(4, 1, 1) threadsPerThreadgroup:MTLSizeMake(4, 1, 1)];
		[compute endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		CHECK(commands.status == MTLCommandBufferStatusCompleted);

		const float *result = (const float *)out.contents;
		for (int i = 0; i < 4; i++)
			CHECK(result[i] == av[i] + bv[i] + tv[i]);
	}

	if (!failures)
		printf("OK\n");
	return failures != 0;
}
