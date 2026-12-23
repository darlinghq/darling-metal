// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// Vertex buffer strides set on the encoder for layouts of stride MTLBufferLayoutStrideDynamic: with buffers, offsets,
// bytes, several buffers at once and an indirect command buffer. The behaviour is that of Apple's public
// documentation of MTLBufferLayoutStrideDynamic. Prints OK, or the failures, with exit status 0 for OK.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

// Instance 0 covers the left half of the target and instance 1 the right half, in the instance's color.
static NSString *const kSource =
	@"#include <metal_stdlib>\n"
	@"using namespace metal;\n"
	@"struct In { float2 position [[attribute(0)]]; float4 color [[attribute(1)]]; };\n"
	@"struct Out { float4 position [[position]]; float4 color; };\n"
	@"vertex Out vs(In in [[stage_in]], uint instance [[instance_id]]) {\n"
	@"  Out out; out.position = float4(in.position.x * 0.5 - 0.5 + float(instance), in.position.y, 0, 1); out.color = in.color; return out; }\n"
	@"fragment float4 fs(Out in [[stage_in]]) { return in.color; }\n";

enum { Width = 8, Height = 4 };

static id<MTLDevice> device;
static id<MTLCommandQueue> queue;
static id<MTLTexture> target;
static id<MTLRenderPipelineState> pipeline;

// one triangle covering the clip space, and the two instance colors
static const float kCorners[3][2] = { { -1, -1 }, { 3, -1 }, { -1, 3 } };
static const float kColors[2][4] = { { 1, 0, 0, 1 }, { 0, 1, 0, 1 } };

// `count` elements of `size` bytes, `stride` apart, the gaps filled with a value that covers nothing
static id<MTLBuffer> spaced(const float *elements, int count, size_t size, size_t stride, size_t lead)
{
	id<MTLBuffer> buffer = [device newBufferWithLength:lead + count * stride options:MTLResourceStorageModeShared];
	float *words = buffer.contents;
	for (size_t i = 0; i < buffer.length / sizeof(float); i++)
		words[i] = 100;
	for (int i = 0; i < count; i++)
		memcpy((char *)buffer.contents + lead + i * stride, (const char *)elements + i * size, size);
	return [buffer autorelease];
}

static void draw(void (^bind)(id<MTLRenderCommandEncoder>), const char *what)
{
	MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = target;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 1, 1);
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:pass];
	bind(encoder);
	[encoder endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	CHECK(commands.status == MTLCommandBufferStatusCompleted);

	uint8_t pixels[Height][Width][4];
	[target getBytes:pixels bytesPerRow:Width * 4 fromRegion:MTLRegionMake2D(0, 0, Width, Height) mipmapLevel:0];
	int bad = 0;
	for (int y = 0; y < Height; y++)
		for (int x = 0; x < Width; x++) {
			const uint8_t *p = pixels[y][x];
			BOOL left = x < Width / 2;
			bad += !(p[0] == (left ? 255 : 0) && p[1] == (left ? 0 : 255) && p[2] == 0);
		}
	if (bad) {
		printf("FAIL %s: %d wrong pixels, first pixel %u %u %u\n", what, bad, pixels[0][0][0], pixels[0][0][1], pixels[0][0][2]);
		failures++;
	}
}

static void drawBoth(id<MTLRenderCommandEncoder> encoder)
{
	[encoder setRenderPipelineState:pipeline];
	[encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3 instanceCount:2];
}

int main(void)
{
	@autoreleasepool {
		device = MTLCreateSystemDefaultDevice();
		if (!device) {
			printf("SKIP no device\n");
			return 0;
		}
		queue = [device newCommandQueue];

		NSError *error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource:kSource options:nil error:&error];
		CHECK(library != nil);
		MTLTextureDescriptor *textureDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:Width height:Height mipmapped:NO];
		textureDescriptor.usage = MTLTextureUsageRenderTarget;
		target = [device newTextureWithDescriptor:textureDescriptor];

		MTLVertexDescriptor *vertices = [MTLVertexDescriptor vertexDescriptor];
		vertices.attributes[0].format = MTLVertexFormatFloat2;
		vertices.attributes[0].bufferIndex = 0;
		vertices.attributes[1].format = MTLVertexFormatFloat4;
		vertices.attributes[1].bufferIndex = 1;
		vertices.layouts[0].stride = MTLBufferLayoutStrideDynamic;
		vertices.layouts[1].stride = MTLBufferLayoutStrideDynamic;
		vertices.layouts[1].stepFunction = MTLVertexStepFunctionPerInstance;

		MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor new] autorelease];
		descriptor.vertexFunction = [library newFunctionWithName:@"vs"];
		descriptor.fragmentFunction = [library newFunctionWithName:@"fs"];
		descriptor.vertexDescriptor = vertices;
		descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
		descriptor.supportIndirectCommandBuffers = YES;
		pipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];
		CHECK(pipeline != nil);

		const float *corners = &kCorners[0][0], *colors = &kColors[0][0];
		id<MTLBuffer> tight = spaced(corners, 3, 8, 8, 0), wide = spaced(corners, 3, 8, 24, 0);
		id<MTLBuffer> packed = spaced(colors, 2, 16, 16, 0), apart = spaced(colors, 2, 16, 48, 0);
		id<MTLBuffer> offset = spaced(corners, 3, 8, 32, 40);

		draw(^(id<MTLRenderCommandEncoder> e) {
			[e setVertexBuffer:tight offset:0 attributeStride:8 atIndex:0];
			[e setVertexBuffer:packed offset:0 attributeStride:16 atIndex:1];
			drawBoth(e);
		}, "tight strides");
		draw(^(id<MTLRenderCommandEncoder> e) {
			[e setVertexBuffer:wide offset:0 attributeStride:24 atIndex:0];
			[e setVertexBuffer:apart offset:0 attributeStride:48 atIndex:1];
			drawBoth(e);
		}, "wide strides");
		// the same buffer at the same offset with another stride is a new binding
		draw(^(id<MTLRenderCommandEncoder> e) {
			[e setVertexBuffer:wide offset:0 attributeStride:8 atIndex:0];
			[e setVertexBuffer:packed offset:0 attributeStride:16 atIndex:1];
			[e setVertexBuffer:wide offset:0 attributeStride:24 atIndex:0];
			drawBoth(e);
		}, "stride replaced");
		draw(^(id<MTLRenderCommandEncoder> e) {
			[e setVertexBuffer:offset offset:0 attributeStride:8 atIndex:0];
			[e setVertexBuffer:packed offset:0 attributeStride:16 atIndex:1];
			[e setVertexBufferOffset:40 attributeStride:32 atIndex:0];
			drawBoth(e);
		}, "offset with stride");
		// a later set without a stride keeps the stride
		draw(^(id<MTLRenderCommandEncoder> e) {
			[e setVertexBuffer:tight offset:0 attributeStride:24 atIndex:0];
			[e setVertexBuffer:wide offset:0 atIndex:0];
			[e setVertexBuffer:packed offset:0 attributeStride:16 atIndex:1];
			drawBoth(e);
		}, "stride kept");
		draw(^(id<MTLRenderCommandEncoder> e) {
			[e setVertexBytes:wide.contents length:wide.length attributeStride:24 atIndex:0];
			[e setVertexBytes:apart.contents length:apart.length attributeStride:48 atIndex:1];
			drawBoth(e);
		}, "bytes with stride");
		draw(^(id<MTLRenderCommandEncoder> e) {
			id<MTLBuffer> buffers[2] = { wide, apart };
			NSUInteger offsets[2] = { 0, 0 }, strides[2] = { 24, 48 };
			[e setVertexBuffers:buffers offsets:offsets attributeStrides:strides withRange:NSMakeRange(0, 2)];
			drawBoth(e);
		}, "several buffers with strides");

		MTLIndirectCommandBufferDescriptor *indirect = [[MTLIndirectCommandBufferDescriptor new] autorelease];
		indirect.commandTypes = MTLIndirectCommandTypeDraw;
		indirect.inheritPipelineState = YES;
		indirect.inheritBuffers = NO;
		indirect.supportDynamicAttributeStride = YES;
		indirect.maxVertexBufferBindCount = 2;
		id<MTLIndirectCommandBuffer> icb = [device newIndirectCommandBufferWithDescriptor:indirect maxCommandCount:1 options:0];
		CHECK(icb != nil);
		id<MTLIndirectRenderCommand> command = [icb indirectRenderCommandAtIndex:0];
		[command setVertexBuffer:wide offset:0 attributeStride:24 atIndex:0];
		[command setVertexBuffer:apart offset:0 attributeStride:48 atIndex:1];
		[command drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3 instanceCount:2 baseInstance:0];
		draw(^(id<MTLRenderCommandEncoder> e) {
			[e setRenderPipelineState:pipeline];
			[e executeCommandsInBuffer:icb withRange:NSMakeRange(0, 1)];
		}, "indirect command strides");

		if (!failures)
			printf("OK\n");
		return failures != 0;
	}
}
