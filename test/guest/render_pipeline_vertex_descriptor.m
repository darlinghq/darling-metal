// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { kSize = 16 };

static uint32_t pixels[kSize * kSize];

typedef struct {
	float pos[2];
	float color[4];
} TestVertex;

static void descriptorChecks(id<MTLFunction> vfn, id<MTLFunction> ffn) {
	MTLRenderPipelineDescriptor* pd = [[MTLRenderPipelineDescriptor alloc] init];
	CHECK(pd.vertexDescriptor != nil);
	CHECK(pd.maxVertexAmplificationCount == 1);

	pd.vertexDescriptor.layouts[30].stride = 24;
	pd.vertexDescriptor.layouts[30].stepFunction = MTLVertexStepFunctionPerVertex;
	pd.vertexDescriptor.layouts[30].stepRate = 1;
	pd.vertexDescriptor.attributes[0].format = MTLVertexFormatFloat2;
	pd.vertexDescriptor.attributes[0].offset = 0;
	pd.vertexDescriptor.attributes[0].bufferIndex = 30;
	CHECK(pd.vertexDescriptor.layouts[30].stride == 24);
	CHECK(pd.vertexDescriptor.layouts[30].stepFunction == MTLVertexStepFunctionPerVertex);
	CHECK(pd.vertexDescriptor.layouts[30].stepRate == 1);
	CHECK(pd.vertexDescriptor.attributes[0].format == MTLVertexFormatFloat2);
	CHECK(pd.vertexDescriptor.attributes[0].offset == 0);
	CHECK(pd.vertexDescriptor.attributes[0].bufferIndex == 30);

	MTLRenderPipelineDescriptor* copy = [pd copy];
	CHECK(copy != nil);
	CHECK(copy.vertexDescriptor != nil && copy.vertexDescriptor != pd.vertexDescriptor);
	CHECK(copy.vertexDescriptor.layouts[30].stride == 24);
	CHECK(copy.vertexDescriptor.attributes[0].format == MTLVertexFormatFloat2);
	pd.vertexDescriptor.layouts[30].stride = 48;
	CHECK(copy.vertexDescriptor.layouts[30].stride == 24);
	[copy release];

	pd.vertexDescriptor = nil;
	// QUIRK pinned here: these read as empty objects, never nil (observed on an Apple M2, macOS 27.3)
	CHECK(pd.vertexDescriptor != nil && pd.vertexDescriptor.layouts[30].stride == 0);
	pd.vertexLinkedFunctions = nil;
	CHECK(pd.vertexLinkedFunctions != nil);
	MTLRenderPipelineDescriptor* nilCopy = [pd copy];
	CHECK(nilCopy != nil && nilCopy.vertexDescriptor != nil && nilCopy.fragmentLinkedFunctions != nil);
	[nilCopy release];
	MTLComputePipelineDescriptor* compute = [[MTLComputePipelineDescriptor alloc] init];
	CHECK(compute.linkedFunctions != nil);
	compute.label = @"compute";
	compute.maxCallStackDepth = 7;
	compute.maxTotalThreadsPerThreadgroup = 128;
	compute.threadGroupSizeIsMultipleOfThreadExecutionWidth = YES;
	compute.supportIndirectCommandBuffers = YES;
	compute.buffers[3].mutability = MTLMutabilityImmutable;
	compute.stageInputDescriptor.layouts[4].stride = 32;
	MTLComputePipelineDescriptor* computeCopy = [compute copy];
	CHECK([computeCopy.label isEqualToString: @"compute"]);
	CHECK(computeCopy.maxCallStackDepth == 7 && computeCopy.maxTotalThreadsPerThreadgroup == 128);
	CHECK(computeCopy.threadGroupSizeIsMultipleOfThreadExecutionWidth && computeCopy.supportIndirectCommandBuffers);
	CHECK(computeCopy.buffers[3].mutability == MTLMutabilityImmutable);
	CHECK(computeCopy.stageInputDescriptor != compute.stageInputDescriptor);
	CHECK(computeCopy.stageInputDescriptor.layouts[4].stride == 32);
	compute.buffers[3].mutability = MTLMutabilityMutable;
	CHECK(computeCopy.buffers[3].mutability == MTLMutabilityImmutable);
	[computeCopy release];
	compute.linkedFunctions = nil;
	CHECK(compute.linkedFunctions != nil);
	[compute reset];
	CHECK(compute.linkedFunctions != nil);
	CHECK(compute.label == nil && compute.maxCallStackDepth == 1 && compute.maxTotalThreadsPerThreadgroup == 0);
	CHECK(!compute.threadGroupSizeIsMultipleOfThreadExecutionWidth && !compute.supportIndirectCommandBuffers);
	CHECK(compute.buffers[3].mutability == MTLMutabilityDefault);
	CHECK(compute.stageInputDescriptor.layouts[4].stride == 0);
	[compute release];

	// Use heap-allocated ObjC objects so tagged/immortal pointers cannot hide a missing nil reset in _doInit.
	NSMutableString* heapLabel = [[NSMutableString alloc] initWithFormat: @"render-pipeline-reset-heap-label-%d", 123456789];
	MTLLinkedFunctions* vlf = [[MTLLinkedFunctions alloc] init];
	MTLLinkedFunctions* flf = [[MTLLinkedFunctions alloc] init];
	NSObject* arch0 = [[NSObject alloc] init];
	NSObject* arch1 = [[NSObject alloc] init];
	NSArray* arch = [[NSArray alloc] initWithObjects: arch0, arch1, nil];
	[arch0 release];
	[arch1 release];

	pd.label = heapLabel;
	pd.vertexLinkedFunctions = vlf;
	pd.fragmentLinkedFunctions = flf;
	pd.binaryArchives = (id)arch;
	[heapLabel release];
	[vlf release];
	[flf release];
	[arch release];

	pd.maxVertexAmplificationCount = 2;
	pd.alphaToCoverageEnabled = YES;
	pd.alphaToOneEnabled = YES;
	pd.tessellationFactorScaleEnabled = YES;
	pd.supportIndirectCommandBuffers = YES;
	pd.supportAddingVertexBinaryFunctions = YES;
	pd.supportAddingFragmentBinaryFunctions = YES;
	pd.vertexDescriptor = nil;
	if (vfn != nil && ffn != nil) {
		pd.vertexFunction = vfn;
		pd.fragmentFunction = ffn;
	}

	[pd reset];
	CHECK(pd.vertexDescriptor != nil);
	CHECK(pd.label == nil);
	CHECK(pd.binaryArchives == nil);
	CHECK(pd.vertexLinkedFunctions != nil && pd.vertexLinkedFunctions.functions.count == 0);
	CHECK(pd.fragmentLinkedFunctions != nil && pd.fragmentLinkedFunctions.functions.count == 0);
	CHECK(pd.vertexFunction == nil);
	CHECK(pd.fragmentFunction == nil);
	CHECK(pd.maxVertexAmplificationCount == 1);
	CHECK(!pd.alphaToCoverageEnabled);
	CHECK(!pd.alphaToOneEnabled);
	CHECK(!pd.tessellationFactorScaleEnabled);
	CHECK(!pd.supportIndirectCommandBuffers);
	CHECK(!pd.supportAddingVertexBinaryFunctions);
	CHECK(!pd.supportAddingFragmentBinaryFunctions);
	[pd release];
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			descriptorChecks(nil, nil);
			printf(failures ? "FAILED: %d\n" : "OK (descriptors only, no Metal device)\n", failures);
			return failures != 0 ? 1 : 77;
		}

		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource:
			@"#include <metal_stdlib>\nusing namespace metal;\n"
			"struct VertexIn {\n"
			"	float2 pos [[attribute(0)]];\n"
			"	float4 color [[attribute(1)]];\n"
			"};\n"
			"struct VertexOut {\n"
			"	float4 position [[position]];\n"
			"	float4 color;\n"
			"};\n"
			"vertex VertexOut vertexMain(VertexIn in [[stage_in]]) {\n"
			"	VertexOut out;\n"
			"	out.position = float4(in.pos, 0.0, 1.0);\n"
			"	out.color = in.color;\n"
			"	return out;\n"
			"}\n"
			"fragment float4 fragmentMain(VertexOut in [[stage_in]]) {\n"
			"	return in.color;\n"
			"}\n" options: nil error: &error];
		CHECK(library != nil);
		if (library == nil) {
			descriptorChecks(nil, nil);
			printf("FAILED: %d\n", failures);
			[device release];
			return 1;
		}

		id<MTLFunction> vfn = [library newFunctionWithName: @"vertexMain"];
		id<MTLFunction> ffn = [library newFunctionWithName: @"fragmentMain"];
		CHECK(vfn != nil && ffn != nil);

		descriptorChecks(vfn, ffn);

		if (vfn != nil && ffn != nil) {
			MTLRenderPipelineDescriptor* pd = [[MTLRenderPipelineDescriptor alloc] init];
			pd.vertexFunction = vfn;
			pd.fragmentFunction = ffn;
			pd.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;

			for (NSUInteger i = 0; i <= 30; ++i) {
				pd.vertexDescriptor.layouts[i].stride = (i == 30) ? sizeof(TestVertex) : 0;
				pd.vertexDescriptor.layouts[i].stepFunction = MTLVertexStepFunctionPerVertex;
				pd.vertexDescriptor.layouts[i].stepRate = 1;
				if (i == 0) {
					pd.vertexDescriptor.attributes[i].format = MTLVertexFormatFloat2;
					pd.vertexDescriptor.attributes[i].offset = 0;
					pd.vertexDescriptor.attributes[i].bufferIndex = 30;
				} else if (i == 1) {
					pd.vertexDescriptor.attributes[i].format = MTLVertexFormatFloat4;
					pd.vertexDescriptor.attributes[i].offset = sizeof(float) * 2;
					pd.vertexDescriptor.attributes[i].bufferIndex = 30;
				} else {
					pd.vertexDescriptor.attributes[i].format = MTLVertexFormatInvalid;
				}
			}

			error = nil;
			id<MTLRenderPipelineState> pso = [device newRenderPipelineStateWithDescriptor: pd error: &error];
			[pd release];
			CHECK(pso != nil);

			if (pso != nil) {
				const TestVertex verts[3] = {
					{ { -1.0f, -1.0f }, { 0.0f, 1.0f, 0.0f, 1.0f } },
					{ {  3.0f, -1.0f }, { 0.0f, 1.0f, 0.0f, 1.0f } },
					{ { -1.0f,  3.0f }, { 0.0f, 1.0f, 0.0f, 1.0f } },
				};
				id<MTLBuffer> vbuf = [device newBufferWithBytes: verts length: sizeof(verts) options: MTLResourceStorageModeShared];
				MTLTextureDescriptor* td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm width: kSize height: kSize mipmapped: NO];
				td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
				td.storageMode = MTLStorageModeShared;
				id<MTLTexture> tex = [device newTextureWithDescriptor: td];
				id<MTLCommandQueue> queue = [device newCommandQueue];
				CHECK(vbuf != nil && tex != nil && queue != nil);

				if (vbuf != nil && tex != nil && queue != nil) {
					MTLRenderPassDescriptor* rp = [MTLRenderPassDescriptor renderPassDescriptor];
					rp.colorAttachments[0].texture = tex;
					rp.colorAttachments[0].loadAction = MTLLoadActionClear;
					rp.colorAttachments[0].storeAction = MTLStoreActionStore;
					rp.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 1.0, 1.0);

					id<MTLCommandBuffer> cb = [queue commandBuffer];
					id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor: rp];
					[enc setRenderPipelineState: pso];
					[enc setVertexBuffer: vbuf offset: 0 atIndex: 30];
					[enc drawPrimitives: MTLPrimitiveTypeTriangle vertexStart: 0 vertexCount: 3];
					[enc endEncoding];
					[cb commit];
					[cb waitUntilCompleted];

					memset(pixels, 0, sizeof(pixels));
					[tex getBytes: pixels bytesPerRow: kSize * 4 fromRegion: MTLRegionMake2D(0, 0, kSize, kSize) mipmapLevel: 0];
					int badPixels = 0;
					for (int i = 0; i < kSize * kSize; ++i) {
						if (pixels[i] != 0xFF00FF00u) {
							badPixels++;
						}
					}
					CHECK(badPixels == 0);
				}

				[queue release];
				[tex release];
				[vbuf release];
				[pso release];
			}
		}

		[vfn release];
		[ffn release];
		[library release];
		[device release];
	}

	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
