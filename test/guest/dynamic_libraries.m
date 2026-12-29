// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// Loads two dynamic-library fixtures beside this executable, links compute and render pipelines, reads their
// results back, and checks that a serialized dynamic library can be loaded again.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSURL* fixtureURL(NSString* name) {
	NSString* executable = NSProcessInfo.processInfo.arguments.firstObject;
	return [NSURL fileURLWithPath: [executable.stringByDeletingLastPathComponent stringByAppendingPathComponent: name]];
}

static void runCompute(id<MTLDevice> device, id<MTLLibrary> mainLibrary) {
	NSError* error = nil;
	id<MTLFunction> function = [mainLibrary newFunctionWithName: @"useLib"];
	id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction: function error: &error];
	CHECK(pipeline != nil && error == nil);
	if (pipeline == nil) return;

	float vectors[4] = { 1, 2, 3, 4 };
	uint32_t integer = 0;
	id<MTLBuffer> vectorBuffer = [device newBufferWithBytes: vectors length: sizeof(vectors) options: MTLResourceStorageModeShared];
	id<MTLBuffer> integerBuffer = [device newBufferWithBytes: &integer length: sizeof(integer) options: MTLResourceStorageModeShared];
	MTLTextureDescriptor* textureDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA32Float
		width: 1 height: 1 mipmapped: NO];
	textureDescriptor.usage = MTLTextureUsageShaderRead;
	id<MTLTexture> texture = [device newTextureWithDescriptor: textureDescriptor];
	float texel[4] = { 10, 20, 30, 40 };
	[texture replaceRegion: MTLRegionMake2D(0, 0, 1, 1) mipmapLevel: 0 withBytes: texel bytesPerRow: sizeof(texel)];
	MTLSamplerDescriptor* samplerDescriptor = [[MTLSamplerDescriptor new] autorelease];
	id<MTLSamplerState> sampler = [device newSamplerStateWithDescriptor: samplerDescriptor];

	id<MTLCommandQueue> queue = [device newCommandQueue];
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
	[encoder setComputePipelineState: pipeline];
	[encoder setBuffer: vectorBuffer offset: 0 atIndex: 0];
	[encoder setBuffer: integerBuffer offset: 0 atIndex: 1];
	[encoder setTexture: texture atIndex: 0];
	[encoder setSamplerState: sampler atIndex: 0];
	[encoder dispatchThreads: MTLSizeMake(1, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
	[encoder endEncoding];
	[commands commit];
	[commands waitUntilCompleted];

	memcpy(vectors, vectorBuffer.contents, sizeof(vectors));
	memcpy(&integer, integerBuffer.contents, sizeof(integer));
	CHECK(vectors[0] == 12 && vectors[1] == 24 && vectors[2] == 36 && vectors[3] == 48);
	CHECK(integer == 7);
	[sampler release];
	[texture release];
	[integerBuffer release];
	[vectorBuffer release];
	[pipeline release];
	[function release];
	[queue release];
}

static void runRender(id<MTLDevice> device, id<MTLLibrary> mainLibrary) {
	NSError* error = nil;
	MTLRenderPipelineDescriptor* descriptor = [[MTLRenderPipelineDescriptor new] autorelease];
	descriptor.vertexFunction = [[mainLibrary newFunctionWithName: @"full"] autorelease];
	descriptor.fragmentFunction = [[mainLibrary newFunctionWithName: @"shadeLib"] autorelease];
	descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA32Float;
	id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor: descriptor error: &error];
	CHECK(pipeline != nil && error == nil);
	if (pipeline == nil) return;

	MTLTextureDescriptor* targetDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA32Float
		width: 1 height: 1 mipmapped: NO];
	targetDescriptor.usage = MTLTextureUsageRenderTarget;
	targetDescriptor.storageMode = MTLStorageModeShared;
	id<MTLTexture> target = [device newTextureWithDescriptor: targetDescriptor];
	MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = target;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	id<MTLCommandQueue> queue = [device newCommandQueue];
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor: pass];
	[encoder setRenderPipelineState: pipeline];
	[encoder drawPrimitives: MTLPrimitiveTypeTriangle vertexStart: 0 vertexCount: 3];
	[encoder endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	float pixel[4] = {};
	[target getBytes: pixel bytesPerRow: sizeof(pixel) fromRegion: MTLRegionMake2D(0, 0, 1, 1) mipmapLevel: 0];
	CHECK(pixel[0] == 0.5 && pixel[1] == 0.5 && pixel[2] == 0.5 && pixel[3] == 0.5);
	[target release];
	[pipeline release];
	[queue release];
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP no Metal device\n");
			return 77;
		}
		CHECK(device.supportsDynamicLibraries);
		CHECK(device.supportsRenderDynamicLibraries);
		NSError* error = nil;
		id<MTLDynamicLibrary> dynamic = [device newDynamicLibraryWithURL: fixtureURL(@"dynlib-lib.metallib") error: &error];
		CHECK(dynamic != nil && error == nil);
		CHECK(dynamic.device == device);
		CHECK([dynamic.installName isEqualToString: @"@loader_path/dynlib-lib.metallib"]);
		dynamic.label = @"test library";
		CHECK([dynamic.label isEqualToString: @"test library"]);

		NSString* roundTripPath = [NSTemporaryDirectory() stringByAppendingPathComponent: @"darling-metal-dynlib-roundtrip.metallib"];
		NSURL* roundTripURL = [NSURL fileURLWithPath: roundTripPath];
		CHECK([dynamic serializeToURL: roundTripURL error: &error]);
		id<MTLDynamicLibrary> roundTrip = [device newDynamicLibraryWithURL: roundTripURL error: &error];
		CHECK(roundTrip != nil && [roundTrip.installName isEqualToString: dynamic.installName]);
		[[NSFileManager defaultManager] removeItemAtURL: roundTripURL error: nil];

		id<MTLLibrary> mainLibrary = [device newLibraryWithURL: fixtureURL(@"dynlib-main.metallib") error: &error];
		CHECK(mainLibrary != nil && error == nil);
		if (mainLibrary) {
			runCompute(device, mainLibrary);
			runRender(device, mainLibrary);
		}
		[mainLibrary release];
		[roundTrip release];
		[dynamic release];
	}
	printf(failures ? "FAILED\n" : "PASSED\n");
	return failures ? 1 : 0;
}
