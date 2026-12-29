// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// Exercises a tile dispatch and its pipeline creation errors. Exits 77 without Metal.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSString* const source =
	@"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"struct VOut { float4 position [[position]]; };\n"
	"vertex VOut vertexMain(uint id [[vertex_id]]) { float2 p=float2((id<<1)&2,id&2); return {float4(p*2-1,0,1)}; }\n"
	"fragment half4 fragmentMain(VOut in [[stage_in]]) { return half4(0.25h,0.5h,0.75h,1); }\n"
	"struct Color { half4 value [[color(0)]]; };\n"
	"kernel void invertTile(imageblock<Color,imageblock_layout_implicit> b, ushort2 p [[thread_position_in_threadgroup]]) { Color v=b.read(p); v.value.rgb=1-v.value.rgb; b.write(v,p); }\n"
	"struct IntegerColor { uint4 value [[color(0)]]; };\n"
	"kernel void integerTile(imageblock<IntegerColor,imageblock_layout_implicit> b, ushort2 p [[thread_position_in_threadgroup]]) { IntegerColor v=b.read(p); b.write(v,p); }\n"
	"struct MissingColor { half4 value [[color(1)]]; };\n"
	"kernel void missingTile(imageblock<MissingColor,imageblock_layout_implicit> b, ushort2 p [[thread_position_in_threadgroup]]) { MissingColor v=b.read(p); b.write(v,p); }\n"
	"struct Explicit { float value [[raster_order_group(0)]]; };\n"
	"fragment half4 orderedFragment(VOut in [[stage_in]], Explicit value [[imageblock_data]]) { return half4(value.value); }\n";

static id<MTLRenderPipelineState> tilePipeline(id<MTLDevice> device, id<MTLFunction> function,
	MTLPixelFormat format, NSError** error) {
	MTLTileRenderPipelineDescriptor* descriptor = [MTLTileRenderPipelineDescriptor new];
	descriptor.tileFunction = function;
	descriptor.colorAttachments[0].pixelFormat = format;
	descriptor.threadgroupSizeMatchesTileSize = YES;
	id<MTLRenderPipelineState> result = [device newRenderPipelineStateWithTileDescriptor: descriptor
		options: MTLPipelineOptionBindingInfo reflection: nil error: error];
	[descriptor release];
	return result;
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) return 77;
		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource: source options: nil error: &error];
		CHECK(library != nil);
		if (library == nil) {
			printf("library: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}

		MTLTileRenderPipelineDescriptor* empty = [MTLTileRenderPipelineDescriptor new];
		CHECK([device newRenderPipelineStateWithTileDescriptor: empty options: 0 reflection: nil error: &error] == nil);
		CHECK([error.localizedDescription containsString: @"tile function"]);
		empty.tileFunction = [library newFunctionWithName: @"vertexMain"];
		CHECK([device newRenderPipelineStateWithTileDescriptor: empty options: 0 reflection: nil error: &error] == nil);
		CHECK([error.localizedDescription containsString: @"not an implicit-imageblock kernel"]);
		[empty release];

		CHECK(tilePipeline(device, [library newFunctionWithName: @"integerTile"], MTLPixelFormatRGBA8Unorm, &error) == nil);
		CHECK([error.localizedDescription containsString: @"does not fit"]);
		CHECK(tilePipeline(device, [library newFunctionWithName: @"missingTile"], MTLPixelFormatRGBA8Unorm, &error) == nil);
		CHECK([error.localizedDescription containsString: @"not present"]);
		CHECK(tilePipeline(device, [library newFunctionWithName: @"orderedFragment"], MTLPixelFormatRGBA8Unorm, &error) == nil);
		CHECK([error.localizedDescription containsString: @"ordered fragment imageblock access"]);

		id<MTLRenderPipelineState> tile = tilePipeline(device, [library newFunctionWithName: @"invertTile"], MTLPixelFormatRGBA8Unorm, &error);
		CHECK(tile != nil);
		CHECK(tile.imageblockSampleLength == 8);
		CHECK([tile imageblockMemoryLengthForDimensions: MTLSizeMake(4, 4, 1)] == 128);

		MTLRenderPipelineDescriptor* drawDescriptor = [MTLRenderPipelineDescriptor new];
		drawDescriptor.vertexFunction = [library newFunctionWithName: @"vertexMain"];
		drawDescriptor.fragmentFunction = [library newFunctionWithName: @"fragmentMain"];
		drawDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
		id<MTLRenderPipelineState> draw = [device newRenderPipelineStateWithDescriptor: drawDescriptor error: &error];
		CHECK(draw != nil);
		drawDescriptor.fragmentFunction = [library newFunctionWithName: @"orderedFragment"];
		CHECK([device newRenderPipelineStateWithDescriptor: drawDescriptor error: &error] == nil);
		CHECK([error.localizedDescription containsString: @"ordered fragment imageblock access"]);

		MTLTextureDescriptor* textureDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
			width: 8 height: 8 mipmapped: NO];
		textureDescriptor.storageMode = MTLStorageModeShared;
		textureDescriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
		id<MTLTexture> texture = [device newTextureWithDescriptor: textureDescriptor];
		CHECK(texture != nil);
		MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = texture;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		pass.tileWidth = 4;
		pass.tileHeight = 4;

		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor: pass];
		CHECK(encoder.tileWidth == 4 && encoder.tileHeight == 4);
		[encoder setRenderPipelineState: draw];
		[encoder drawPrimitives: MTLPrimitiveTypeTriangle vertexStart: 0 vertexCount: 3];
		[encoder setRenderPipelineState: tile];
		[encoder dispatchThreadsPerTile: MTLSizeMake(4, 4, 1)];
		[encoder endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		CHECK(commands.error == nil);
		uint8_t pixel[4] = {};
		[texture getBytes: pixel bytesPerRow: 4 fromRegion: MTLRegionMake2D(3, 3, 1, 1) mipmapLevel: 0];
		// 0.5 lies halfway between two values of an 8-bit normalized channel, and either is a correct conversion
		CHECK(pixel[0] == 191 && (pixel[1] == 127 || pixel[1] == 128) && pixel[2] == 64 && pixel[3] == 255);

		[drawDescriptor release];
		[tile release];
		[draw release];
		[texture release];
		[queue release];
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
