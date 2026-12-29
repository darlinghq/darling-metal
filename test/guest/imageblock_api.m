// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// Exercises explicit imageblocks and the unsupported implicit path. Exits 77 without Metal.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString* const source =
	@"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"struct Px { half4 colour [[raster_order_group(0)]]; float depth; };\n"
	"struct Implicit { half4 colour [[color(0)]]; };\n"
	"kernel void limits(imageblock<Px> block, threadgroup uint* dynamic [[threadgroup(0)]], "
	"ushort2 local [[thread_position_in_threadgroup]]) {\n"
	"  threadgroup uint fixed[4];\n"
	"  threadgroup_imageblock Px* pixel = block.data(local);\n"
	"  if (all(local == 0)) { fixed[0] = 1; dynamic[0] = fixed[0]; pixel->colour = half4(1); pixel->depth = 1; }\n"
	"}\n"
	"kernel void implicitBlock(imageblock<Implicit, imageblock_layout_implicit> block, "
	"ushort2 local [[thread_position_in_threadgroup]]) {\n"
	"  Implicit value = block.read(local); block.write(value, local);\n"
	"}\n";

typedef enum DispatchForm {
	DispatchThreadgroups,
	DispatchThreads,
	DispatchIndirect,
} DispatchForm;

static BOOL rejectsDispatch(id<MTLCommandQueue> queue, id<MTLComputePipelineState> pipeline,
	id<MTLBuffer> indirect, DispatchForm form, NSUInteger imageblockWidth, NSUInteger dynamicLength) {
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
	[encoder setComputePipelineState: pipeline];
	[encoder setImageblockWidth: imageblockWidth height: 1];
	[encoder setThreadgroupMemoryLength: dynamicLength atIndex: 0];
	BOOL rejected = NO;
	@try {
		switch (form) {
			case DispatchThreadgroups:
				[encoder dispatchThreadgroups: MTLSizeMake(1, 1, 1)
					threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
				break;
			case DispatchThreads:
				[encoder dispatchThreads: MTLSizeMake(1, 1, 1)
					threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
				break;
			case DispatchIndirect:
				[encoder dispatchThreadgroupsWithIndirectBuffer: indirect indirectBufferOffset: 0
					threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
				break;
		}
	} @catch (NSException* exception) {
		rejected = [exception.name isEqualToString: NSInvalidArgumentException]
			&& [exception.reason containsString: @"maxThreadgroupMemoryLength"];
	}
	[encoder endEncoding];
	return rejected;
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) return 77;
		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
		[encoder setImageblockWidth: 4 height: 3];
		BOOL rejected = NO;
		@try {
			[encoder setImageblockWidth: 0 height: 3];
		} @catch (NSException* exception) {
			rejected = [exception.name isEqualToString: NSInvalidArgumentException];
		}
		CHECK(rejected);
		[encoder endEncoding];

		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource: source options: nil error: &error];
		CHECK(library != nil);
		if (library == nil) {
			printf("library: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:
			[library newFunctionWithName: @"limits"] error: &error];
		CHECK(pipeline != nil);
		if (pipeline == nil) {
			printf("pipeline: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		CHECK(pipeline.staticThreadgroupMemoryLength == 16);
		CHECK([pipeline imageblockMemoryLengthForDimensions: MTLSizeMake(2, 3, 1)] == 96);

		const NSUInteger maximum = device.maxThreadgroupMemoryLength;
		CHECK(maximum >= 32);
		MTLDispatchThreadgroupsIndirectArguments one = { .threadgroupsPerGrid = { 1, 1, 1 } };
		id<MTLBuffer> indirect = [device newBufferWithBytes: &one length: sizeof(one)
			options: MTLResourceStorageModeShared];
		const NSUInteger oversizedWidth = maximum / 16 + 1;
		CHECK(rejectsDispatch(queue, pipeline, indirect, DispatchThreadgroups, oversizedWidth, 0));
		CHECK(rejectsDispatch(queue, pipeline, indirect, DispatchThreads, oversizedWidth, 0));
		CHECK(rejectsDispatch(queue, pipeline, indirect, DispatchIndirect, oversizedWidth, 0));
		CHECK(!rejectsDispatch(queue, pipeline, indirect, DispatchThreadgroups, 1, maximum - 32));
		CHECK(rejectsDispatch(queue, pipeline, indirect, DispatchThreadgroups, 1, maximum - 31));

		error = nil;
		id<MTLComputePipelineState> implicit = [device newComputePipelineStateWithFunction:
			[library newFunctionWithName: @"implicitBlock"] error: &error];
		CHECK(implicit == nil);
		CHECK([error.localizedDescription containsString: @"Tile imageblocks"]);

		MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.imageblockSampleLength = 16;
		pass.tileWidth = 4;
		pass.tileHeight = 3;
		pass.threadgroupMemoryLength = 192;
		CHECK(pass.imageblockSampleLength == 16);
		CHECK(pass.tileWidth == 4 && pass.tileHeight == 3);
		CHECK(pass.threadgroupMemoryLength == 192);
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
