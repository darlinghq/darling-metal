// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/Metal.h>
#include "old_api_stage_region_metallib.h"

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = [MTLCreateSystemDefaultDevice() autorelease];
		if (!device) return 77;
		dispatch_data_t bytes = dispatch_data_create(old_api_stage_region_metallib,
			old_api_stage_region_metallib_len, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
		NSError* error = nil;
		id<MTLLibrary> library = [[device newLibraryWithData: bytes error: &error] autorelease];
		dispatch_release(bytes);
		id<MTLFunction> function = [[library newFunctionWithName: @"region"] autorelease];
		MTLComputePipelineDescriptor* descriptor = [[[MTLComputePipelineDescriptor alloc] init] autorelease];
		descriptor.computeFunction = function;
		// The kernel reads its grid region but declares no attributes.
		descriptor.stageInputDescriptor.attributes[0].format = MTLAttributeFormatFloat;
		descriptor.supportIndirectCommandBuffers = YES;
		id<MTLComputePipelineState> pipeline = [[device newComputePipelineStateWithDescriptor: descriptor
			options: MTLPipelineOptionNone reflection: NULL error: &error] autorelease];
		if (!pipeline) {
			printf("FAIL: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		if (!pipeline.supportIndirectCommandBuffers) {
			puts("FAIL: pipeline lost indirect command buffer support");
			return 1;
		}

		const MTLStageInRegionIndirectArguments region = { { 1, 3, 5 }, { 7, 9, 11 } };
		id<MTLBuffer> staging = [[device newBufferWithBytes: &region length: sizeof(region)
			options: MTLResourceStorageModeShared] autorelease];
		id<MTLBuffer> indirect = [[device newBufferWithLength: sizeof(region) + 4
			options: MTLResourceStorageModePrivate] autorelease];
		id<MTLBuffer> output = [[device newBufferWithLength: sizeof(region)
			options: MTLResourceStorageModeShared] autorelease];
		id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
		[blit copyFromBuffer: staging sourceOffset: 0 toBuffer: indirect destinationOffset: 4 size: sizeof(region)];
		[blit endEncoding];
		id<MTLComputeCommandEncoder> compute = [commands computeCommandEncoder];
		[compute setComputePipelineState: pipeline];
		[compute setStageInRegionWithIndirectBuffer: indirect indirectBufferOffset: 4];
		[compute setStageInRegionWithIndirectBuffer: indirect indirectBufferOffset: 5];
		[compute setBuffer: output offset: 0 atIndex: 0];
		[compute dispatchThreadgroups: MTLSizeMake(1, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
		[compute endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		BOOL ok = commands.status == MTLCommandBufferStatusCompleted
			&& memcmp(output.contents, &region, sizeof(region)) == 0;
		puts(ok ? "PASS" : "FAIL: indirect stage-in region");
		return ok ? 0 : 1;
	}
}
