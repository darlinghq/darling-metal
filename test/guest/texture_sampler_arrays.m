// Copyright (C) 2026 Lubos Dolezel

// Runtime-compiled entry-point arrays use consecutive Metal resource indices in every shader stage.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString* const source =
	@"#include <metal_stdlib>\n"
	@"using namespace metal;\n"
	@"struct VOut { float4 position [[position]]; float red; };\n"
	@"vertex VOut vertex_arrays(uint id [[vertex_id]], array<texture2d<float, access::read>, 1> t [[texture(7)]]) {\n"
	@"  const float2 p[3] = { float2(-1,-1), float2(3,-1), float2(-1,3) };\n"
	@"  VOut o; o.position = float4(p[id], 0, 1); o.red = t[0].read(uint2(0)).r; return o;\n"
	@"}\n"
	@"fragment float4 fragment_arrays(VOut in [[stage_in]], array<texture2d<float>, 4> t [[texture(10)]],\n"
	@"    array<sampler, 2> s [[sampler(3)]], constant uint& index [[buffer(0)]]) {\n"
	@"  return t[index].sample(s[index & 1], float2(0.5)) + float4(in.red, 0, 0, 0);\n"
	@"}\n"
	@"kernel void textures31(array<texture2d<float, access::read>, 31> t [[texture(0)]],\n"
	@"    constant uint& index [[buffer(0)]], device float4* out [[buffer(1)]]) {\n"
	@"  out[0] = t[30].read(uint2(0)); out[1] = t[index].read(uint2(0));\n"
	@"  out[2] = is_null_texture(t[15]) ? float4(1) : float4(0);\n"
	@"}\n"
	@"kernel void samplers16(texture2d<float> t [[texture(0)]], array<sampler, 16> s [[sampler(0)]],\n"
	@"    constant uint& index [[buffer(0)]], device float4* out [[buffer(1)]]) {\n"
	@"  out[0] = t.sample(s[index], float2(1.25, 0.5)); out[1] = t.sample(s[0], float2(1.25, 0.5));\n"
	@"}\n"
	@"kernel void nil_sampler_scalar(texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], device float4* out [[buffer(0)]]) {\n"
	@"  out[0] = t.sample(s, float2(0.25, 0.5));\n"
	@"}\n"
	@"kernel void nil_sampler_array(texture2d<float> t [[texture(0)]], array<sampler, 2> s [[sampler(0)]], device float4* out [[buffer(0)]]) {\n"
	@"  out[0] = t.sample(s[1], float2(0.25, 0.5));\n"
	@"}\n"
	@"kernel void storage4(array<texture2d<float, access::write>, 4> t [[texture(20)]],\n"
	@"    constant uint& index [[buffer(0)]], constant float4& color [[buffer(1)]]) { t[index].write(color, uint2(0)); }\n";

static id<MTLTexture> texture(id<MTLDevice> device, float red, NSUInteger width, MTLTextureUsage usage)
{
	MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA32Float width:width height:1 mipmapped:NO];
	descriptor.storageMode = MTLStorageModeShared;
	descriptor.usage = usage;
	id<MTLTexture> result = [device newTextureWithDescriptor:descriptor];
	float texels[8] = { red, 0, 0, 1, 1 - red, 0, 0, 1 };
	[result replaceRegion:MTLRegionMake2D(0, 0, width, 1) mipmapLevel:0 withBytes:texels bytesPerRow:width * 4 * sizeof(float)];
	return [result autorelease];
}

static id<MTLSamplerState> sampler(id<MTLDevice> device, MTLSamplerAddressMode mode)
{
	MTLSamplerDescriptor* descriptor = [[[MTLSamplerDescriptor alloc] init] autorelease];
	descriptor.sAddressMode = mode;
	descriptor.tAddressMode = mode;
	return [[device newSamplerStateWithDescriptor:descriptor] autorelease];
}

static id<MTLComputePipelineState> computePipeline(id<MTLDevice> device, id<MTLLibrary> library, NSString* name,
	MTLComputePipelineReflection** reflection)
{
	id<MTLFunction> function = [[library newFunctionWithName:name] autorelease];
	NSError* error = nil;
	id<MTLComputePipelineState> result = [device newComputePipelineStateWithFunction:function options:MTLPipelineOptionBindingInfo
		reflection:reflection error:&error];
	if (result == nil) {
		printf("FAIL %s: %s\n", name.UTF8String, error.localizedDescription.UTF8String);
		failures++;
	}
	return [result autorelease];
}

static id<MTLCommandBuffer> beginCompute(id<MTLCommandQueue> queue, id<MTLComputePipelineState> pipeline,
	id<MTLComputeCommandEncoder>* output)
{
	id<MTLCommandBuffer> command = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
	[encoder setComputePipelineState:pipeline];
	*output = encoder;
	return command;
}

static void finishCompute(id<MTLCommandBuffer> command, id<MTLComputeCommandEncoder> encoder)
{
	[encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
	[encoder endEncoding];
	[command commit];
	[command waitUntilCompleted];
	CHECK(command.status == MTLCommandBufferStatusCompleted);
}

static MTLArgument* argumentNamed(NSArray<MTLArgument*>* arguments, NSString* name)
{
	for (MTLArgument* argument in arguments) {
		if ([argument.name isEqualToString:name])
			return argument;
	}
	return nil;
}

static id<MTLBinding> bindingNamed(NSArray<id<MTLBinding>>* bindings, NSString* name)
{
	for (id<MTLBinding> binding in bindings) {
		if ([binding.name isEqualToString:name])
			return binding;
	}
	return nil;
}

static void checkTextureReflection(MTLArgument* argument, id<MTLBinding> binding, NSUInteger index,
	NSUInteger length, MTLBindingAccess access)
{
	CHECK(argument != nil && argument.type == MTLArgumentTypeTexture && argument.index == index);
	CHECK(argument.arrayLength == length && argument.textureType == MTLTextureType2D && argument.access == access);
	CHECK(binding != nil && binding.type == MTLBindingTypeTexture && binding.index == index && binding.access == access);
	CHECK([(id<MTLTextureBinding>)binding arrayLength] == length);
	CHECK([(id<MTLTextureBinding>)binding textureType] == MTLTextureType2D);
}

static void testCompute(id<MTLDevice> device, id<MTLCommandQueue> queue, id<MTLLibrary> library)
{
	MTLComputePipelineReflection* reflection = nil;
	id<MTLComputePipelineState> pipeline = computePipeline(device, library, @"textures31", &reflection);
	if (pipeline == nil)
		return;
	MTLArgument* images = argumentNamed(reflection.arguments, @"t");
	id<MTLBinding> imageBinding = bindingNamed(reflection.bindings, @"t");
	checkTextureReflection(images, imageBinding, 0, 31, MTLBindingAccessReadOnly);

	id<MTLTexture> textures[31];
	for (NSUInteger i = 0; i < 31; i++)
		textures[i] = texture(device, (float)(i + 1) / 32.0f, 1, MTLTextureUsageShaderRead);
	textures[15] = nil;
	uint32_t index = 7;
	id<MTLBuffer> output = [[device newBufferWithLength:3 * 4 * sizeof(float) options:MTLResourceStorageModeShared] autorelease];
	id<MTLComputeCommandEncoder> encoder = nil;
	id<MTLCommandBuffer> command = beginCompute(queue, pipeline, &encoder);
	[encoder setTextures:textures withRange:NSMakeRange(0, 31)];
	[encoder setTexture:textures[7] atIndex:7];
	[encoder setBytes:&index length:sizeof(index) atIndex:0];
	[encoder setBuffer:output offset:0 atIndex:1];
	finishCompute(command, encoder);
	float* values = (float*)output.contents;
	CHECK(fabsf(values[0] - 31.0f / 32.0f) < 0.001f);
	CHECK(fabsf(values[4] - 8.0f / 32.0f) < 0.001f);
	CHECK(fabsf(values[8] - 1.0f) < 0.001f);

	reflection = nil;
	pipeline = computePipeline(device, library, @"samplers16", &reflection);
	if (pipeline == nil)
		return;
	MTLArgument* samplers = argumentNamed(reflection.arguments, @"s");
	id<MTLBinding> samplerBinding = bindingNamed(reflection.bindings, @"s");
	CHECK(samplers != nil && samplers.type == MTLArgumentTypeSampler && samplers.index == 0 && samplers.arrayLength == 16);
	CHECK(samplerBinding != nil && samplerBinding.type == MTLBindingTypeSampler && samplerBinding.index == 0);
	id<MTLSamplerState> clamp = sampler(device, MTLSamplerAddressModeClampToEdge);
	id<MTLSamplerState> repeat = sampler(device, MTLSamplerAddressModeRepeat);
	id<MTLSamplerState> states[16];
	float minimum[16], maximum[16];
	for (NSUInteger i = 0; i < 16; i++) {
		states[i] = clamp;
		minimum[i] = 0;
		maximum[i] = 0;
	}
	states[15] = repeat;
	index = 15;
	output = [[device newBufferWithLength:2 * 4 * sizeof(float) options:MTLResourceStorageModeShared] autorelease];
	command = beginCompute(queue, pipeline, &encoder);
	[encoder setTexture:texture(device, 0.25f, 2, MTLTextureUsageShaderRead) atIndex:0];
	[encoder setSamplerStates:states lodMinClamps:minimum lodMaxClamps:maximum withRange:NSMakeRange(0, 16)];
	[encoder setSamplerState:repeat lodMinClamp:0 lodMaxClamp:0 atIndex:15];
	[encoder setBytes:&index length:sizeof(index) atIndex:0];
	[encoder setBuffer:output offset:0 atIndex:1];
	finishCompute(command, encoder);
	values = (float*)output.contents;
	CHECK(fabsf(values[0] - 0.25f) < 0.001f && fabsf(values[4] - 0.75f) < 0.001f);

	float scalarNil[4], arrayNil[4];
	for (NSUInteger pass = 0; pass < 2; pass++) {
		pipeline = computePipeline(device, library, pass == 0 ? @"nil_sampler_scalar" : @"nil_sampler_array", NULL);
		if (pipeline == nil)
			return;
		output = [[device newBufferWithLength:4 * sizeof(float) options:MTLResourceStorageModeShared] autorelease];
		command = beginCompute(queue, pipeline, &encoder);
		[encoder setTexture:texture(device, 0.25f, 2, MTLTextureUsageShaderRead) atIndex:0];
		[encoder setSamplerState:nil atIndex:pass];
		[encoder setBuffer:output offset:0 atIndex:0];
		finishCompute(command, encoder);
		memcpy(pass == 0 ? scalarNil : arrayNil, output.contents, sizeof(scalarNil));
	}
	CHECK(memcmp(scalarNil, arrayNil, sizeof(scalarNil)) == 0);

	reflection = nil;
	pipeline = computePipeline(device, library, @"storage4", &reflection);
	if (pipeline == nil)
		return;
	checkTextureReflection(argumentNamed(reflection.arguments, @"t"), bindingNamed(reflection.bindings, @"t"),
		20, 4, MTLBindingAccessWriteOnly);
	id<MTLTexture> storage[4];
	for (NSUInteger i = 0; i < 4; i++)
		storage[i] = texture(device, 0, 1, MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite);
	index = 2;
	const float color[4] = { 0.2f, 0.4f, 0.6f, 1 };
	command = beginCompute(queue, pipeline, &encoder);
	[encoder setTextures:storage withRange:NSMakeRange(20, 4)];
	[encoder setBytes:&index length:sizeof(index) atIndex:0];
	[encoder setBytes:color length:sizeof(color) atIndex:1];
	finishCompute(command, encoder);
	float pixel[4];
	[storage[2] getBytes:pixel bytesPerRow:sizeof(pixel) fromRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0];
	CHECK(memcmp(pixel, color, sizeof(color)) == 0);
}

static void testRender(id<MTLDevice> device, id<MTLCommandQueue> queue, id<MTLLibrary> library)
{
	MTLRenderPipelineDescriptor* descriptor = [[[MTLRenderPipelineDescriptor alloc] init] autorelease];
	descriptor.vertexFunction = [[library newFunctionWithName:@"vertex_arrays"] autorelease];
	descriptor.fragmentFunction = [[library newFunctionWithName:@"fragment_arrays"] autorelease];
	descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA32Float;
	MTLRenderPipelineReflection* reflection = nil;
	NSError* error = nil;
	id<MTLRenderPipelineState> pipeline = [[device newRenderPipelineStateWithDescriptor:descriptor options:MTLPipelineOptionBindingInfo
		reflection:&reflection error:&error] autorelease];
	CHECK(pipeline != nil && reflection != nil);
	if (pipeline == nil)
		return;
	checkTextureReflection(argumentNamed(reflection.vertexArguments, @"t"), bindingNamed(reflection.vertexBindings, @"t"),
		7, 1, MTLBindingAccessReadOnly);
	checkTextureReflection(argumentNamed(reflection.fragmentArguments, @"t"), bindingNamed(reflection.fragmentBindings, @"t"),
		10, 4, MTLBindingAccessReadOnly);
	MTLArgument* samplers = argumentNamed(reflection.fragmentArguments, @"s");
	CHECK(samplers != nil && samplers.type == MTLArgumentTypeSampler && samplers.index == 3 && samplers.arrayLength == 2);

	id<MTLTexture> target = texture(device, 0, 2, MTLTextureUsageRenderTarget);
	MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = target;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	id<MTLCommandBuffer> command = [queue commandBuffer];
	id<MTLRenderCommandEncoder> encoder = [command renderCommandEncoderWithDescriptor:pass];
	[encoder setRenderPipelineState:pipeline];
	id<MTLTexture> vertex[1] = { texture(device, 0.25f, 1, MTLTextureUsageShaderRead) };
	id<MTLTexture> fragment[4] = {
		texture(device, 0.1f, 1, MTLTextureUsageShaderRead), texture(device, 0.2f, 1, MTLTextureUsageShaderRead),
		texture(device, 0.3f, 1, MTLTextureUsageShaderRead), texture(device, 0.4f, 1, MTLTextureUsageShaderRead)
	};
	id<MTLSamplerState> states[2] = { sampler(device, MTLSamplerAddressModeClampToEdge), sampler(device, MTLSamplerAddressModeRepeat) };
	float lods[2] = { 0, 0 };
	uint32_t index = 1;
	[encoder setVertexTextures:vertex withRange:NSMakeRange(7, 1)];
	[encoder setFragmentTextures:fragment withRange:NSMakeRange(10, 4)];
	[encoder setFragmentSamplerStates:states lodMinClamps:lods lodMaxClamps:lods withRange:NSMakeRange(3, 2)];
	[encoder setFragmentBytes:&index length:sizeof(index) atIndex:0];
	[encoder setScissorRect:(MTLScissorRect){ 0, 0, 1, 1 }];
	[encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
	[encoder setFragmentTexture:texture(device, 0.8f, 1, MTLTextureUsageShaderRead) atIndex:11];
	[encoder setFragmentSamplerState:states[1] atIndex:4];
	[encoder setScissorRect:(MTLScissorRect){ 1, 0, 1, 1 }];
	[encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
	[encoder endEncoding];
	[command commit];
	[command waitUntilCompleted];
	float pixels[8];
	[target getBytes:pixels bytesPerRow:sizeof(pixels) fromRegion:MTLRegionMake2D(0, 0, 2, 1) mipmapLevel:0];
	CHECK(fabsf(pixels[0] - 0.45f) < 0.001f && fabsf(pixels[4] - 1.05f) < 0.001f);
}

static void expectRejected(id<MTLDevice> device, NSString* body)
{
	NSError* error = nil;
	id<MTLLibrary> library = [device newLibraryWithSource:[@"#include <metal_stdlib>\nusing namespace metal;\n" stringByAppendingString:body]
		options:nil error:&error];
	CHECK(library == nil && error != nil);
	[library release];
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}
		NSError* error = nil;
		id<MTLLibrary> library = [[device newLibraryWithSource:source options:nil error:&error] autorelease];
		CHECK(library != nil);
		if (library == nil) {
			printf("%s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
		testCompute(device, queue, library);
		testRender(device, queue, library);

		expectRejected(device, @"kernel void k(array<texture2d<float>, 2> t [[texture(127)]]) {}\n");
		expectRejected(device, @"kernel void k(array<sampler, 17> s [[sampler(0)]]) {}\n");
		expectRejected(device, @"kernel void k(array<texture2d<float>, 4> t [[texture(0)]], texture2d<float> u [[texture(3)]]) {}\n");
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
