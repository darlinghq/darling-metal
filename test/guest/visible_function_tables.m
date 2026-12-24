// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// MTLLinkedFunctions, MTLFunctionHandle and MTLVisibleFunctionTable: a compute pipeline that links visible functions
// gives handles for them, and the kernels call the functions the entries of its tables name, and the visible
// functions they call directly. Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include "visible_function_tables_metallib.h"

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static id<MTLLibrary> libraryOf(id<MTLDevice> device, const unsigned char* bytes, unsigned int length) {
	dispatch_data_t data = dispatch_data_create(bytes, length, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
	NSError* error = nil;
	id<MTLLibrary> library = [device newLibraryWithData: data error: &error];
	dispatch_release(data);
	return library;
}

static id<MTLComputePipelineState> pipelineOf(id<MTLDevice> device, id<MTLFunction> kernel, NSArray* linked, NSError** error) {
	MTLComputePipelineDescriptor* descriptor = [[MTLComputePipelineDescriptor new] autorelease];
	descriptor.computeFunction = kernel;
	if (linked) {
		MTLLinkedFunctions* functions = [MTLLinkedFunctions new];
		functions.functions = linked;
		descriptor.linkedFunctions = functions;
		[functions release];
	}
	return [device newComputePipelineStateWithDescriptor: descriptor options: MTLPipelineOptionNone reflection: nil error: error];
}

// Runs `pipeline` over `threads` threads with `first` at buffer 0 (a table or a buffer) and out at buffer 1, and
// returns out[0..3].
static void run(id<MTLDevice> device, id<MTLComputePipelineState> pipeline, id first, BOOL isTable, NSUInteger threads, float out[4]) {
	id<MTLCommandQueue> queue = [device newCommandQueue];
	id<MTLBuffer> outBuffer = [device newBufferWithLength: 4 * sizeof(float) options: MTLResourceStorageModeShared];
	for (int i = 0; i < 4; ++i) {
		((float*)outBuffer.contents)[i] = -100;
	}
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
	[encoder setComputePipelineState: pipeline];
	if (isTable) {
		[encoder setVisibleFunctionTable: first atBufferIndex: 0];
		[encoder useResource: first usage: MTLResourceUsageRead];
	} else if (first) {
		[encoder setBuffer: first offset: 0 atIndex: 0];
	}
	[encoder setBuffer: outBuffer offset: 0 atIndex: 1];
	[encoder dispatchThreadgroups: MTLSizeMake(threads, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
	[encoder endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	memcpy(out, outBuffer.contents, 4 * sizeof(float));
	[outBuffer release];
	[queue release];
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP no Metal device\n");
			return 77;
		}
		printf("device: %s\n", device.name.UTF8String);
		id<MTLLibrary> library = libraryOf(device, visible_functions_metallib, visible_functions_metallib_len);
		id<MTLLibrary> other = libraryOf(device, other_metallib, other_metallib_len);
		CHECK(library != nil);
		CHECK(other != nil);
		if (library == nil || other == nil) {
			printf("FAILED\n");
			return 1;
		}
		id<MTLFunction> twice = [[library newFunctionWithName: @"twice"] autorelease];
		id<MTLFunction> negate = [[library newFunctionWithName: @"negate"] autorelease];
		id<MTLFunction> storeSum = [[library newFunctionWithName: @"store_sum"] autorelease];
		id<MTLFunction> addTen = [[other newFunctionWithName: @"add_ten"] autorelease];
		CHECK(twice.functionType == MTLFunctionTypeVisible);
		CHECK(addTen.functionType == MTLFunctionTypeVisible);

		// a table of functions of the kernel's library
		NSError* error = nil;
		id<MTLComputePipelineState> pipeline = pipelineOf(device, [[library newFunctionWithName: @"table_call"] autorelease], @[ twice, negate ], &error);
		CHECK(pipeline != nil);
		id<MTLFunctionHandle> twiceHandle = [pipeline functionHandleWithFunction: twice];
		id<MTLFunctionHandle> negateHandle = [pipeline functionHandleWithFunction: negate];
		CHECK(twiceHandle != nil && negateHandle != nil);
		CHECK(twiceHandle.functionType == MTLFunctionTypeVisible);
		CHECK([twiceHandle.name isEqualToString: @"twice"]);
		CHECK(twiceHandle.device == device);
		CHECK([pipeline functionHandleWithFunction: storeSum] == nil);

		MTLVisibleFunctionTableDescriptor* tableDescriptor = [MTLVisibleFunctionTableDescriptor visibleFunctionTableDescriptor];
		tableDescriptor.functionCount = 3;
		id<MTLVisibleFunctionTable> table = [pipeline newVisibleFunctionTableWithDescriptor: tableDescriptor];
		CHECK(table != nil);
		CHECK([table conformsToProtocol: @protocol(MTLResource)]);
		CHECK(table.gpuResourceID._impl != 0);
		id<MTLFunctionHandle> handles[] = { twiceHandle, negateHandle, twiceHandle };
		[table setFunctions: handles withRange: NSMakeRange(0, 3)];
		float out[4];
		run(device, pipeline, table, YES, 3, out);
		CHECK(out[0] == 2 && out[1] == -2 && out[2] == 6);
		[table setFunction: negateHandle atIndex: 0];
		run(device, pipeline, table, YES, 1, out);
		CHECK(out[0] == -1);
		[table release];
		[pipeline release];

		// a table that names a function of another library
		pipeline = pipelineOf(device, [[library newFunctionWithName: @"table_call"] autorelease], @[ twice, negate, addTen ], &error);
		CHECK(pipeline != nil);
		table = [pipeline newVisibleFunctionTableWithDescriptor: tableDescriptor];
		[table setFunction: [pipeline functionHandleWithFunction: addTen] atIndex: 0];
		[table setFunction: [pipeline functionHandleWithFunction: twice] atIndex: 1];
		[table setFunction: [pipeline functionHandleWithFunction: negate] atIndex: 2];
		run(device, pipeline, table, YES, 3, out);
		CHECK(out[0] == 11 && out[1] == 4 && out[2] == -3);
		[table release];
		[pipeline release];

		// a direct call of a visible function of another library needs it linked
		id<MTLFunction> externalCall = [[library newFunctionWithName: @"external_call"] autorelease];
		error = nil;
		pipeline = [device newComputePipelineStateWithFunction: externalCall error: &error];
		CHECK(pipeline == nil && error != nil);
		pipeline = pipelineOf(device, externalCall, @[ addTen ], &error);
		CHECK(pipeline != nil);
		run(device, pipeline, nil, NO, 1, out);
		CHECK(out[0] == 13);
		[pipeline release];

		// a call through an address taken in the kernel needs no table
		pipeline = pipelineOf(device, [[library newFunctionWithName: @"pointer_choice"] autorelease], nil, &error);
		CHECK(pipeline != nil);
		uint32_t choice = 1;
		id<MTLBuffer> index = [device newBufferWithBytes: &choice length: sizeof(choice) options: MTLResourceStorageModeShared];
		run(device, pipeline, index, NO, 1, out);
		CHECK(out[0] == -3);
		[index release];
		[pipeline release];
	}
	printf(failures ? "FAILED\n" : "PASSED\n");
	return failures ? 1 : 0;
}
