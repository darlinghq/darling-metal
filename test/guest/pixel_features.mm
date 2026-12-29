// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// Barycentric coordinate ordering and raster-order-group execution. Exits 77 without a Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString* const source = [NSString stringWithUTF8String: R"metal(
#include <metal_stdlib>
using namespace metal;

struct V { float4 position [[position]]; float3 color; uint primitive [[flat]]; };

vertex V listVertex(uint id [[vertex_id]], constant float4* positions [[buffer(0)]],
	constant packed_float3* colors [[buffer(1)]]) {
	return { positions[id], colors[id], 0 };
}

vertex V stripVertex(uint id [[vertex_id]], constant float4* positions [[buffer(0)]],
	constant packed_float3* colors [[buffer(1)]]) {
	return { positions[id], colors[id], 0 };
}

vertex V orderedVertex(uint id [[vertex_id]]) {
	uint corner = id % 3;
	float2 p = corner == 0 ? float2(-1, -1) : corner == 1 ? float2(3, -1) : float2(-1, 3);
	return { float4(p, 0, 1), float3(0), id / 3 };
}

struct BaryOut { float4 weights [[color(0)]]; float4 color [[color(1)]]; };

fragment BaryOut bary3(V in [[stage_in]], float3 weights [[barycentric_coord]]) {
	return { float4(weights, 1), float4(in.color, 1) };
}

fragment BaryOut bary2(V in [[stage_in]], float2 weights [[barycentric_coord]]) {
	return { float4(weights, 1 - weights.x - weights.y, 1), float4(in.color, 1) };
}

struct NoPerspective { float4 position [[position]]; float3 color; uint primitive [[flat]];
	float3 weights [[barycentric_coord, center_no_perspective]]; };

fragment BaryOut baryNoPerspective(NoPerspective in [[stage_in]]) {
	return { float4(in.weights, 1), float4(in.color, 1) };
}

struct OrderedFields { uint a; uint b; uint c; };

static void advance(texture2d<uint, access::read_write> image, device uint* values,
	device OrderedFields* fields, uint2 pixel, uint width) {
	uint value = image.read(pixel).x;
	image.write(uint4(value * 3 + 1), pixel);
	uint index = pixel.y * width + pixel.x;
	values[index] = values[index] * 3 + 1;
	fields[index].a += 1;
	fields[index].b += 2;
	fields[index].c += 3;
}

struct OrderedOut { float4 color [[color(0), raster_order_group(2)]]; };

fragment OrderedOut ordered(V in [[stage_in]],
	texture2d<uint, access::read_write> image [[texture(0), raster_order_group(0)]],
	device uint* values [[buffer(0), raster_order_group(1)]],
	device OrderedFields* fields [[buffer(1), raster_order_group(1)]]) {
	uint2 pixel = uint2(in.position.xy);
	advance(image, values, fields, pixel, image.get_width());
	if (in.primitive == 7) return { float4(0) };
	if (in.primitive == 15) discard_fragment();
	advance(image, values, fields, pixel, image.get_width());
	return { float4(0) };
}

fragment float4 orderedFetch(float4 color [[color(0), raster_order_group(0)]]) {
	return color;
}
)metal"];

static id<MTLFunction> function(id<MTLLibrary> library, NSString* name, NSError** error) {
	MTLFunctionConstantValues* values = [MTLFunctionConstantValues new];
	id<MTLFunction> result = [library newFunctionWithName: name constantValues: values error: error];
	[values release];
	return result;
}

static id<MTLRenderPipelineState> pipeline(id<MTLDevice> device, id<MTLLibrary> library,
	NSString* vertex, NSString* fragment, MTLPixelFormat first, MTLPixelFormat second) {
	MTLRenderPipelineDescriptor* descriptor = [MTLRenderPipelineDescriptor new];
	descriptor.vertexFunction = [library newFunctionWithName: vertex];
	descriptor.fragmentFunction = [library newFunctionWithName: fragment];
	descriptor.colorAttachments[0].pixelFormat = first;
	if (second != MTLPixelFormatInvalid) descriptor.colorAttachments[1].pixelFormat = second;
	NSError* error = nil;
	id<MTLRenderPipelineState> result = [device newRenderPipelineStateWithDescriptor: descriptor error: &error];
	if (!result) printf("pipeline %s: %s\n", fragment.UTF8String, error.localizedDescription.UTF8String);
	[descriptor release];
	return result;
}

static id<MTLTexture> texture(id<MTLDevice> device, MTLPixelFormat format, NSUInteger width,
	NSUInteger height, MTLTextureUsage usage) {
	MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: format
		width: width height: height mipmapped: NO];
	descriptor.storageMode = MTLStorageModeShared;
	descriptor.usage = usage;
	return [device newTextureWithDescriptor: descriptor];
}

static void renderBarycentric(id<MTLDevice> device, id<MTLCommandQueue> queue, id<MTLLibrary> library,
	NSString* vertexName, NSString* fragmentName, MTLPrimitiveType primitive,
	const float* positions, const float* colors, NSUInteger vertices, BOOL strip) {
	const NSUInteger width = 8, height = 8;
	id<MTLRenderPipelineState> state = pipeline(device, library, vertexName, fragmentName,
		MTLPixelFormatRGBA32Float, MTLPixelFormatRGBA32Float);
	CHECK(state != nil);
	if (!state) return;
	id<MTLTexture> weights = texture(device, MTLPixelFormatRGBA32Float, width, height, MTLTextureUsageRenderTarget);
	id<MTLTexture> interpolated = texture(device, MTLPixelFormatRGBA32Float, width, height, MTLTextureUsageRenderTarget);
	id<MTLBuffer> positionBuffer = [device newBufferWithBytes: positions length: vertices * 4 * sizeof(float) options: MTLResourceStorageModeShared];
	id<MTLBuffer> colorBuffer = [device newBufferWithBytes: colors length: vertices * 3 * sizeof(float) options: MTLResourceStorageModeShared];
	MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
	for (NSUInteger i = 0; i < 2; i++) {
		pass.colorAttachments[i].texture = i ? interpolated : weights;
		pass.colorAttachments[i].loadAction = MTLLoadActionClear;
		pass.colorAttachments[i].storeAction = MTLStoreActionStore;
	}
	id<MTLCommandBuffer> command = [queue commandBuffer];
	id<MTLRenderCommandEncoder> encoder = [command renderCommandEncoderWithDescriptor: pass];
	[encoder setRenderPipelineState: state];
	[encoder setVertexBuffer: positionBuffer offset: 0 atIndex: 0];
	[encoder setVertexBuffer: colorBuffer offset: 0 atIndex: 1];
	[encoder drawPrimitives: primitive vertexStart: 0 vertexCount: vertices];
	[encoder endEncoding];
	[command commit];
	[command waitUntilCompleted];
	float bary[width * height * 4], color[width * height * 4];
	[weights getBytes: bary bytesPerRow: width * 4 * sizeof(float)
		fromRegion: MTLRegionMake2D(0, 0, width, height) mipmapLevel: 0];
	[interpolated getBytes: color bytesPerRow: width * 4 * sizeof(float)
		fromRegion: MTLRegionMake2D(0, 0, width, height) mipmapLevel: 0];
	NSUInteger samples[] = { 1 + 3 * width, 6 + 4 * width };
	for (NSUInteger s = 0; s < (strip ? 2u : 1u); s++) {
		NSUInteger pixel = samples[s];
		const float* b = bary + pixel * 4;
		const float* c = color + pixel * 4;
		CHECK(fabsf(b[0] + b[1] + b[2] - 1) < 0.0005f);
		if (!strip) CHECK(fabsf(b[1] - 0.09375f) < 0.0005f);
		NSUInteger order[3] = { 0, 1, 2 };
		if (strip && s == 1) { order[0] = 2; order[1] = 1; order[2] = 3; }
		if (strip) {
			// Which vertex of a strip's triangle comes first is not documented. The coordinates belong to the
			// triangle's own vertices in one of the three orders that keep its winding: the one that gives the
			// position of the pixel.
			const float x = (pixel % width + 0.5f) / width * 2 - 1, y = 1 - (pixel / width + 0.5f) / height * 2;
			const NSUInteger winding[3] = { order[0], order[1], order[2] };
			BOOL found = NO;
			for (NSUInteger rotation = 0; rotation < 3 && !found; rotation++) {
				float px = 0, py = 0;
				for (NSUInteger i = 0; i < 3; i++) {
					order[i] = winding[(i + rotation) % 3];
					px += b[i] * positions[order[i] * 4];
					py += b[i] * positions[order[i] * 4 + 1];
				}
				found = fabsf(px - x) < 0.002f && fabsf(py - y) < 0.002f;
			}
			CHECK(found);
		}
		for (NSUInteger channel = 0; channel < 3; channel++) {
			float expected = 0;
			for (NSUInteger i = 0; i < 3; i++) expected += b[i] * colors[order[i] * 3 + channel];
			CHECK(fabsf(c[channel] - expected) < 0.002f);
		}
	}
	[positionBuffer release]; [colorBuffer release]; [weights release]; [interpolated release]; [state release];
}

static constexpr NSUInteger triangleCount = 62;

static uint32_t orderedExpected(void) {
	uint32_t value = 0;
	for (unsigned primitive = 0; primitive < triangleCount; primitive++) {
		value = value * 3 + 1;
		if (primitive != 7 && primitive != 15) value = value * 3 + 1;
	}
	return value;
}

static void renderOrdered(id<MTLDevice> device, id<MTLCommandQueue> queue, id<MTLLibrary> library) {
	const NSUInteger width = 8, height = 8, count = width * height;
	id<MTLRenderPipelineState> state = pipeline(device, library, @"orderedVertex", @"ordered",
		MTLPixelFormatRGBA8Unorm, MTLPixelFormatInvalid);
	CHECK(state != nil);
	if (!state) return;
	id<MTLTexture> target = texture(device, MTLPixelFormatRGBA8Unorm, width, height, MTLTextureUsageRenderTarget);
	id<MTLTexture> image = texture(device, MTLPixelFormatR32Uint, width, height,
		MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite);
	id<MTLBuffer> values = [device newBufferWithLength: count * sizeof(uint32_t) options: MTLResourceStorageModeShared];
	id<MTLBuffer> fields = [device newBufferWithLength: count * 3 * sizeof(uint32_t) options: MTLResourceStorageModeShared];
	uint32_t zeros[count], pixels[count]; memset(zeros, 0, sizeof zeros);
	for (NSUInteger repeat = 0; repeat < 50; repeat++) {
		memset(values.contents, 0, count * sizeof(uint32_t));
		memset(fields.contents, 0, count * 3 * sizeof(uint32_t));
		[image replaceRegion: MTLRegionMake2D(0, 0, width, height) mipmapLevel: 0
			withBytes: zeros bytesPerRow: width * sizeof(uint32_t)];
		MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = target;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		id<MTLCommandBuffer> command = [queue commandBuffer];
		id<MTLRenderCommandEncoder> encoder = [command renderCommandEncoderWithDescriptor: pass];
		[encoder setRenderPipelineState: state];
		[encoder setFragmentTexture: image atIndex: 0];
		[encoder setFragmentBuffer: values offset: 0 atIndex: 0];
		[encoder setFragmentBuffer: fields offset: 0 atIndex: 1];
		[encoder drawPrimitives: MTLPrimitiveTypeTriangle vertexStart: 0 vertexCount: triangleCount * 3];
		[encoder endEncoding];
		[command commit];
		[command waitUntilCompleted];
		[image getBytes: pixels bytesPerRow: width * sizeof(uint32_t)
			fromRegion: MTLRegionMake2D(0, 0, width, height) mipmapLevel: 0];
		uint32_t expected = orderedExpected();
		for (NSUInteger i = 0; i < count; i++) {
			CHECK(pixels[i] == expected);
			CHECK(((uint32_t*)values.contents)[i] == expected);
			const uint32_t* members = (const uint32_t*)fields.contents + i * 3;
			for (uint32_t member = 0; member < 3; ++member) {
				CHECK(members[member] == (member + 1) * (triangleCount * 2 - 2));
			}
		}
	}
	[fields release]; [values release]; [image release]; [target release]; [state release];
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) return 77;
		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource: source options: nil error: &error];
		CHECK(library != nil);
		if (!library) { printf("%s\n", error.localizedDescription.UTF8String); return 1; }
		id<MTLFunction> bary = function(library, @"bary3", &error);
		if (!device.supportsShaderBarycentricCoordinates) {
			CHECK(bary == nil && [error.localizedDescription containsString: @"fragmentShaderBarycentric"]);
		} else {
			CHECK(bary != nil);
			id<MTLCommandQueue> queue = [device newCommandQueue];
			float listPositions[] = { -1,-1,0,1, 3,-1,0,1, -1,3,0,1 };
			float listColors[] = { 1,0,0, 0,1,0, 0,0,1 };
			renderBarycentric(device, queue, library, @"listVertex", @"bary3", MTLPrimitiveTypeTriangle,
				listPositions, listColors, 3, NO);
			renderBarycentric(device, queue, library, @"listVertex", @"bary2", MTLPrimitiveTypeTriangle,
				listPositions, listColors, 3, NO);
			renderBarycentric(device, queue, library, @"listVertex", @"baryNoPerspective", MTLPrimitiveTypeTriangle,
				listPositions, listColors, 3, NO);
			float stripPositions[] = { -1,-1,0,1, 1,-1,0,1, -1,1,0,1, 1,1,0,1 };
			float stripColors[] = { 1,0,0, 0,1,0, 0,0,1, 1,1,1 };
			renderBarycentric(device, queue, library, @"stripVertex", @"bary3", MTLPrimitiveTypeTriangleStrip,
				stripPositions, stripColors, 4, YES);
			[queue release];
		}
		[bary release];
		NSError* orderedError = nil;
		id<MTLFunction> ordered = function(library, @"ordered", &orderedError);
		NSError* fetchError = nil;
		id<MTLFunction> fetch = function(library, @"orderedFetch", &fetchError);
		if (!fetch) printf("orderedFetch: %s\n", fetchError.localizedDescription.UTF8String);
		CHECK(fetch != nil);
		[fetch release];
		if (!device.areRasterOrderGroupsSupported) {
			CHECK(ordered == nil &&
				([orderedError.localizedDescription containsString: @"fragmentShaderPixelInterlock"] ||
				 [orderedError.localizedDescription containsString: @"vulkanMemoryModel"] ||
				 [orderedError.localizedDescription containsString: @"fragmentStoresAndAtomics"]));
		} else {
			CHECK(ordered != nil);
			id<MTLCommandQueue> queue = [device newCommandQueue];
			renderOrdered(device, queue, library);
			[queue release];
		}
		[ordered release]; [library release];
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
