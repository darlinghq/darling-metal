// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

// The arguments a function declares, as reported for a library built from MSL source: -[MTLFunction vertexAttributes] and
// stageInputAttributes, and the argument lists of the render and compute pipeline reflections (MTLPipelineOptionArgumentInfo).
// The expected values were read on an Apple GPU Mac (arm64, macOS 27.0.1); the test runs there unchanged. Not checked here, because
// Darling reports them differently: the buffer alignment and data size of an argument (mslc's reflection gives neither), and the
// "vertexBuffer.N" argument a vertex descriptor's buffer adds to a render pipeline's vertex arguments (ignored below).
// Prints OK, or the failures, with exit status 0 for OK.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSString *const kSource =
	@"#include <metal_stdlib>\n"
	@"using namespace metal;\n"
	@"struct VIn { float4 pos [[attribute(0)]]; float2 uv [[attribute(2)]]; };\n"
	@"struct VOut { float4 position [[position]]; float2 uv; };\n"
	@"struct Params { float4x4 mvp; float scale; };\n"
	@"vertex VOut vmain(VIn in [[stage_in]], constant Params &params [[buffer(1)]], const device float *extra [[buffer(3)]]) {\n"
	@"  VOut out; out.position = params.mvp * in.pos * params.scale + extra[0]; out.uv = in.uv; return out;\n"
	@"}\n"
	@"fragment float4 fmain(VOut in [[stage_in]], texture2d<float> colorTex [[texture(0)]], sampler samp [[sampler(1)]], constant float4 &tint [[buffer(0)]]) {\n"
	@"  return colorTex.sample(samp, in.uv) * tint;\n"
	@"}\n"
	@"kernel void kmain(device float *outData [[buffer(0)]], texture2d<float, access::read> img [[texture(2)]], uint tid [[thread_position_in_grid]]) {\n"
	@"  outData[tid] = img.read(uint2(tid, 0)).x;\n"
	@"}\n";

// "name:type:index" of each argument, in the order listed, without the argument of a vertex descriptor's buffer.
static NSArray<NSString *> *describe(NSArray<MTLArgument *> *arguments)
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (MTLArgument *a in arguments) {
		if ([[a name] hasPrefix:@"vertexBuffer."])
			continue;
		[result addObject:[NSString stringWithFormat:@"%@:%ld:%lu", [a name], (long)[a type], (unsigned long)[a index]]];
	}
	return result;
}

static NSArray<NSString *> *describeAttributes(NSArray *attributes)
{
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (id a in attributes)
		[result addObject:[NSString stringWithFormat:@"%@:%lu:%ld:%d", [a name], (unsigned long)[a attributeIndex], (long)[a attributeType], (int)[a isActive]]];
	return result;
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) {
			printf("no Metal device\n");
			return 2;
		}
		NSError *error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource:kSource options:nil error:&error];
		CHECK(library != nil);
		if (!library) {
			printf("%s\n", [[error description] UTF8String]);
			return 1;
		}
		id<MTLFunction> vmain = [library newFunctionWithName:@"vmain"];
		id<MTLFunction> fmain = [library newFunctionWithName:@"fmain"];
		id<MTLFunction> kmain = [library newFunctionWithName:@"kmain"];
		CHECK(vmain != nil && fmain != nil && kmain != nil);

		// MTLDataTypeFloat4 is 6 and MTLDataTypeFloat2 is 4.
		NSArray *attributes = @[ @"pos:0:6:1", @"uv:2:4:1" ];
		CHECK([describeAttributes([vmain vertexAttributes]) isEqual:attributes]);
		CHECK([describeAttributes([vmain stageInputAttributes]) isEqual:attributes]);
		CHECK([[fmain vertexAttributes] count] == 0);

		MTLRenderPipelineDescriptor *d = [[MTLRenderPipelineDescriptor alloc] init];
		[d setVertexFunction:vmain];
		[d setFragmentFunction:fmain];
		[[[d colorAttachments] objectAtIndexedSubscript:0] setPixelFormat:MTLPixelFormatBGRA8Unorm];
		MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor];
		[[[vd attributes] objectAtIndexedSubscript:0] setFormat:MTLVertexFormatFloat4];
		[[[vd attributes] objectAtIndexedSubscript:0] setBufferIndex:4];
		[[[vd attributes] objectAtIndexedSubscript:0] setOffset:0];
		[[[vd attributes] objectAtIndexedSubscript:2] setFormat:MTLVertexFormatFloat2];
		[[[vd attributes] objectAtIndexedSubscript:2] setBufferIndex:4];
		[[[vd attributes] objectAtIndexedSubscript:2] setOffset:16];
		[[[vd layouts] objectAtIndexedSubscript:4] setStride:24];
		[d setVertexDescriptor:vd];

		// MTLArgumentTypeBuffer is 0, MTLArgumentTypeTexture 2, MTLArgumentTypeSampler 3. Arguments come in the order of the parameters.
		MTLRenderPipelineReflection *reflection = nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
		id<MTLRenderPipelineState> state = [device newRenderPipelineStateWithDescriptor:d options:MTLPipelineOptionArgumentInfo reflection:&reflection error:&error];
#pragma clang diagnostic pop
		CHECK(state != nil && reflection != nil);
		CHECK([describe([reflection vertexArguments]) isEqual:(@[ @"params:0:1", @"extra:0:3" ])]);
		CHECK([describe([reflection fragmentArguments]) isEqual:(@[ @"colorTex:2:0", @"samp:3:1", @"tint:0:0" ])]);

		MTLComputePipelineReflection *creflection = nil;
		id<MTLComputePipelineState> cstate = [device newComputePipelineStateWithFunction:kmain options:MTLPipelineOptionArgumentInfo reflection:&creflection error:&error];
		CHECK(cstate != nil && creflection != nil);
		CHECK([describe([creflection arguments]) isEqual:(@[ @"outData:0:0", @"img:2:2" ])]);

		// Without the option no argument is listed.
		MTLRenderPipelineReflection *none = nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
		id<MTLRenderPipelineState> state2 = [device newRenderPipelineStateWithDescriptor:d options:MTLPipelineOptionNone reflection:&none error:&error];
#pragma clang diagnostic pop
		CHECK(state2 != nil);
		CHECK([[none vertexArguments] count] == 0);
	}
	printf(failures ? "FAILED\n" : "OK\n");
	return failures ? 1 : 0;
}
