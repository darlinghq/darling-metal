// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <string.h>

static int failures;

static void expect(BOOL condition, const char* message)
{
	printf("%s: %s\n", condition ? "PASS" : "FAIL", message);
	if (!condition) failures++;
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) return 77;
		BOOL reportsMeshShaders = [device supportsFamily: MTLGPUFamilyMac2];
		NSString* source = [NSString stringWithUTF8String: __FILE__];
		NSString* path = [[source stringByDeletingLastPathComponent] stringByAppendingPathComponent: @"mesh.metallib"];
		NSData* bytes = [NSData dataWithContentsOfFile: path];
		expect(bytes != nil, "the mesh fixture is available");
		if (bytes == nil) return 1;
		dispatch_data_t data = dispatch_data_create(bytes.bytes, bytes.length, nil, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithData: data error: &error];
		expect(library != nil, "the mesh library loads");
		if (library == nil) {
			NSLog(@"%@", error);
			return 1;
		}

		MTLMeshRenderPipelineDescriptor* descriptor = [MTLMeshRenderPipelineDescriptor new];
		descriptor.label = @"guest mesh points";
		descriptor.meshFunction = [library newFunctionWithName: @"meshPoints"];
		descriptor.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
		descriptor.requiredThreadsPerMeshThreadgroup = MTLSizeMake(4, 1, 1);
		MTLAutoreleasedRenderPipelineReflection reflection = nil;
		id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithMeshDescriptor: descriptor
			options: MTLPipelineOptionArgumentInfo reflection: &reflection error: &error];
		if (!reportsMeshShaders) {
			expect(pipeline == nil && [error.localizedDescription containsString: @"VK_EXT_mesh_shader"],
				"an unsupported device refuses a mesh pipeline and names VK_EXT_mesh_shader");
			expect(descriptor.meshFunction == nil, "an unsupported device refuses a mesh function");
			MTLFunctionDescriptor* functionDescriptor = [MTLFunctionDescriptor new];
			functionDescriptor.name = @"meshPoints";
			id<MTLFunction> function = [library newFunctionWithDescriptor: functionDescriptor error: &error];
			expect(function == nil && [error.localizedDescription containsString: @"VK_EXT_mesh_shader"],
				"an unsupported device names VK_EXT_mesh_shader when creating a function");
			return failures ? 1 : 0;
		}
		expect(pipeline != nil, "the mesh pipeline is created");
		if (pipeline == nil) return 1;
		expect(reportsMeshShaders, "a device that creates mesh pipelines announces the mesh-shader family");
		expect(reflection.meshBindings != nil && reflection.objectBindings != nil,
			"mesh reflection has object and mesh binding arrays");
		expect(pipeline.maxTotalThreadsPerMeshThreadgroup >= 4 && pipeline.meshThreadExecutionWidth > 0,
			"the pipeline reports mesh execution limits");
		MTLMeshRenderPipelineDescriptor* invalid = [descriptor copy];
		invalid.requiredThreadsPerMeshThreadgroup = MTLSizeMake(NSUIntegerMax, 1, 1);
		error = nil;
		id<MTLRenderPipelineState> invalidState = [device newRenderPipelineStateWithMeshDescriptor: invalid
			options: MTLPipelineOptionNone reflection: nil error: &error];
		expect(invalidState == nil && error != nil &&
			[error.localizedDescription containsString: @"maxMeshWorkGroup"],
			"a mesh pipeline creation exception becomes nil and a named NSError");

		enum { side = 32 };
		MTLTextureDescriptor* textureDescriptor = [MTLTextureDescriptor
			texture2DDescriptorWithPixelFormat: MTLPixelFormatDepth32Float width: side height: side mipmapped: NO];
		textureDescriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
		textureDescriptor.storageMode = MTLStorageModeShared;
		id<MTLTexture> depth = [device newTextureWithDescriptor: textureDescriptor];
		MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
		pass.depthAttachment.texture = depth;
		pass.depthAttachment.loadAction = MTLLoadActionClear;
		pass.depthAttachment.storeAction = MTLStoreActionStore;
		pass.depthAttachment.clearDepth = 1.0;
		MTLDepthStencilDescriptor* depthDescriptor = [MTLDepthStencilDescriptor new];
		depthDescriptor.depthCompareFunction = MTLCompareFunctionAlways;
		depthDescriptor.depthWriteEnabled = YES;
		id<MTLDepthStencilState> depthState = [device newDepthStencilStateWithDescriptor: depthDescriptor];
		id<MTLCommandBuffer> commands = [[device newCommandQueue] commandBuffer];
		id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor: pass];
		[encoder setRenderPipelineState: pipeline];
		[encoder setDepthStencilState: depthState];
		[encoder drawMeshThreadgroups: MTLSizeMake(1, 1, 1)
			threadsPerObjectThreadgroup: MTLSizeMake(1, 1, 1)
			threadsPerMeshThreadgroup: MTLSizeMake(4, 1, 1)];
		[encoder endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		float pixels[side * side];
		[depth getBytes: pixels bytesPerRow: side * sizeof(float)
			fromRegion: MTLRegionMake2D(0, 0, side, side) mipmapLevel: 0];
		NSUInteger changed = 0;
		for (NSUInteger i = 0; i < side * side; i++) changed += pixels[i] < 1.0f;
		expect(commands.status == MTLCommandBufferStatusCompleted && changed > 0,
			"the Metal mesh draw reaches the depth attachment");

		NSString* meshSource = @"#include <metal_stdlib>\n"
			"using namespace metal;\n"
			"struct V { float4 pos [[position]]; };\n"
			"using M = mesh<V, void, 4, 4, topology::point>;\n"
			"[[mesh]] void meshPoints(M m, uint id [[thread_index_in_threadgroup]]) {\n"
			" if (id < 4) { m.set_vertex(id, { float4(id / 4.0 - 0.5, 0, 0, 1) }); m.set_index(id, id); }\n"
			" if (id == 0) m.set_primitive_count(4);\n"
			"}\n";
		error = nil;
		id<MTLLibrary> sourceLibrary = [device newLibraryWithSource: meshSource options: nil error: &error];
		expect(sourceLibrary != nil, "a source library accepts a mesh entry point");
		if (sourceLibrary != nil) {
			MTLMeshRenderPipelineDescriptor* sourceDescriptor = [MTLMeshRenderPipelineDescriptor new];
			sourceDescriptor.meshFunction = [sourceLibrary newFunctionWithName: @"meshPoints"];
			sourceDescriptor.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
			sourceDescriptor.requiredThreadsPerMeshThreadgroup = MTLSizeMake(4, 1, 1);
			id<MTLRenderPipelineState> sourcePipeline = [device newRenderPipelineStateWithMeshDescriptor: sourceDescriptor
				options: MTLPipelineOptionNone reflection: nil error: &error];
			expect(sourcePipeline != nil, "a source mesh pipeline is created");
			id<MTLTexture> sourceDepth = [device newTextureWithDescriptor: textureDescriptor];
			MTLRenderPassDescriptor* sourcePass = [MTLRenderPassDescriptor renderPassDescriptor];
			sourcePass.depthAttachment.texture = sourceDepth;
			sourcePass.depthAttachment.loadAction = MTLLoadActionClear;
			sourcePass.depthAttachment.storeAction = MTLStoreActionStore;
			sourcePass.depthAttachment.clearDepth = 1.0;
			id<MTLCommandBuffer> sourceCommands = [[device newCommandQueue] commandBuffer];
			id<MTLRenderCommandEncoder> sourceEncoder = [sourceCommands renderCommandEncoderWithDescriptor: sourcePass];
			[sourceEncoder setRenderPipelineState: sourcePipeline];
			[sourceEncoder setDepthStencilState: depthState];
			[sourceEncoder drawMeshThreadgroups: MTLSizeMake(1, 1, 1)
				threadsPerObjectThreadgroup: MTLSizeMake(1, 1, 1)
				threadsPerMeshThreadgroup: MTLSizeMake(4, 1, 1)];
			[sourceEncoder endEncoding];
			[sourceCommands commit];
			[sourceCommands waitUntilCompleted];
			float sourcePixels[side * side];
			[sourceDepth getBytes: sourcePixels bytesPerRow: side * sizeof(float)
				fromRegion: MTLRegionMake2D(0, 0, side, side) mipmapLevel: 0];
			expect(sourceCommands.status == MTLCommandBufferStatusCompleted &&
				memcmp(sourcePixels, pixels, sizeof(pixels)) == 0,
				"source and metallib mesh pipelines produce the same image byte for byte");
		}

		BOOL caught = NO;
		id<MTLCommandBuffer> wrongCommands = [[device newCommandQueue] commandBuffer];
		id<MTLRenderCommandEncoder> wrongEncoder = [wrongCommands renderCommandEncoderWithDescriptor: pass];
		[wrongEncoder setRenderPipelineState: pipeline];
		@try {
			[wrongEncoder drawMeshThreads: MTLSizeMake(3, 1, 1)
				threadsPerObjectThreadgroup: MTLSizeMake(1, 1, 1)
				threadsPerMeshThreadgroup: MTLSizeMake(2, 1, 1)];
		} @catch (NSException* exception) {
			caught = [exception.name isEqualToString: NSInvalidArgumentException]
				&& [exception.reason containsString: @"Partial mesh threadgroups"];
		}
		[wrongEncoder endEncoding];
		expect(caught, "a mesh draw exception becomes NSInvalidArgumentException with Indium's reason");
	}
	return failures != 0;
}
