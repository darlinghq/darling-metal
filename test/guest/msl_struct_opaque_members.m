// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// Structs that hold pointers, textures and samplers, in libraries compiled from source (MSL specification,
// "Pointers and References" and "Resource types in structures"): passed by value and by reference through
// helpers, copied, returned, assigned member by member, nested and in arrays. The values a compute kernel
// reads through them and the pixels a fragment function samples through them are read back.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString* const kSource =
	@"#include <metal_stdlib>\nusing namespace metal;\n"
	"struct Block { float4 first; float4 table[3]; };\n"
	"struct Pointers { constant Block* block; constant float4* extra; int index; };\n"
	"struct Nest { Pointers inner; float scale; };\n"
	"struct Pair { texture2d<float> image; sampler way; };\n"
	"struct Bundle { constant Block* block; Pair pair; float scale; Pair both[2]; };\n"
	"static float4 readValue(Pointers p) { return p.block->table[p.index] + p.extra[1]; }\n"
	"static float4 readReference(thread Nest& n) { return readValue(n.inner) * n.scale; }\n"
	"static Pointers make(constant Block* block, constant float4* extra, int index) {\n"
	"	Pointers p;\n"
	"	p.block = block;\n"
	"	p.extra = extra;\n"
	"	p.index = index;\n"
	"	return p;\n"
	"}\n"
	"kernel void pointerStructs(constant Block& block [[buffer(0)]], constant float4* extra [[buffer(1)]],\n"
	"		device float4* out [[buffer(2)]]) {\n"
	"	Pointers a = {&block, extra, 0};\n"
	"	Pointers b;\n"
	"	b.block = &block;\n"
	"	b.extra = extra + 1;\n"
	"	b.index = 1;\n"
	"	Nest n = {b, 2.0};\n"
	"	Pointers list[2] = {a, make(&block, extra, 2)};\n"
	"	Pointers c = n.inner;\n"
	"	c.index = 2;\n"
	"	out[0] = readValue(a);\n"
	"	out[1] = readValue(b);\n"
	"	out[2] = readReference(n);\n"
	"	out[3] = readValue(list[1]);\n"
	"	out[4] = readValue(c) + list[0].block->first;\n"
	"	out[5] = *n.inner.extra + n.inner.block->first;\n"
	"}\n"
	"static float4 look(Pair pair, float2 at) { return pair.image.sample(pair.way, at); }\n"
	"static float4 through(Pair pair, float2 at) { return look(pair, at); }\n"
	"static float4 shade(thread Bundle& bundle, float2 at) {\n"
	"	return through(bundle.pair, at) * bundle.scale + bundle.block->first;\n"
	"}\n"
	"static Pair choose(Pair ignored, Pair wanted) { return wanted; }\n"
	"static Pair combine(Pair imageOf, Pair samplerOf) {\n"
	"	Pair result;\n"
	"	result.image = imageOf.image;\n"
	"	result.way = samplerOf.way;\n"
	"	return result;\n"
	"}\n"
	"vertex float4 fullscreen(uint vid [[vertex_id]]) {\n"
	"	float2 corner = float2((vid << 1) & 2, vid & 2);\n"
	"	return float4(corner * 2.0 - 1.0, 0.0, 1.0);\n"
	"}\n"
	"fragment float4 opaqueStructs(float4 position [[position]], constant Block& block [[buffer(0)]],\n"
	"		texture2d<float> red [[texture(0)]], texture2d<float> green [[texture(1)]],\n"
	"		sampler nearest [[sampler(0)]]) {\n"
	"	Pair first = {red, nearest};\n"
	"	Pair second;\n"
	"	second.image = green;\n"
	"	second.way = nearest;\n"
	"	Bundle bundle = {&block, first, 0.5, {second, first}};\n"
	"	Bundle copy = bundle;\n"
	"	copy.pair = choose(bundle.both[1], bundle.both[0]);\n"
	"	Pair list[2] = {combine(second, first), copy.pair};\n"
	"	float2 at = position.xy / 8.0;\n"
	"	switch (uint(position.x) / 2) {\n"
	"	case 0: return shade(bundle, at);\n"
	"	case 1: return shade(copy, at);\n"
	"	case 2: return look(list[0], at) * 0.25 + look(bundle.both[1], at) * 0.5;\n"
	"	default: return through(Pair{green, nearest}, at) * 0.75 + look(list[1], at) * 0.25;\n"
	"	}\n"
	"}\n";

typedef struct { float v[4]; } Float4;

static BOOL close4(const float* got, float r, float g, float b, float a) {
	float want[4] = { r, g, b, a };
	for (int i = 0; i < 4; i++) {
		if (!(fabsf(got[i] - want[i]) < 1e-5f)) {
			return NO;
		}
	}
	return YES;
}

static BOOL nearPixel(const uint8_t* got, int r, int g, int b, int a) {
	int want[4] = { r, g, b, a };
	for (int i = 0; i < 4; i++) {
		if (abs(got[i] - want[i]) > 1) {
			return NO;
		}
	}
	return YES;
}

static id<MTLTexture> solid(id<MTLDevice> device, uint8_t r, uint8_t g, uint8_t b) {
	MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
		width: 2 height: 2 mipmapped: NO];
	id<MTLTexture> texture = [[device newTextureWithDescriptor: descriptor] autorelease];
	uint8_t pixels[16];
	for (int i = 0; i < 4; i++) {
		pixels[i * 4] = r;
		pixels[i * 4 + 1] = g;
		pixels[i * 4 + 2] = b;
		pixels[i * 4 + 3] = 255;
	}
	[texture replaceRegion: MTLRegionMake2D(0, 0, 2, 2) mipmapLevel: 0 withBytes: pixels bytesPerRow: 8];
	return texture;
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

		// first = 0.0625, table[i] = i + 1, extra[i] = 10 (i + 1)
		float block[16] = { 0.0625f, 0.125f, 0.25f, 0.5f };
		float extra[16];
		for (int i = 0; i < 3; i++) {
			for (int j = 0; j < 4; j++) {
				block[4 + i * 4 + j] = i + 1;
			}
		}
		for (int i = 0; i < 4; i++) {
			for (int j = 0; j < 4; j++) {
				extra[i * 4 + j] = 10 * (i + 1);
			}
		}
		id<MTLBuffer> blockBuffer = [[device newBufferWithBytes: block length: sizeof(block) options: 0] autorelease];
		id<MTLBuffer> extraBuffer = [[device newBufferWithBytes: extra length: sizeof(extra) options: 0] autorelease];

		id<MTLFunction> kernel = [[library newFunctionWithName: @"pointerStructs"] autorelease];
		id<MTLComputePipelineState> compute = [[device newComputePipelineStateWithFunction: kernel error: &error] autorelease];
		CHECK(compute != nil);
		if (compute != nil) {
			id<MTLBuffer> out = [[device newBufferWithLength: 6 * sizeof(Float4) options: 0] autorelease];
			id<MTLCommandBuffer> commands = [queue commandBuffer];
			id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
			[encoder setComputePipelineState: compute];
			[encoder setBuffer: blockBuffer offset: 0 atIndex: 0];
			[encoder setBuffer: extraBuffer offset: 0 atIndex: 1];
			[encoder setBuffer: out offset: 0 atIndex: 2];
			[encoder dispatchThreadgroups: MTLSizeMake(1, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
			[encoder endEncoding];
			[commands commit];
			[commands waitUntilCompleted];
			const Float4* got = (const Float4*)out.contents;
			// table[0] + extra[1]
			CHECK(close4(got[0].v, 21, 21, 21, 21));
			// table[1] + extra[2]
			CHECK(close4(got[1].v, 32, 32, 32, 32));
			CHECK(close4(got[2].v, 64, 64, 64, 64));
			// table[2] + extra[1]
			CHECK(close4(got[3].v, 23, 23, 23, 23));
			// table[2] + extra[2] + first
			CHECK(close4(got[4].v, 33.0625f, 33.125f, 33.25f, 33.5f));
			// extra[1] + first
			CHECK(close4(got[5].v, 20.0625f, 20.125f, 20.25f, 20.5f));
			for (int i = 0; i < 6; i++) {
				printf("kernel %d: %g %g %g %g\n", i, got[i].v[0], got[i].v[1], got[i].v[2], got[i].v[3]);
			}
		}

		MTLRenderPipelineDescriptor* descriptor = [[MTLRenderPipelineDescriptor new] autorelease];
		descriptor.vertexFunction = [[library newFunctionWithName: @"fullscreen"] autorelease];
		descriptor.fragmentFunction = [[library newFunctionWithName: @"opaqueStructs"] autorelease];
		descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
		id<MTLRenderPipelineState> pipeline = [[device newRenderPipelineStateWithDescriptor: descriptor error: &error] autorelease];
		CHECK(pipeline != nil);
		if (pipeline == nil) {
			printf("pipeline: %s\n", error.localizedDescription.UTF8String);
		} else {
			MTLTextureDescriptor* targetDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
				width: 8 height: 8 mipmapped: NO];
			targetDescriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
			id<MTLTexture> target = [[device newTextureWithDescriptor: targetDescriptor] autorelease];
			MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
			pass.colorAttachments[0].texture = target;
			pass.colorAttachments[0].loadAction = MTLLoadActionClear;
			pass.colorAttachments[0].storeAction = MTLStoreActionStore;
			id<MTLSamplerState> sampler = [[device newSamplerStateWithDescriptor: [[MTLSamplerDescriptor new] autorelease]] autorelease];
			id<MTLCommandBuffer> commands = [queue commandBuffer];
			id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor: pass];
			[encoder setRenderPipelineState: pipeline];
			[encoder setFragmentBuffer: blockBuffer offset: 0 atIndex: 0];
			[encoder setFragmentTexture: solid(device, 204, 0, 0) atIndex: 0];
			[encoder setFragmentTexture: solid(device, 0, 102, 0) atIndex: 1];
			[encoder setFragmentSamplerState: sampler atIndex: 0];
			[encoder drawPrimitives: MTLPrimitiveTypeTriangle vertexStart: 0 vertexCount: 3];
			[encoder endEncoding];
			[commands commit];
			[commands waitUntilCompleted];
			uint8_t pixels[8 * 8 * 4];
			[target getBytes: pixels bytesPerRow: 32 fromRegion: MTLRegionMake2D(0, 0, 8, 8) mipmapLevel: 0];
			for (int column = 0; column < 4; column++) {
				const uint8_t* p = pixels + 3 * 32 + (column * 2 + 1) * 4;
				printf("column %d: %d %d %d %d\n", column, p[0], p[1], p[2], p[3]);
			}
			// red (0.8) * 0.5 + first
			CHECK(nearPixel(pixels + 3 * 32 + 1 * 4, 118, 32, 64, 255));
			// green (0.4) * 0.5 + first
			CHECK(nearPixel(pixels + 3 * 32 + 3 * 4, 16, 83, 64, 255));
			// green * 0.25 + red * 0.5
			CHECK(nearPixel(pixels + 3 * 32 + 5 * 4, 102, 26, 0, 191));
			// green * 0.75 + green * 0.25
			CHECK(nearPixel(pixels + 3 * 32 + 7 * 4, 0, 102, 0, 255));
		}

		if (failures) {
			printf("FAILED: %d\n", failures);
			return 1;
		}
		printf("PASS\n");
		return 0;
	}
}
