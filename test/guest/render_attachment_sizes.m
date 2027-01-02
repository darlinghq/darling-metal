// SPDX-FileCopyrightText: 2027 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// CFLAGS: -fno-objc-arc -framework Foundation -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness

// A render pass whose attachments differ in size draws to the area that all of them cover, and renderTargetWidth and
// renderTargetHeight limit it further. Pixels of the larger attachment outside of it are not drawn.
// The size rule is Apple's documented one for renderTargetWidth; not run on a Mac. Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

enum { LARGE = 64, SMALL = 32, TARGET = 16 };

static int failures;
static id<MTLDevice> device;
static id<MTLCommandQueue> queue;
static id<MTLRenderPipelineState> pipelines[2];
static id<MTLDepthStencilState> depthState;

static NSString* const kSource =
	@"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"vertex float4 fill_vertex(uint id [[vertex_id]]) {\n"
	"	return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.5, 1.0);\n"
	"}\n"
	"fragment float4 fill_fragment() { return float4(0.0, 1.0, 0.0, 1.0); }\n";

static id<MTLTexture> texture(MTLPixelFormat format, NSUInteger size) {
	MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: format
		width: size height: size mipmapped: NO];
	BOOL depth = format == MTLPixelFormatDepth32Float;
	descriptor.usage = MTLTextureUsageRenderTarget | (depth ? 0 : MTLTextureUsageShaderRead);
	descriptor.storageMode = depth ? MTLStorageModePrivate : MTLStorageModeShared;
	return [[device newTextureWithDescriptor: descriptor] autorelease];
}

// Draws a triangle over everything and counts the green pixels inside and outside of the expected area.
static void run(const char* name, NSUInteger depthSize, NSUInteger target, MTLScissorRect scissor, NSUInteger expected) {
	id<MTLTexture> color = texture(MTLPixelFormatRGBA8Unorm, LARGE);
	static uint32_t pixels[LARGE * LARGE];
	for (int i = 0; i < LARGE * LARGE; i++)
		pixels[i] = 0xff0000ff;
	[color replaceRegion: MTLRegionMake2D(0, 0, LARGE, LARGE) mipmapLevel: 0 withBytes: pixels bytesPerRow: LARGE * 4];

	MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = color;
	pass.colorAttachments[0].loadAction = MTLLoadActionLoad;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	if (depthSize) {
		pass.depthAttachment.texture = texture(MTLPixelFormatDepth32Float, depthSize);
		pass.depthAttachment.loadAction = MTLLoadActionClear;
		pass.depthAttachment.clearDepth = 1.0;
		pass.depthAttachment.storeAction = MTLStoreActionDontCare;
	}
	pass.renderTargetWidth = target;
	pass.renderTargetHeight = target;

	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor: pass];
	[encoder setRenderPipelineState: pipelines[depthSize != 0]];
	if (depthSize)
		[encoder setDepthStencilState: depthState];
	// The viewport covers the larger attachment.
	[encoder setViewport: (MTLViewport) { 0, 0, LARGE, LARGE, 0, 1 }];
	if (scissor.width)
		[encoder setScissorRect: scissor];
	[encoder drawPrimitives: MTLPrimitiveTypeTriangle vertexStart: 0 vertexCount: 3];
	[encoder endEncoding];
	[commands commit];
	[commands waitUntilCompleted];

	[color getBytes: pixels bytesPerRow: LARGE * 4 fromRegion: MTLRegionMake2D(0, 0, LARGE, LARGE) mipmapLevel: 0];
	NSUInteger inside = 0, outside = 0;
	for (NSUInteger y = 0; y < LARGE; y++)
		for (NSUInteger x = 0; x < LARGE; x++)
			if (pixels[y * LARGE + x] == 0xff00ff00)
				(*(x < expected && y < expected ? &inside : &outside))++;
	BOOL ok = commands.status == MTLCommandBufferStatusCompleted && inside == expected * expected && outside == 0;
	printf("%s %s: %lu of %lu pixels drawn, %lu outside, status %lu\n", ok ? "ok" : "FAIL", name, (unsigned long) inside,
		(unsigned long) (expected * expected), (unsigned long) outside, (unsigned long) commands.status);
	failures += !ok;
}

int main(void) {
	@autoreleasepool {
		device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}
		queue = [device newCommandQueue];
		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource: kSource options: nil error: &error];
		if (library == nil) {
			printf("FAIL library: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		for (int depth = 0; depth < 2; depth++) {
			MTLRenderPipelineDescriptor* descriptor = [[[MTLRenderPipelineDescriptor alloc] init] autorelease];
			descriptor.vertexFunction = [[library newFunctionWithName: @"fill_vertex"] autorelease];
			descriptor.fragmentFunction = [[library newFunctionWithName: @"fill_fragment"] autorelease];
			descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
			if (depth)
				descriptor.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
			pipelines[depth] = [device newRenderPipelineStateWithDescriptor: descriptor error: &error];
			if (pipelines[depth] == nil) {
				printf("FAIL pipeline: %s\n", error.localizedDescription.UTF8String);
				return 1;
			}
		}
		MTLDepthStencilDescriptor* depth = [[[MTLDepthStencilDescriptor alloc] init] autorelease];
		depth.depthCompareFunction = MTLCompareFunctionLess;
		depth.depthWriteEnabled = YES;
		depthState = [device newDepthStencilStateWithDescriptor: depth];

		const MTLScissorRect none = { 0, 0, 0, 0 };
		run("one size", LARGE, 0, none, LARGE);
		run("smaller depth attachment", SMALL, 0, none, SMALL);
		run("render target size", 0, TARGET, none, TARGET);
		run("smaller depth attachment and render target size", SMALL, TARGET, none, TARGET);
		run("scissor rectangle inside", SMALL, 0, (MTLScissorRect) { 0, 0, TARGET, TARGET }, TARGET);
		// Not valid in Metal, and there is no documented result: here it is cut to the area.
		run("scissor rectangle beyond the area", SMALL, 0, (MTLScissorRect) { 0, 0, LARGE, LARGE }, SMALL);
		printf(failures ? "FAILED\n" : "PASS\n");
		return failures != 0;
	}
}
