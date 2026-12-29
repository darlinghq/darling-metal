// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// -[MTLFunction newArgumentEncoderWithBufferIndex:] on a function compiled from source: a kernel reads two buffers and
// a texture through an argument buffer and writes their sum through a plain buffer argument. The argument buffer is
// also filled by an encoder made from descriptors and by the app itself (gpuAddress, gpuResourceID). The behaviour is that of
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
		MTLArgumentBuffersTier tier = device.argumentBuffersSupport;
		CHECK(tier == MTLArgumentBuffersTier1 || tier == MTLArgumentBuffersTier2);
		CHECK(tier == MTLArgumentBuffersTier2 ? device.maxArgumentBufferSamplerCount == 1024
			: device.maxArgumentBufferSamplerCount <= 16);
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

		static const float av[4] = {1, 2, 3, 4}, bv[4] = {10, 20, 30, 40}, tv[4] = {100, 200, 300, 400};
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

		// runs the kernel with another argument buffer and compares the sum of the given inputs
		void (^run)(id<MTLBuffer>, const float *, const float *) = ^(id<MTLBuffer> buffer, const float *x, const float *y) {
			memset(out.contents, 0, out.length);
			id<MTLCommandBuffer> again = [[device newCommandQueue] commandBuffer];
			id<MTLComputeCommandEncoder> pass = [again computeCommandEncoder];
			[pass setComputePipelineState:pipeline];
			[pass setBuffer:out offset:0 atIndex:0];
			[pass setBuffer:buffer offset:0 atIndex:1];
			[pass useResource:a usage:MTLResourceUsageRead];
			[pass useResource:b usage:MTLResourceUsageRead];
			[pass useResource:texture usage:MTLResourceUsageRead];
			[pass dispatchThreads:MTLSizeMake(4, 1, 1) threadsPerThreadgroup:MTLSizeMake(4, 1, 1)];
			[pass endEncoding];
			[again commit];
			[again waitUntilCompleted];
			CHECK(again.status == MTLCommandBufferStatusCompleted);
			for (int i = 0; i < 4; i++)
				CHECK(((const float *)out.contents)[i] == x[i] + y[i] + tv[i]);
		};

		// an encoder made from descriptors lays the members out in the order they are listed
		NSMutableArray *members = [NSMutableArray array];
		const NSUInteger indices[3] = {0, 1, 2};
		for (int i = 0; i < 3; i++) {
			MTLArgumentDescriptor *member = [MTLArgumentDescriptor argumentDescriptor];
			member.index = indices[i];
			member.dataType = indices[i] == 1 ? MTLDataTypeTexture : MTLDataTypePointer;
			[members addObject:member];
		}
		id<MTLArgumentEncoder> described = [device newArgumentEncoderWithArguments:members];
		CHECK(described != nil && described.encodedLength == 24 && described.alignment == 8);
		id<MTLBuffer> swapped = [device newBufferWithLength:24 options:MTLResourceStorageModeShared];
		[described setArgumentBuffer:swapped offset:0];
		[described setBuffer:b offset:0 atIndex:0];
		[described setTexture:texture atIndex:1];
		[described setBuffer:b offset:0 atIndex:2];
		run(swapped, bv, bv);

		// QUIRK pinned here: listed out of index order, the list's order wins (observed on an Apple M2, macOS 27.3)
		id<MTLArgumentEncoder> shuffled = [device newArgumentEncoderWithArguments:@[members[2], members[0], members[1]]];
		id<MTLBuffer> slots3 = [device newBufferWithLength:24 options:MTLResourceStorageModeShared];
		memset(slots3.contents, 0, 24);
		[shuffled setArgumentBuffer:slots3 offset:0];
		[shuffled setBuffer:a offset:0 atIndex:0];
		[shuffled setTexture:texture atIndex:1];
		const uint64_t *order = (const uint64_t *)slots3.contents;
		CHECK(order[0] == 0 && order[1] == a.gpuAddress && order[2] == texture.gpuResourceID._impl);

		// A constant block uses the requested alignment and exposes its mapped bytes.
		MTLArgumentDescriptor *constant = [MTLArgumentDescriptor argumentDescriptor];
		constant.dataType = MTLDataTypeFloat;
		constant.constantBlockAlignment = 16;
		id<MTLArgumentEncoder> constants = [device newArgumentEncoderWithArguments:@[constant]];
		CHECK(constants != nil && constants.encodedLength == 16 && constants.alignment == 16);
		id<MTLBuffer> constantBuffer = [device newBufferWithLength:constants.encodedLength options:MTLResourceStorageModeShared];
		[constants setArgumentBuffer:constantBuffer offset:0];
		float *constantValue = (float *)[constants constantDataAtIndex:0];
		CHECK(constantValue != NULL);
		if (constantValue) {
			*constantValue = 7.0f;
			CHECK(*(float *)constantBuffer.contents == 7.0f);
		}

		// No slot of these encoders takes a pipeline state or an indirect command buffer. Metal reports that through
		// API validation, not through an exception, so the calls do nothing.
		id<MTLRenderPipelineState> noPipeline[1] = {nil};
		id<MTLIndirectCommandBuffer> noCommands[1] = {nil};
		int raised = 0;
		@try { [described setRenderPipelineStates:noPipeline withRange:NSMakeRange(0, 1)]; }
		@catch (NSException *e) { raised += [e.name isEqualToString:NSInvalidArgumentException]; }
		@try { [described setIndirectCommandBuffer:nil atIndex:0]; }
		@catch (NSException *e) { raised += [e.name isEqualToString:NSInvalidArgumentException]; }
		@try { [described setIndirectCommandBuffers:noCommands withRange:NSMakeRange(0, 1)]; }
		@catch (NSException *e) { raised += [e.name isEqualToString:NSInvalidArgumentException]; }
		CHECK(raised == 0);
		[described setRenderPipelineStates:noPipeline withRange:NSMakeRange(0, 0)];
		[described setIndirectCommandBuffers:noCommands withRange:NSMakeRange(0, 0)];

		// what the app writes itself: addresses and resource IDs
		CHECK(texture.gpuResourceID._impl != 0 && texture.gpuResourceID._impl == texture.gpuResourceID._impl);
		MTLSamplerDescriptor *samplerDescriptor = [[MTLSamplerDescriptor new] autorelease];
		samplerDescriptor.supportArgumentBuffers = YES;
		id<MTLSamplerState> sampler = [device newSamplerStateWithDescriptor:samplerDescriptor];
		CHECK(sampler.gpuResourceID._impl != 0 && sampler.gpuResourceID._impl != texture.gpuResourceID._impl);
		id<MTLBuffer> written = [device newBufferWithLength:24 options:MTLResourceStorageModeShared];
		uint64_t *slots = (uint64_t *)written.contents;
		slots[0] = a.gpuAddress;
		slots[1] = texture.gpuResourceID._impl;
		slots[2] = b.gpuAddress;
		run(written, av, bv);
		slots[0] = b.gpuAddress;
		run(written, bv, bv);
	}

	if (!failures)
		printf("OK\n");
	return failures != 0;
}
