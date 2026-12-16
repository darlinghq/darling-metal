// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Pass Indium's short-function-constants.metallib as the first argument.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

int main(int argc, char **argv)
{
	@autoreleasepool {
		if (argc != 2)
			return 2;
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device)
			return 77;

		NSError* error = nil;
		NSURL* url = [NSURL fileURLWithPath:@(argv[1])];
		id<MTLLibrary> library = [device newLibraryWithURL:url error:&error];
		if (!library) {
			NSLog(@"FAIL short constant library: %@", error);
			return 1;
		}
		id<MTLFunction> plain = [library newFunctionWithName:@"short_constants"];
		NSDictionary<NSString*, MTLFunctionConstant*>* reflected = plain.functionConstantsDictionary;
		if ([reflected[@"signed_value"] type] != MTLDataTypeShort ||
		    [reflected[@"unsigned_value"] type] != MTLDataTypeUShort) {
			puts("FAIL 16-bit function constant reflection");
			return 1;
		}
		[plain release];

		MTLFunctionConstantValues* values = [[MTLFunctionConstantValues alloc] init];
		int16_t signedValue = -32761;
		uint16_t unsignedValue = 65518;
		[values setConstantValue:&signedValue type:MTLDataTypeShort atIndex:0];
		[values setConstantValue:&unsignedValue type:MTLDataTypeUShort withName:@"unsigned_value"];
		id<MTLFunction> function = [library newFunctionWithName:@"short_constants" constantValues:values error:&error];
		if (!function) {
			NSLog(@"FAIL 16-bit specialization: %@", error);
			return 1;
		}
		id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:function error:&error];
		if (!pipeline) {
			NSLog(@"FAIL specialized pipeline: %@", error);
			return 1;
		}

		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLBuffer> out = [device newBufferWithLength:2 * sizeof(int32_t) options:MTLResourceStorageModeShared];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
		[encoder setComputePipelineState:pipeline];
		[encoder setBuffer:out offset:0 atIndex:0];
		[encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
		[encoder endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		const int32_t* result = out.contents;
		if (commands.status != MTLCommandBufferStatusCompleted || !result ||
		    result[0] != signedValue || result[1] != unsignedValue) {
			puts("FAIL shader read incorrect signed or unsigned specialization bits");
			return 1;
		}

		[values setConstantValue:&unsignedValue type:MTLDataTypeUShort atIndex:0];
		error = nil;
		if ([library newFunctionWithName:@"short_constants" constantValues:values error:&error] || !error) {
			puts("FAIL accepted the wrong signedness");
			return 1;
		}
		[values release];
		[out release];
		[queue release];
		[pipeline release];
		[function release];
		[library release];
		puts("PASS signed and unsigned 16-bit AIR function constants");
		return 0;
	}
}
