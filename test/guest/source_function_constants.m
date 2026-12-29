// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// CFLAGS: -fno-objc-arc -framework Foundation -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness

// Function constants of a library compiled from source: the values given by index or by name reach a kernel
// and a fragment function, is_function_constant_defined is true for a constant that was given a value and
// false for one that was not, and the function reports its constants.
// All 11 supported scalar function constant types (bool, char, uchar, short, ushort, int, uint, long, ulong,
// half, float) work. The last part checks an implementation limit of Darling, not Metal's behaviour (Metal
// accepts vector function constants, so it fails on macOS): a function that reads another constant type is
// refused with MTLLibraryErrorUnsupported, naming the constant, while the other functions of its library work.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString* const kSource =
	@"#include <metal_stdlib>\nusing namespace metal;\n"
	"constant uint kScale [[function_constant(0)]];\n"
	"constant bool kFlag [[function_constant(1)]];\n"
	"constant float kRed [[function_constant(2)]];\n"
	"constant char kChar [[function_constant(3)]];\n"
	"constant uchar kUChar [[function_constant(4)]];\n"
	"constant short kShort [[function_constant(5)]];\n"
	"constant ushort kUShort [[function_constant(6)]];\n"
	"constant half kHalf [[function_constant(7)]];\n"
	"constant long kLong [[function_constant(8)]];\n"
	"constant ulong kULong [[function_constant(9)]];\n"
	"constant float2 kVec [[function_constant(10)]];\n"
	"kernel void values(device uint* out [[buffer(0)]]) {\n"
	"	out[0] = kScale * 3;\n"
	"	out[1] = kFlag ? 1 : 2;\n"
	"	out[2] = is_function_constant_defined(kScale) ? 1 : 0;\n"
	"	out[3] = is_function_constant_defined(kFlag) ? 1 : 0;\n"
	"}\n"
	"kernel void scalars(device uint* out [[buffer(0)]], device ulong* out64 [[buffer(1)]]) {\n"
	"	out[0] = uint(int(kChar));\n"
	"	out[1] = uint(kUChar);\n"
	"	out[2] = uint(int(kShort));\n"
	"	out[3] = uint(kUShort);\n"
	"	out[4] = as_type<uint>(float(kHalf));\n"
	"	out64[0] = ulong(kLong);\n"
	"	out64[1] = kULong;\n"
	"}\n"
	"vertex float4 fullscreen(uint vid [[vertex_id]]) {\n"
	"	return float4(select(float2(-1), float2(3), bool2(vid == 1, vid == 2)), 0, 1);\n"
	"}\n"
	"fragment float4 tint() { return float4(kRed, is_function_constant_defined(kRed) ? 1.0f : 0.0f, 0, 1); }\n"
	"kernel void vectors(device float2* out [[buffer(0)]]) { out[0] = kVec; }\n";

static NSArray<NSNumber*>* runValues(id<MTLDevice> device, id<MTLFunction> function) {
	NSError* error = nil;
	id<MTLComputePipelineState> pso = [[device newComputePipelineStateWithFunction: function error: &error] autorelease];
	if (pso == nil) {
		printf("pipeline: %s\n", error.localizedDescription.UTF8String);
		return nil;
	}
	id<MTLBuffer> out = [[device newBufferWithLength: 16 options: MTLResourceStorageModeShared] autorelease];
	memset(out.contents, 0xee, 16);
	id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
	[encoder setComputePipelineState: pso];
	[encoder setBuffer: out offset: 0 atIndex: 0];
	[encoder dispatchThreadgroups: MTLSizeMake(1, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
	[encoder endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	const uint32_t* words = out.contents;
	return @[ @(words[0]), @(words[1]), @(words[2]), @(words[3]) ];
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
			printf("library: %s\nFAILED: %d\n", error.localizedDescription.UTF8String, failures + 1);
			return 1;
		}

		// a value by index for kScale, by name for kFlag
		MTLFunctionConstantValues* values = [[MTLFunctionConstantValues new] autorelease];
		uint32_t scale = 7;
		bool yes = true;
		[values setConstantValue: &scale type: MTLDataTypeUInt atIndex: 0];
		[values setConstantValue: &yes type: MTLDataTypeBool withName: @"kFlag"];
		id<MTLFunction> specialized = [[library newFunctionWithName: @"values" constantValues: values error: &error] autorelease];
		CHECK(specialized != nil);
		if (specialized != nil) {
			// QUIRK pinned here: the specialized function has no constants left to report (observed on an Apple M2,
			// macOS 27.3); the unspecialized one, below, lists them
			CHECK(specialized.functionConstantsDictionary != nil && specialized.functionConstantsDictionary.count == 0);
			NSArray<NSNumber*>* words = runValues(device, specialized);
			CHECK([words isEqual: (@[ @21, @1, @1, @1 ])]);
			if (words) printf("values with constants: %s\n", [words componentsJoinedByString: @","].UTF8String);
		}

		// without values every constant is undefined
		id<MTLFunction> plain = [[library newFunctionWithName: @"values"] autorelease];
		CHECK(plain != nil);
		if (plain != nil) {
			NSDictionary<NSString*, MTLFunctionConstant*>* constants = plain.functionConstantsDictionary;
			CHECK(constants.count == 2);
			CHECK(constants[@"kScale"].index == 0 && constants[@"kScale"].type == MTLDataTypeUInt && !constants[@"kScale"].required);
			CHECK(constants[@"kFlag"].index == 1 && constants[@"kFlag"].type == MTLDataTypeBool && !constants[@"kFlag"].required);
			NSArray<NSNumber*>* words = runValues(device, plain);
			// an undefined constant reads as zero or false
			CHECK([words isEqual: (@[ @0, @2, @0, @0 ])]);
		}

		// a fragment function's constant reaches the render pipeline
		float red = 1.0f;
		MTLFunctionConstantValues* tintValues = [[MTLFunctionConstantValues new] autorelease];
		[tintValues setConstantValue: &red type: MTLDataTypeFloat atIndex: 2];
		MTLRenderPipelineDescriptor* pd = [[MTLRenderPipelineDescriptor new] autorelease];
		pd.vertexFunction = [[library newFunctionWithName: @"fullscreen"] autorelease];
		CHECK(pd.vertexFunction != nil);
		pd.fragmentFunction = [[library newFunctionWithName: @"tint" constantValues: tintValues error: &error] autorelease];
		pd.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
		id<MTLRenderPipelineState> rps = [[device newRenderPipelineStateWithDescriptor: pd error: &error] autorelease];
		CHECK(rps != nil);
		if (rps != nil) {
			MTLTextureDescriptor* td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm width: 4 height: 4 mipmapped: NO];
			td.usage = MTLTextureUsageRenderTarget;
			id<MTLTexture> target = [[device newTextureWithDescriptor: td] autorelease];
			MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
			pass.colorAttachments[0].texture = target;
			pass.colorAttachments[0].loadAction = MTLLoadActionClear;
			pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 1, 1);
			pass.colorAttachments[0].storeAction = MTLStoreActionStore;
			id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
			id<MTLCommandBuffer> commands = [queue commandBuffer];
			id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor: pass];
			[encoder setRenderPipelineState: rps];
			[encoder drawPrimitives: MTLPrimitiveTypeTriangle vertexStart: 0 vertexCount: 3];
			[encoder endEncoding];
			[commands commit];
			[commands waitUntilCompleted];
			uint8_t pixel[4] = { 0 };
			[target getBytes: pixel bytesPerRow: 16 fromRegion: MTLRegionMake2D(1, 1, 1, 1) mipmapLevel: 0];
			printf("tint pixel: %u,%u,%u,%u\n", pixel[0], pixel[1], pixel[2], pixel[3]);
			CHECK(pixel[0] == 255 && pixel[1] == 255 && pixel[2] == 0 && pixel[3] == 255);
		}

		// all extra scalar types: char, uchar, short, ushort, half, long, ulong
		id<MTLFunction> plainScalars = [[library newFunctionWithName: @"scalars"] autorelease];
		CHECK(plainScalars != nil);
		if (plainScalars != nil) {
			NSDictionary<NSString*, MTLFunctionConstant*>* sc = plainScalars.functionConstantsDictionary;
			CHECK(sc.count == 7);
			CHECK(sc[@"kChar"].index == 3 && sc[@"kChar"].type == MTLDataTypeChar);
			CHECK(sc[@"kUChar"].index == 4 && sc[@"kUChar"].type == MTLDataTypeUChar);
			CHECK(sc[@"kShort"].index == 5 && sc[@"kShort"].type == MTLDataTypeShort);
			CHECK(sc[@"kUShort"].index == 6 && sc[@"kUShort"].type == MTLDataTypeUShort);
			CHECK(sc[@"kHalf"].index == 7 && sc[@"kHalf"].type == MTLDataTypeHalf);
			CHECK(sc[@"kLong"].index == 8 && sc[@"kLong"].type == MTLDataTypeLong);
			CHECK(sc[@"kULong"].index == 9 && sc[@"kULong"].type == MTLDataTypeULong);
			for (MTLFunctionConstant* constant in sc.allValues) CHECK(constant.required);
		}
		MTLFunctionConstantValues* scalarValues = [[MTLFunctionConstantValues new] autorelease];
		int8_t cVal = -5;
		uint8_t ucVal = 200;
		int16_t sVal = -1234;
		uint16_t usVal = 50000;
		uint16_t hVal = 0x3E00; // IEEE-754 binary16 for 1.5
		int64_t lVal = -0x0000000200000005LL;
		uint64_t ulVal = 0x0000000300000007ULL;
		[scalarValues setConstantValue: &cVal type: MTLDataTypeChar atIndex: 3];
		[scalarValues setConstantValue: &ucVal type: MTLDataTypeUChar atIndex: 4];
		[scalarValues setConstantValue: &sVal type: MTLDataTypeShort atIndex: 5];
		[scalarValues setConstantValue: &usVal type: MTLDataTypeUShort atIndex: 6];
		[scalarValues setConstantValue: &hVal type: MTLDataTypeHalf atIndex: 7];
		[scalarValues setConstantValue: &lVal type: MTLDataTypeLong atIndex: 8];
		[scalarValues setConstantValue: &ulVal type: MTLDataTypeULong withName: @"kULong"];
		error = nil;
		id<MTLFunction> scalarsFn = [[library newFunctionWithName: @"scalars" constantValues: scalarValues error: &error] autorelease];
		CHECK(scalarsFn != nil);
		if (scalarsFn == nil) {
			printf("scalars: %s\n", error.localizedDescription.UTF8String);
		} else {
			CHECK(scalarsFn.functionConstantsDictionary != nil && scalarsFn.functionConstantsDictionary.count == 0);
			error = nil;
			id<MTLComputePipelineState> pso = [[device newComputePipelineStateWithFunction: scalarsFn error: &error] autorelease];
			CHECK(pso != nil);
			if (pso != nil) {
				id<MTLBuffer> out32 = [[device newBufferWithLength: 20 options: MTLResourceStorageModeShared] autorelease];
				id<MTLBuffer> out64 = [[device newBufferWithLength: 16 options: MTLResourceStorageModeShared] autorelease];
				memset(out32.contents, 0xee, 20);
				memset(out64.contents, 0xee, 16);
				id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
				id<MTLCommandBuffer> commands = [queue commandBuffer];
				id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
				[encoder setComputePipelineState: pso];
				[encoder setBuffer: out32 offset: 0 atIndex: 0];
				[encoder setBuffer: out64 offset: 0 atIndex: 1];
				[encoder dispatchThreadgroups: MTLSizeMake(1, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
				[encoder endEncoding];
				[commands commit];
				[commands waitUntilCompleted];
				CHECK(commands.status == MTLCommandBufferStatusCompleted);
				if (commands.status == MTLCommandBufferStatusCompleted) {
					const uint32_t* w32 = out32.contents;
					const uint64_t* w64 = out64.contents;
					CHECK((int32_t)w32[0] == -5);
					CHECK(w32[1] == 200u);
					CHECK((int32_t)w32[2] == -1234);
					CHECK(w32[3] == 50000u);
					CHECK(w32[4] == 0x3FC00000u);
					CHECK((int64_t)w64[0] == lVal);
					CHECK(w64[1] == ulVal);
					printf("scalars: %d,%u,%d,%u,0x%x,%lld,%llu\n",
						(int32_t)w32[0], w32[1], (int32_t)w32[2], w32[3], w32[4],
						(long long)w64[0], (unsigned long long)w64[1]);
				}
			}
		}

		// signedness mismatch is refused
		MTLFunctionConstantValues* badScalar = [[MTLFunctionConstantValues new] autorelease];
		[badScalar setConstantValue: &usVal type: MTLDataTypeUShort atIndex: 5];
		error = nil;
		id<MTLFunction> wrongSign = [library newFunctionWithName: @"scalars" constantValues: badScalar error: &error];
		CHECK(wrongSign == nil && error != nil);

		// Implementation limit, not Metal's behaviour: the function reading the float2 constant is refused by
		// every way of making it
		error = nil;
		id<MTLFunction> vectors = [library newFunctionWithName: @"vectors" constantValues: [[MTLFunctionConstantValues new] autorelease] error: &error];
		CHECK(vectors == nil);
		CHECK(error != nil && [error.domain isEqualToString: MTLLibraryErrorDomain] && error.code == MTLLibraryErrorUnsupported);
		CHECK(error != nil && [error.localizedDescription rangeOfString: @"kVec"].location != NSNotFound);
		if (error) printf("vectors: %s\n", error.localizedDescription.UTF8String);
		id<MTLFunction> unnamed = [[library newFunctionWithName: @"vectors"] autorelease];
		CHECK(unnamed == nil);
		MTLFunctionDescriptor* fd = [MTLFunctionDescriptor functionDescriptor];
		fd.name = @"vectors";
		error = nil;
		id<MTLFunction> described = [[library newFunctionWithDescriptor: fd error: &error] autorelease];
		CHECK(described == nil);
		CHECK(error != nil && error.code == MTLLibraryErrorUnsupported);
	}
	if (failures) {
		printf("FAILED: %d\n", failures);
		return 1;
	}
	printf("PASSED\n");
	return 0;
}
