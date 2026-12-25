// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// MTLIndirectCommandBuffer encoded by the CPU: compute and render commands, inherited and per-command pipelines and
// buffers, reset, blit copy and reset, and the programming errors. The behaviour is that of Apple's public
// documentation of MTLIndirectCommandBuffer. Prints OK, or the failures, with exit status 0 for OK.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define RAISES(...) do { BOOL raised = NO; @try { __VA_ARGS__; } @catch (NSException *e) { raised = [e.name isEqualToString:NSInvalidArgumentException]; } CHECK(raised); } while (0)

static NSString *const kSource =
	@"#include <metal_stdlib>\n"
	@"using namespace metal;\n"
	@"kernel void fill(device uint *out [[buffer(0)]], constant uint &value [[buffer(1)]], uint i [[thread_position_in_grid]]) { out[i] = value; }\n"
	@"struct Vertex { float4 position [[position]]; };\n"
	@"vertex Vertex vs(uint vid [[vertex_id]], constant float2 *positions [[buffer(0)]]) { Vertex v; v.position = float4(positions[vid], 0, 1); return v; }\n"
	@"fragment float4 fs(constant float4 &color [[buffer(0)]]) { return color; }\n";

static id<MTLDevice> device;
static id<MTLCommandQueue> queue;

static void finish(id<MTLCommandBuffer> commands)
{
	[commands commit];
	[commands waitUntilCompleted];
	CHECK(commands.status == MTLCommandBufferStatusCompleted);
}

static id<MTLBuffer> makeUint(uint32_t value)
{
	return [device newBufferWithBytes:&value length:sizeof(value) options:MTLResourceStorageModeShared];
}

static void compute(id<MTLLibrary> library)
{
	NSError *error = nil;
	id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:[library newFunctionWithName:@"fill"] error:&error];
	CHECK(pipeline != nil);

	MTLIndirectCommandBufferDescriptor *descriptor = [[MTLIndirectCommandBufferDescriptor new] autorelease];
	descriptor.commandTypes = MTLIndirectCommandTypeConcurrentDispatch | MTLIndirectCommandTypeConcurrentDispatchThreads;
	descriptor.inheritPipelineState = NO;
	descriptor.inheritBuffers = NO;
	descriptor.maxKernelBufferBindCount = 2;
	id<MTLIndirectCommandBuffer> icb = [device newIndirectCommandBufferWithDescriptor:descriptor maxCommandCount:4 options:0];
	CHECK(icb != nil && icb.size == 4);

	id<MTLBuffer> out[3];
	for (int i = 0; i < 3; i++) {
		out[i] = [device newBufferWithLength:64 options:MTLResourceStorageModeShared];
		memset(out[i].contents, 0, 64);
	}
	id<MTLBuffer> seven = makeUint(7), nine = makeUint(9);

	id<MTLIndirectComputeCommand> first = [icb indirectComputeCommandAtIndex:0];
	[first setComputePipelineState:pipeline];
	[first setKernelBuffer:out[0] offset:0 atIndex:0];
	[first setKernelBuffer:seven offset:0 atIndex:1];
	[first concurrentDispatchThreadgroups:MTLSizeMake(4, 1, 1) threadsPerThreadgroup:MTLSizeMake(4, 1, 1)];
	// command 1 stays empty
	id<MTLIndirectComputeCommand> third = [icb indirectComputeCommandAtIndex:2];
	[third setComputePipelineState:pipeline];
	[third setKernelBuffer:out[1] offset:0 atIndex:0];
	[third setKernelBuffer:nine offset:0 atIndex:1];
	[third setBarrier];
	[third concurrentDispatchThreads:MTLSizeMake(8, 1, 1) threadsPerThreadgroup:MTLSizeMake(4, 1, 1)];

	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
	[encoder useResource:out[0] usage:MTLResourceUsageWrite];
	[encoder executeCommandsInBuffer:icb withRange:NSMakeRange(0, 3)];
	[encoder endEncoding];
	finish(commands);
	const uint32_t *a = out[0].contents, *b = out[1].contents;
	CHECK(a[0] == 7 && a[15] == 7 && b[0] == 9 && b[7] == 9 && b[8] == 0);

	// a copy of the commands into another buffer, then a reset of the source: the copy still runs
	id<MTLIndirectCommandBuffer> other = [device newIndirectCommandBufferWithDescriptor:descriptor maxCommandCount:4 options:0];
	commands = [queue commandBuffer];
	id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
	[blit copyIndirectCommandBuffer:icb sourceRange:NSMakeRange(0, 3) destination:other destinationIndex:1];
	[blit optimizeIndirectCommandBuffer:other withRange:NSMakeRange(0, 4)];
	[blit resetCommandsInBuffer:icb withRange:NSMakeRange(0, 4)];
	[blit endEncoding];
	memset(out[0].contents, 0, 64);
	memset(out[1].contents, 0, 64);
	encoder = [commands computeCommandEncoder];
	[encoder executeCommandsInBuffer:icb withRange:NSMakeRange(0, 4)];
	[encoder endEncoding];
	finish(commands);
	CHECK(a[0] == 0 && b[0] == 0);
	commands = [queue commandBuffer];
	encoder = [commands computeCommandEncoder];
	[encoder executeCommandsInBuffer:other withRange:NSMakeRange(0, 4)];
	[encoder endEncoding];
	finish(commands);
	CHECK(a[15] == 7 && b[7] == 9);

	// inherited pipeline and buffers: the encoder's are used
	descriptor.inheritPipelineState = YES;
	descriptor.inheritBuffers = YES;
	id<MTLIndirectCommandBuffer> inherited = [device newIndirectCommandBufferWithDescriptor:descriptor maxCommandCount:1 options:0];
	id<MTLIndirectComputeCommand> command = [inherited indirectComputeCommandAtIndex:0];
	RAISES([command setComputePipelineState:pipeline]);
	RAISES([command setKernelBuffer:out[2] offset:0 atIndex:0]);
	[command concurrentDispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(4, 1, 1)];
	commands = [queue commandBuffer];
	encoder = [commands computeCommandEncoder];
	[encoder setComputePipelineState:pipeline];
	[encoder setBuffer:out[2] offset:0 atIndex:0];
	[encoder setBuffer:seven offset:0 atIndex:1];
	[encoder executeCommandsInBuffer:inherited withRange:NSMakeRange(0, 1)];
	[encoder endEncoding];
	finish(commands);
	const uint32_t *c = out[2].contents;
	CHECK(c[3] == 7 && c[4] == 0);

	RAISES([inherited indirectComputeCommandAtIndex:1]);
	RAISES([inherited indirectRenderCommandAtIndex:0]);
	RAISES([inherited resetWithRange:NSMakeRange(0, 2)]);
	RAISES([icb resetWithRange:NSMakeRange(5, 0)]);

	// render and compute commands do not mix, and patch draws are not provided
	descriptor.commandTypes = MTLIndirectCommandTypeDraw | MTLIndirectCommandTypeConcurrentDispatch;
	CHECK([device newIndirectCommandBufferWithDescriptor:descriptor maxCommandCount:1 options:0] == nil);
	descriptor.commandTypes = MTLIndirectCommandTypeDrawPatches;
	CHECK([device newIndirectCommandBufferWithDescriptor:descriptor maxCommandCount:1 options:0] == nil);
}

static void render(id<MTLLibrary> library)
{
	MTLRenderPipelineDescriptor *pipelineDescriptor = [[MTLRenderPipelineDescriptor new] autorelease];
	pipelineDescriptor.vertexFunction = [library newFunctionWithName:@"vs"];
	pipelineDescriptor.fragmentFunction = [library newFunctionWithName:@"fs"];
	pipelineDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
	NSError *error = nil;
	id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor:pipelineDescriptor error:&error];
	CHECK(pipeline != nil);

	MTLTextureDescriptor *textureDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:8 height:4 mipmapped:NO];
	textureDescriptor.usage = MTLTextureUsageRenderTarget;
	textureDescriptor.storageMode = MTLStorageModeShared;
	id<MTLTexture> target = [device newTextureWithDescriptor:textureDescriptor];

	// two triangles that cover the left half, and four corners of the right half drawn indexed
	const float left[] = {-1, -1, 0, -1, -1, 1, -1, 1, 0, -1, 0, 1};
	const float right[] = {0, -1, 1, -1, 0, 1, 1, 1};
	const uint16_t indices[] = {0, 1, 2, 2, 1, 3};
	const float red[] = {1, 0, 0, 1}, green[] = {0, 1, 0, 1};
	id<MTLBuffer> leftBuffer = [device newBufferWithBytes:left length:sizeof(left) options:MTLResourceStorageModeShared];
	id<MTLBuffer> rightBuffer = [device newBufferWithBytes:right length:sizeof(right) options:MTLResourceStorageModeShared];
	id<MTLBuffer> indexBuffer = [device newBufferWithBytes:indices length:sizeof(indices) options:MTLResourceStorageModeShared];
	id<MTLBuffer> redBuffer = [device newBufferWithBytes:red length:sizeof(red) options:MTLResourceStorageModeShared];
	id<MTLBuffer> greenBuffer = [device newBufferWithBytes:green length:sizeof(green) options:MTLResourceStorageModeShared];

	MTLIndirectCommandBufferDescriptor *descriptor = [[MTLIndirectCommandBufferDescriptor new] autorelease];
	descriptor.commandTypes = MTLIndirectCommandTypeDraw | MTLIndirectCommandTypeDrawIndexed;
	descriptor.maxVertexBufferBindCount = 1;
	descriptor.maxFragmentBufferBindCount = 1;
	id<MTLIndirectCommandBuffer> icb = [device newIndirectCommandBufferWithDescriptor:descriptor maxCommandCount:2 options:0];
	CHECK(icb != nil);

	id<MTLIndirectRenderCommand> first = [icb indirectRenderCommandAtIndex:0];
	[first setRenderPipelineState:pipeline];
	[first setVertexBuffer:leftBuffer offset:0 atIndex:0];
	[first setFragmentBuffer:redBuffer offset:0 atIndex:0];
	[first drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6 instanceCount:1 baseInstance:0];
	id<MTLIndirectRenderCommand> second = [icb indirectRenderCommandAtIndex:1];
	[second setRenderPipelineState:pipeline];
	[second setVertexBuffer:rightBuffer offset:0 atIndex:0];
	[second setFragmentBuffer:greenBuffer offset:0 atIndex:0];
	[second drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:6 indexType:MTLIndexTypeUInt16 indexBuffer:indexBuffer
	            indexBufferOffset:0 instanceCount:1 baseVertex:0 baseInstance:0];

	for (int count = 2; count >= 1; count--) {
		MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.colorAttachments[0].texture = target;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 1, 1);
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:pass];
		[encoder executeCommandsInBuffer:icb withRange:NSMakeRange(2 - count, count)];
		[encoder endEncoding];
		finish(commands);

		uint8_t pixels[4][8][4];
		[target getBytes:pixels bytesPerRow:8 * 4 fromRegion:MTLRegionMake2D(0, 0, 8, 4) mipmapLevel:0];
		const uint8_t *l = pixels[2][1], *r = pixels[2][6];
		if (count == 2)
			CHECK(l[0] == 255 && l[1] == 0 && l[2] == 0 && r[0] == 0 && r[1] == 255 && r[2] == 0);
		else
			CHECK(l[2] == 255 && l[0] == 0 && r[1] == 255 && r[2] == 0);
	}

	// the range read from a buffer: the second command only, taken at an offset
	const MTLIndirectCommandBufferExecutionRange ranges[] = {{0, 2}, {1, 1}};
	id<MTLBuffer> rangeBuffer = [device newBufferWithBytes:ranges length:sizeof(ranges) options:MTLResourceStorageModeShared];
	MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = target;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 1, 1);
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:pass];
	RAISES([encoder executeCommandsInBuffer:icb indirectBuffer:nil indirectBufferOffset:0]);
	RAISES([encoder executeCommandsInBuffer:icb indirectBuffer:rangeBuffer indirectBufferOffset:2]);
	RAISES([encoder executeCommandsInBuffer:icb indirectBuffer:rangeBuffer indirectBufferOffset:12]);
	[encoder executeCommandsInBuffer:icb indirectBuffer:rangeBuffer indirectBufferOffset:sizeof(ranges[0])];
	[encoder endEncoding];
	finish(commands);
	uint8_t pixels[4][8][4];
	[target getBytes:pixels bytesPerRow:8 * 4 fromRegion:MTLRegionMake2D(0, 0, 8, 4) mipmapLevel:0];
	CHECK(pixels[2][1][2] == 255 && pixels[2][1][0] == 0 && pixels[2][6][1] == 255 && pixels[2][6][2] == 0);
}

int main(void)
{
	@autoreleasepool {
		device = MTLCreateSystemDefaultDevice();
		queue = [device newCommandQueue];
		NSError *error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource:kSource options:nil error:&error];
		if (!library) {
			printf("FAIL: no library: %s\n", error.description.UTF8String);
			return 1;
		}
		compute(library);
		render(library);
	}

	if (!failures)
		printf("OK\n");
	return failures != 0;
}
