// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// CFLAGS: -fno-objc-arc -framework Foundation -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness

// Verifies access::read_write textures compiled from MSL source through both
// a top-level texture parameter and an argument buffer member.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString* const kSource =
	@"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"kernel void rw_top(texture2d<float, access::read_write> tex [[texture(0)]],\n"
	"                   uint i [[thread_position_in_grid]]) {\n"
	"	float v = tex.read(uint2(i, 0)).x;\n"
	"	tex.write(float4(v * 2.0f + 10.0f, 0.0f, 0.0f, 1.0f), uint2(i, 0));\n"
	"}\n"
	"struct RWArgs {\n"
	"	texture2d<float, access::read_write> tex [[id(0)]];\n"
	"};\n"
	"kernel void rw_argbuf(constant RWArgs &args [[buffer(0)]],\n"
	"                      uint i [[thread_position_in_grid]]) {\n"
	"	float v = args.tex.read(uint2(i, 0)).x;\n"
	"	args.tex.write(float4(v + 5.0f, 0.0f, 0.0f, 1.0f), uint2(i, 0));\n"
	"}\n";

static id<MTLTexture> makeTexture(id<MTLDevice> device, const float initial[4]) {
	MTLTextureDescriptor* desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatR32Float
		width: 4 height: 1 mipmapped: NO];
	desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
	desc.storageMode = MTLStorageModeShared;
	id<MTLTexture> tex = [[device newTextureWithDescriptor: desc] autorelease];
	if (tex != nil) {
		[tex replaceRegion: MTLRegionMake2D(0, 0, 4, 1) mipmapLevel: 0 withBytes: initial bytesPerRow: 4 * sizeof(float)];
	}
	return tex;
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}

		NSError* error = nil;
		id<MTLLibrary> library = [[device newLibraryWithSource: kSource options: nil error: &error] autorelease];
		CHECK(library != nil);
		if (library == nil) {
			printf("library: %s\nFAILED: %d\n", error.localizedDescription.UTF8String, failures);
			return 1;
		}

		id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];

		// Top-level access::read_write texture
		{
			id<MTLFunction> fn = [[library newFunctionWithName: @"rw_top"] autorelease];
			CHECK(fn != nil);
			MTLComputePipelineReflection* reflection = nil;
			error = nil;
			id<MTLComputePipelineState> pso = [[device newComputePipelineStateWithFunction: fn
				options: MTLPipelineOptionBindingInfo reflection: &reflection error: &error] autorelease];
			CHECK(pso != nil);
			if (pso == nil) {
				printf("rw_top pipeline: %s\n", error.localizedDescription.UTF8String);
			}
			CHECK(reflection != nil);
			BOOL sawBinding = NO;
			for (id<MTLBinding> binding in reflection.bindings) {
				if (binding.type == MTLBindingTypeTexture && binding.index == 0) {
					sawBinding = YES;
					CHECK(binding.access == MTLBindingAccessReadWrite);
				}
			}
			CHECK(sawBinding);

			const float initTop[4] = { 1.0f, 2.0f, 3.0f, 4.0f };
			id<MTLTexture> tex = makeTexture(device, initTop);
			CHECK(tex != nil);
			if (pso != nil && tex != nil) {
				id<MTLCommandBuffer> commands = [queue commandBuffer];
				id<MTLComputeCommandEncoder> compute = [commands computeCommandEncoder];
				[compute setComputePipelineState: pso];
				[compute setTexture: tex atIndex: 0];
				[compute dispatchThreads: MTLSizeMake(4, 1, 1) threadsPerThreadgroup: MTLSizeMake(4, 1, 1)];
				[compute endEncoding];
				[commands commit];
				[commands waitUntilCompleted];
				CHECK(commands.status == MTLCommandBufferStatusCompleted);

				if (commands.status == MTLCommandBufferStatusCompleted) {
					float out[4] = { 0 };
					[tex getBytes: out bytesPerRow: sizeof(out) fromRegion: MTLRegionMake2D(0, 0, 4, 1) mipmapLevel: 0];
					CHECK(out[0] == 12.0f && out[1] == 14.0f && out[2] == 16.0f && out[3] == 18.0f);
					printf("rw_top: %.1f, %.1f, %.1f, %.1f\n", out[0], out[1], out[2], out[3]);
				}
			}
		}

		// Argument buffer access::read_write texture
		{
			id<MTLFunction> fn = [[library newFunctionWithName: @"rw_argbuf"] autorelease];
			CHECK(fn != nil);
			error = nil;
			id<MTLComputePipelineState> pso = [[device newComputePipelineStateWithFunction: fn error: &error] autorelease];
			CHECK(pso != nil);
			if (pso == nil) {
				printf("rw_argbuf pipeline: %s\n", error.localizedDescription.UTF8String);
			}
			id<MTLArgumentEncoder> encoder = [[fn newArgumentEncoderWithBufferIndex: 0] autorelease];
			CHECK(encoder != nil);

			const float initArg[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
			id<MTLTexture> tex = makeTexture(device, initArg);
			CHECK(tex != nil);
			if (pso != nil && encoder != nil && tex != nil) {
				id<MTLBuffer> argBuf = [[device newBufferWithLength: encoder.encodedLength options: MTLResourceStorageModeShared] autorelease];
				[encoder setArgumentBuffer: argBuf offset: 0];
				[encoder setTexture: tex atIndex: 0];

				id<MTLCommandBuffer> commands = [queue commandBuffer];
				id<MTLComputeCommandEncoder> compute = [commands computeCommandEncoder];
				[compute setComputePipelineState: pso];
				[compute setBuffer: argBuf offset: 0 atIndex: 0];
				[compute useResource: tex usage: MTLResourceUsageRead | MTLResourceUsageWrite];
				[compute dispatchThreads: MTLSizeMake(4, 1, 1) threadsPerThreadgroup: MTLSizeMake(4, 1, 1)];
				[compute endEncoding];
				[commands commit];
				[commands waitUntilCompleted];
				CHECK(commands.status == MTLCommandBufferStatusCompleted);

				if (commands.status == MTLCommandBufferStatusCompleted) {
					float out[4] = { 0 };
					[tex getBytes: out bytesPerRow: sizeof(out) fromRegion: MTLRegionMake2D(0, 0, 4, 1) mipmapLevel: 0];
					CHECK(out[0] == 15.0f && out[1] == 25.0f && out[2] == 35.0f && out[3] == 45.0f);
					printf("rw_argbuf: %.1f, %.1f, %.1f, %.1f\n", out[0], out[1], out[2], out[3]);
				}
			}
		}
	}

	if (failures) {
		printf("FAILED: %d\n", failures);
		return 1;
	}
	printf("PASSED\n");
	return 0;
}
