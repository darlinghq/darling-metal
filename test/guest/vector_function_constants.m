// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Function constants of vector types: they are reflected with their vector MTLDataType, and a value given with
// setConstantValue:type: in that type (a 3-component vector in the size of a 4-component one) sets each component.
// A value of the scalar type, or of another component count, is refused.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <dispatch/dispatch.h>
#include <string.h>
#include "vector_function_constants_metallib.h"

static int failures = 0;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static void run(id<MTLDevice> device, id<MTLFunction> function, uint32_t words[15])
{
	NSError* error = nil;
	id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction: function error: &error];
	if (pipeline == nil) {
		printf("pipeline: %s\n", error.description.UTF8String);
		memset(words, 0xee, 15 * 4);
		return;
	}
	id<MTLCommandQueue> queue = [device newCommandQueue];
	id<MTLBuffer> out = [device newBufferWithLength: 15 * 4 options: MTLResourceStorageModeShared];
	memset(out.contents, 0xee, 15 * 4);
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
	[encoder setComputePipelineState: pipeline];
	[encoder setBuffer: out offset: 0 atIndex: 0];
	[encoder dispatchThreadgroups: MTLSizeMake(1, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
	[encoder endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	memcpy(words, out.contents, 15 * 4);
	[out release];
	[pipeline release];
	[queue release];
}

static uint32_t floatBits(float value)
{
	uint32_t bits;
	memcpy(&bits, &value, 4);
	return bits;
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			puts("SKIP no device");
			return 77;
		}

		NSError* error = nil;
		dispatch_data_t data = dispatch_data_create(vector_function_constants_metallib, sizeof(vector_function_constants_metallib), NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
		id<MTLLibrary> library = [device newLibraryWithData: data error: &error];
		if (library == nil) {
			printf("FAIL library: %s\n", error.description.UTF8String);
			return 1;
		}

		id<MTLFunction> plain = [library newFunctionWithName: @"vector_constants"];
		NSDictionary<NSString*, MTLFunctionConstant*>* constants = plain.functionConstantsDictionary;
		CHECK(constants.count == 5);
		CHECK(constants[@"f2"].type == MTLDataTypeFloat2 && constants[@"f2"].index == 0);
		CHECK(constants[@"u3"].type == MTLDataTypeUShort3 && constants[@"u3"].index == 1);
		CHECK(constants[@"i4"].type == MTLDataTypeUInt4 && constants[@"i4"].index == 2);
		CHECK(constants[@"b2"].type == MTLDataTypeBool2 && constants[@"b2"].index == 3);
		CHECK(constants[@"h4"].type == MTLDataTypeHalf4 && constants[@"h4"].index == 4);

		MTLFunctionConstantValues* values = [[MTLFunctionConstantValues alloc] init];
		const float f2[2] = { 1.5f, -2.0f };
		const uint16_t u3[4] = { 1, 65535, 300, 0x5555 }; // the fourth is padding
		const uint32_t i4[4] = { 7, 0xffffffff, 0x80000000, 42 };
		const uint8_t b2[2] = { 0, 2 };
		const uint16_t h4[4] = { 0x3c00, 0xc000, 0x3800, 0x0000 }; // 1, -2, 0.5, 0
		[values setConstantValue: f2 type: MTLDataTypeFloat2 atIndex: 0];
		[values setConstantValue: u3 type: MTLDataTypeUShort3 withName: @"u3"];
		[values setConstantValue: i4 type: MTLDataTypeUInt4 atIndex: 2];
		[values setConstantValue: b2 type: MTLDataTypeBool2 atIndex: 3];
		[values setConstantValue: h4 type: MTLDataTypeHalf4 withName: @"h4"];
		id<MTLFunction> function = [library newFunctionWithName: @"vector_constants" constantValues: values error: &error];
		CHECK(function != nil);
		if (function == nil) {
			printf("specialization: %s\n", error.description.UTF8String);
		} else {
			uint32_t words[15];
			run(device, function, words);
			const uint32_t expected[15] = {
				floatBits(1.5f), floatBits(-2.0f),
				1, 65535, 300,
				7, 0xffffffff, 0x80000000, 42,
				0, 1,
				floatBits(1.0f), floatBits(-2.0f), floatBits(0.5f), floatBits(0.0f),
			};
			for (int i = 0; i < 15; i++) {
				if (words[i] != expected[i]) {
					printf("FAIL word %d is 0x%08x, expected 0x%08x\n", i, words[i], expected[i]);
					failures++;
				}
			}
		}

		// the scalar type, or another component count, is not the constant's type
		MTLFunctionConstantValues* scalar = [values copy];
		[scalar setConstantValue: f2 type: MTLDataTypeFloat atIndex: 0];
		error = nil;
		CHECK([library newFunctionWithName: @"vector_constants" constantValues: scalar error: &error] == nil && error != nil);
		MTLFunctionConstantValues* longer = [values copy];
		[longer setConstantValue: i4 type: MTLDataTypeUInt3 atIndex: 2];
		error = nil;
		CHECK([library newFunctionWithName: @"vector_constants" constantValues: longer error: &error] == nil && error != nil);

		puts(failures == 0 ? "PASS vector function constants" : "FAIL vector function constants");
	}
	return failures == 0 ? 0 : 1;
}
