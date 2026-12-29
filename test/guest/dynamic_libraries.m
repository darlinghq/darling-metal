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

static id<MTLComputePipelineState> metallibPipeline(id<MTLDevice> device, id<MTLLibrary> library,
	NSArray<id<MTLDynamicLibrary>>* preloaded, NSError** error);

static id<MTLDynamicLibrary> sourceDynamic(id<MTLDevice> device, NSString* name, NSString* source,
	NSArray<id<MTLDynamicLibrary>>* libraries, NSError** error) {
	MTLCompileOptions* options = [[MTLCompileOptions new] autorelease];
	options.libraryType = MTLLibraryTypeDynamic;
	options.installName = name;
	options.libraries = libraries;
	id<MTLLibrary> library = [device newLibraryWithSource: source options: options error: error];
	if (library == nil) return nil;
	id<MTLDynamicLibrary> result = [device newDynamicLibrary: library error: error];
	[library release];
	return result;
}

static id<MTLLibrary> sourceMain(id<MTLDevice> device, NSString* source,
	NSArray<id<MTLDynamicLibrary>>* libraries, NSError** error) {
	MTLCompileOptions* options = [[MTLCompileOptions new] autorelease];
	options.libraries = libraries;
	return [device newLibraryWithSource: source options: options error: error];
}

static float runSourceCompute(id<MTLDevice> device, id<MTLFunction> function,
	NSArray<id<MTLDynamicLibrary>>* preloaded, NSError** error) {
	MTLComputePipelineDescriptor* descriptor = [[MTLComputePipelineDescriptor new] autorelease];
	descriptor.computeFunction = function;
	if (preloaded != nil) descriptor.preloadedLibraries = preloaded;
	id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithDescriptor: descriptor
		options: MTLPipelineOptionNone reflection: nil error: error];
	if (pipeline == nil) return -1;
	float zero = 0;
	id<MTLBuffer> output = [device newBufferWithBytes: &zero length: sizeof(zero) options: MTLResourceStorageModeShared];
	id<MTLCommandQueue> queue = [device newCommandQueue];
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
	[encoder setComputePipelineState: pipeline];
	[encoder setBuffer: output offset: 0 atIndex: 0];
	[encoder dispatchThreads: MTLSizeMake(1, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
	[encoder endEncoding];
	CHECK(commands.GPUStartTime == 0 && commands.GPUEndTime == 0);
	[commands commit];
	[commands waitUntilCompleted];
	CHECK(commands.GPUStartTime > 0 && commands.GPUEndTime >= commands.GPUStartTime);
	float result = *(float*)output.contents;
	[queue release];
	[output release];
	[pipeline release];
	return result;
}

static float runSourceMember(id<MTLDevice> device, id<MTLFunction> function, NSError** error) {
	MTLComputePipelineDescriptor* descriptor = [[MTLComputePipelineDescriptor new] autorelease];
	descriptor.computeFunction = function;
	id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithDescriptor: descriptor
		options: MTLPipelineOptionNone reflection: nil error: error];
	if (pipeline == nil) return -1;
	float zero = 0;
	id<MTLBuffer> output = [device newBufferWithBytes: &zero length: sizeof(zero) options: MTLResourceStorageModeShared];
	MTLTextureDescriptor* textureDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA32Float
		width: 1 height: 1 mipmapped: NO];
	textureDescriptor.usage = MTLTextureUsageShaderRead;
	id<MTLTexture> texture = [device newTextureWithDescriptor: textureDescriptor];
	float texel[4] = { 5, 0, 0, 1 };
	[texture replaceRegion: MTLRegionMake2D(0, 0, 1, 1) mipmapLevel: 0 withBytes: texel bytesPerRow: sizeof(texel)];
	id<MTLSamplerState> sampler = [device newSamplerStateWithDescriptor: [[MTLSamplerDescriptor new] autorelease]];
	id<MTLCommandQueue> queue = [device newCommandQueue];
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
	[encoder setComputePipelineState: pipeline];
	[encoder setBuffer: output offset: 0 atIndex: 0];
	[encoder setTexture: texture atIndex: 0];
	[encoder setSamplerState: sampler atIndex: 0];
	[encoder dispatchThreads: MTLSizeMake(1, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
	[encoder endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	float result = *(float*)output.contents;
	[queue release];
	[sampler release];
	[texture release];
	[output release];
	[pipeline release];
	return result;
}

static void runSourceRender(id<MTLDevice> device, id<MTLLibrary> library) {
	NSError* error = nil;
	MTLRenderPipelineDescriptor* descriptor = [[MTLRenderPipelineDescriptor new] autorelease];
	descriptor.vertexFunction = [[library newFunctionWithName: @"sourceVertex"] autorelease];
	descriptor.fragmentFunction = [[library newFunctionWithName: @"sourceFragment"] autorelease];
	descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA32Float;
	id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor: descriptor error: &error];
	CHECK(pipeline != nil && error == nil);
	if (pipeline == nil) return;
	MTLTextureDescriptor* textureDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA32Float
		width: 1 height: 1 mipmapped: NO];
	textureDescriptor.usage = MTLTextureUsageRenderTarget;
	textureDescriptor.storageMode = MTLStorageModeShared;
	id<MTLTexture> texture = [device newTextureWithDescriptor: textureDescriptor];
	MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = texture;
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
	[texture getBytes: pixel bytesPerRow: sizeof(pixel) fromRegion: MTLRegionMake2D(0, 0, 1, 1) mipmapLevel: 0];
	CHECK(pixel[0] == 0.25 && pixel[1] == 0.25 && pixel[2] == 0.25 && pixel[3] == 0.25);
	[queue release];
	[texture release];
	[pipeline release];
}

static void testSourceLibraries(id<MTLDevice> device) {
	// Source compilation and pipeline-time relinking must both work with one compilation slot.
	CHECK(!device.shouldMaximizeConcurrentCompilation && device.maximumConcurrentCompilationTaskCount == 1);
	NSString* firstSource = @"using namespace metal; static float local(float x) { return x + 1.0f; } "
		"constant float amount = 2.0f; float choose(float x) { return local(x) * amount; } "
		"float4 tint() { return float4(amount / 8.0f); }";
	NSString* secondSource = @"using namespace metal; static float local(float x) { return x + 100.0f; } "
		"constant float amount = 3.0f; float choose(float x) { return local(x) * amount; } "
		"float4 tint() { return float4(amount / 12.0f); }";
	NSString* mainSource = @"using namespace metal; float choose(float); float4 tint(); "
		"kernel void sourceUse(device float* out [[buffer(0)]]) { out[0] = choose(10.0f); } "
		"vertex float4 sourceVertex(uint i [[vertex_id]]) { float2 p[3] = { {-1,-1}, {3,-1}, {-1,3} }; return float4(p[i],0,1); } "
		"fragment float4 sourceFragment() { return tint(); }";
	NSError* error = nil;
	id<MTLDynamicLibrary> first = sourceDynamic(device, @"source-first", firstSource, nil, &error);
	CHECK(first != nil && error == nil);
	error = nil;
	id<MTLDynamicLibrary> second = sourceDynamic(device, @"source-second", secondSource, nil, &error);
	CHECK(second != nil && error == nil);
	id<MTLDynamicLibrary> metalDynamic = [device newDynamicLibraryWithURL: fixtureURL(@"dynlib-lib.metallib") error: &error];
	error = nil;
	CHECK(sourceMain(device, mainSource, metalDynamic ? @[metalDynamic] : @[], &error) == nil);
	CHECK([error.localizedDescription containsString: @"dynlib-lib.metallib"]);
	id<MTLLibrary> metalMain = [device newLibraryWithURL: fixtureURL(@"dynlib-main.metallib") error: &error];
	if (metalMain != nil) {
		error = nil;
		id<MTLComputePipelineState> mixed = metallibPipeline(device, metalMain, first ? @[first] : @[], &error);
		CHECK(mixed == nil && [error.localizedDescription containsString: @"source-first"]);
		[mixed release];
	}
	id<MTLLibrary> main = sourceMain(device, mainSource, first ? @[first] : @[], &error);
	CHECK(main != nil && error == nil);
	if (main != nil) {
		id<MTLFunction> function = [main newFunctionWithName: @"sourceUse"];
		MTLComputePipelineReflection* reflection = nil;
		id<MTLComputePipelineState> convenience = [device newComputePipelineStateWithFunction: function
			options: MTLPipelineOptionFailOnBinaryArchiveMiss | MTLPipelineOptionBufferTypeInfo
			reflection: &reflection error: &error];
		CHECK(convenience != nil && reflection != nil && error == nil);
		[convenience release];
		CHECK(runSourceCompute(device, function, nil, &error) == 22);
		CHECK(runSourceCompute(device, function, @[first], &error) == 22);
		CHECK(runSourceCompute(device, function, @[second], &error) == 330);
		runSourceRender(device, main);
		[function release];
	}
	if (device.argumentBuffersSupport == MTLArgumentBuffersTier2 && first != nil && second != nil) {
		NSString* tier2Source = @"using namespace metal; float choose(float); "
			"struct Args { float value [[id(0)]]; }; "
			"kernel void tier2Use(device float* out [[buffer(0)]], constant Args* args [[buffer(1)]]) "
			"{ out[0] = choose(args[1].value); }";
		id<MTLLibrary> tier2Library = sourceMain(device, tier2Source, @[first], &error);
		CHECK(tier2Library != nil && error == nil);
		MTLComputePipelineDescriptor* descriptor = [[MTLComputePipelineDescriptor new] autorelease];
		descriptor.computeFunction = [[tier2Library newFunctionWithName: @"tier2Use"] autorelease];
		descriptor.preloadedLibraries = @[second];
		id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithDescriptor: descriptor
			options: MTLPipelineOptionNone reflection: nil error: &error];
		CHECK(pipeline != nil && error == nil);
		[pipeline release];
		[tier2Library release];
	}
	MTLComputePipelineReflection* noReflection = nil;
	error = nil;
	CHECK([device newComputePipelineStateWithFunction: nil options: MTLPipelineOptionBufferTypeInfo
		reflection: &noReflection error: &error] == nil);
	CHECK(error != nil && noReflection == nil);

	NSString* path = [NSTemporaryDirectory() stringByAppendingPathComponent: @"darling-metal-source-dynamic.dmsl"];
	NSURL* url = [NSURL fileURLWithPath: path];
	CHECK([first serializeToURL: url error: &error]);
	id<MTLDynamicLibrary> roundTrip = [device newDynamicLibraryWithURL: url error: &error];
	CHECK(roundTrip != nil && [roundTrip.installName isEqualToString: first.installName]);
	NSMutableData* wrongVersion = [NSMutableData dataWithContentsOfURL: url];
	((uint8_t*)wrongVersion.mutableBytes)[4]++;
	NSURL* wrongVersionURL = [NSURL fileURLWithPath: [path stringByAppendingString: @".wrong-version"]];
	CHECK([wrongVersion writeToURL: wrongVersionURL atomically: YES]);
	error = nil;
	CHECK([device newDynamicLibraryWithURL: wrongVersionURL error: &error] == nil);
	CHECK([error.localizedDescription containsString: @"version"]);
	[[NSFileManager defaultManager] removeItemAtURL: wrongVersionURL error: nil];
	id<MTLLibrary> roundMain = sourceMain(device, mainSource, roundTrip ? @[roundTrip] : @[], &error);
	if (roundMain != nil) {
		id<MTLFunction> function = [roundMain newFunctionWithName: @"sourceUse"];
		CHECK(runSourceCompute(device, function, nil, &error) == 22);
		[function release];
	} else {
		CHECK(roundMain != nil);
	}
	[[NSFileManager defaultManager] removeItemAtURL: url error: nil];

	id<MTLDynamicLibrary> leaf = sourceDynamic(device, @"source-leaf",
		@"using namespace metal; float leafValue(float x) { return x + 4.0f; }", nil, &error);
	id<MTLDynamicLibrary> middle = sourceDynamic(device, @"source-middle",
		@"using namespace metal; float leafValue(float); float transitive(float x) { return leafValue(x) * 2.0f; }",
		leaf ? @[leaf] : @[], &error);
	id<MTLLibrary> transitiveMain = sourceMain(device,
		@"using namespace metal; float transitive(float); kernel void transitiveUse(device float* out [[buffer(0)]]) { out[0] = transitive(3.0f); }",
		middle ? @[middle] : @[], &error);
	CHECK(leaf != nil && middle != nil && transitiveMain != nil);
	if (transitiveMain != nil) {
		id<MTLFunction> function = [transitiveMain newFunctionWithName: @"transitiveUse"];
		CHECK(runSourceCompute(device, function, nil, &error) == 14);
		[function release];
	}
	NSURL* middleURL = [NSURL fileURLWithPath: [NSTemporaryDirectory()
		stringByAppendingPathComponent: @"darling-metal-source-transitive.dmsl"]];
	CHECK([middle serializeToURL: middleURL error: &error]);
	id<MTLDynamicLibrary> reloadedMiddle = [device newDynamicLibraryWithURL: middleURL error: &error];
	id<MTLLibrary> reloadedMain = sourceMain(device,
		@"using namespace metal; float transitive(float); kernel void transitiveUse(device float* out [[buffer(0)]]) { out[0] = transitive(3.0f); }",
		reloadedMiddle ? @[reloadedMiddle] : @[], &error);
	CHECK(reloadedMiddle != nil && reloadedMain != nil);
	if (reloadedMain != nil) {
		id<MTLFunction> function = [reloadedMain newFunctionWithName: @"transitiveUse"];
		CHECK(runSourceCompute(device, function, nil, &error) == 14);
		[function release];
	}
	[[NSFileManager defaultManager] removeItemAtURL: middleURL error: nil];

	id<MTLDynamicLibrary> sharedLibrary = sourceDynamic(device, @"source-shared",
		@"using namespace metal; struct P { float2 a; }; float sum(P p) { return p.a.x + p.a.y; }",
		nil, &error);
	id<MTLLibrary> sharedMain = sourceMain(device,
		@"using namespace metal; struct P { float2 a; }; float sum(P); "
		"kernel void sharedUse(device float* out [[buffer(0)]]) { P p; p.a = float2(3); out[0] = sum(p); }",
		sharedLibrary ? @[sharedLibrary] : @[], &error);
	CHECK(sharedLibrary != nil && sharedMain != nil && error == nil);
	if (sharedMain != nil) {
		id<MTLFunction> function = [sharedMain newFunctionWithName: @"sharedUse"];
		CHECK(runSourceCompute(device, function, nil, &error) == 6);
		[function release];
	}

	id<MTLLibrary> memberMain = sourceMain(device,
		@"using namespace metal; float choose(float); "
		"float4 sample(texture2d<float> t, sampler s) { return t.sample(s, float2(0.5), level(0)); } "
		"kernel void memberUse(device float* out [[buffer(0)]], texture2d<float> t [[texture(0)]], "
		"sampler s [[sampler(0)]]) { out[0] = sample(t, s).x + choose(10); }",
		first ? @[first] : @[], &error);
	CHECK(memberMain != nil && error == nil);
	if (memberMain != nil) {
		id<MTLFunction> function = [memberMain newFunctionWithName: @"memberUse"];
		CHECK(runSourceMember(device, function, &error) == 27);
		[function release];
	}

	id<MTLDynamicLibrary> constantLibrary = sourceDynamic(device, @"source-constants",
		@"using namespace metal; constant float libraryScale [[function_constant(17)]]; "
		"float scaled(float x) { return x * libraryScale; }", nil, &error);
	id<MTLLibrary> constantMain = sourceMain(device,
		@"using namespace metal; constant float mainBias [[function_constant(4)]]; float scaled(float); "
		"kernel void constantUse(device float* out [[buffer(0)]]) { out[0] = scaled(5) + mainBias; }",
		constantLibrary ? @[constantLibrary] : @[], &error);
	CHECK(constantLibrary != nil && constantMain != nil && error == nil);
	if (constantMain != nil) {
		MTLFunctionConstantValues* values = [[MTLFunctionConstantValues new] autorelease];
		float scale = 2;
		float bias = 3;
		[values setConstantValue: &scale type: MTLDataTypeFloat withName: @"libraryScale"];
		[values setConstantValue: &bias type: MTLDataTypeFloat atIndex: 4];
		id<MTLFunction> function = [constantMain newFunctionWithName: @"constantUse" constantValues: values error: &error];
		CHECK(function != nil && error == nil);
		if (function != nil) CHECK(runSourceCompute(device, function, nil, &error) == 13);
		[function release];

		scale = 4;
		bias = 1;
		[values setConstantValue: &scale type: MTLDataTypeFloat withName: @"libraryScale"];
		[values setConstantValue: &bias type: MTLDataTypeFloat atIndex: 4];
		function = [constantMain newFunctionWithName: @"constantUse" constantValues: values error: &error];
		CHECK(function != nil && error == nil);
		if (function != nil) CHECK(runSourceCompute(device, function, nil, &error) == 21);
		[function release];
	}

	error = nil;
	CHECK(sourceMain(device,
		@"using namespace metal; float absent(float); kernel void missingUse(device float* out [[buffer(0)]]) { out[0] = absent(1.0f); }",
		@[], &error) == nil);
	CHECK([error.localizedDescription containsString: @"absent"]);
	id<MTLDynamicLibrary> mismatch = sourceDynamic(device, @"source-mismatch",
		@"using namespace metal; float mismatched(float2 x) { return x.x; }", nil, &error);
	error = nil;
	CHECK(sourceMain(device,
		@"using namespace metal; float mismatched(float); kernel void mismatchUse(device float* out [[buffer(0)]]) { out[0] = mismatched(1.0f); }",
		mismatch ? @[mismatch] : @[], &error) == nil);
	CHECK([error.localizedDescription containsString: @"mismatched"]);

	[transitiveMain release];
	[reloadedMain release];
	[reloadedMiddle release];
	[middle release];
	[leaf release];
	[mismatch release];
	[constantMain release];
	[constantLibrary release];
	[memberMain release];
	[sharedMain release];
	[sharedLibrary release];
	[roundMain release];
	[roundTrip release];
	[main release];
	[metalMain release];
	[metalDynamic release];
	[second release];
	[first release];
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

static id<MTLComputePipelineState> metallibPipeline(id<MTLDevice> device, id<MTLLibrary> library,
	NSArray<id<MTLDynamicLibrary>>* preloaded, NSError** error) {
	id<MTLFunction> function = [library newFunctionWithName: @"useLib"];
	MTLComputePipelineDescriptor* descriptor = [[MTLComputePipelineDescriptor new] autorelease];
	descriptor.computeFunction = function;
	descriptor.preloadedLibraries = preloaded;
	id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithDescriptor: descriptor
		options: MTLPipelineOptionNone reflection: nil error: error];
	[function release];
	return pipeline;
}

static void testMetallibLookup(id<MTLDevice> device, id<MTLDynamicLibrary> dynamic) {
	NSError* error = nil;
	NSData* bytes = [NSData dataWithContentsOfURL: fixtureURL(@"dynlib-main.metallib")];
	void* copied = malloc(bytes.length);
	memcpy(copied, bytes.bytes, bytes.length);
	dispatch_data_t data = dispatch_data_create(copied, bytes.length, nil, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
	id<MTLLibrary> noURL = [device newLibraryWithData: data error: &error];
	dispatch_release(data);
	CHECK(noURL != nil && error == nil);
	if (noURL != nil) {
		id<MTLComputePipelineState> pipeline = metallibPipeline(device, noURL, @[dynamic], &error);
		CHECK(pipeline != nil && error == nil);
		[pipeline release];
		error = nil;
		pipeline = metallibPipeline(device, noURL, @[], &error);
		CHECK(pipeline == nil && [error.localizedDescription containsString: @"dynlib-lib.metallib"]);
		[pipeline release];
	}
	[noURL release];

	NSMutableData* executableBytes = [bytes mutableCopy];
	NSData* loaderName = [@"@loader_path/dynlib-lib.metallib" dataUsingEncoding: NSUTF8StringEncoding];
	NSData* executableName = [@"@executable_path/dynlib.metallib" dataUsingEncoding: NSUTF8StringEncoding];
	CHECK(loaderName.length == executableName.length);
	NSRange nameRange = [executableBytes rangeOfData: loaderName options: 0
		range: NSMakeRange(0, executableBytes.length)];
	CHECK(nameRange.location != NSNotFound);
	if (nameRange.location != NSNotFound) {
		[executableBytes replaceBytesInRange: nameRange withBytes: executableName.bytes];
		void* executableCopy = malloc(executableBytes.length);
		memcpy(executableCopy, executableBytes.bytes, executableBytes.length);
		dispatch_data_t executableData = dispatch_data_create(executableCopy, executableBytes.length,
			nil, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
		id<MTLLibrary> executableMain = [device newLibraryWithData: executableData error: &error];
		dispatch_release(executableData);
		id<MTLComputePipelineState> executablePipeline = metallibPipeline(device, executableMain, @[], &error);
		CHECK(executablePipeline != nil && error == nil);
		[executablePipeline release];
		[executableMain release];
	}
	[executableBytes release];

	error = nil;
	NSString* directory = [NSTemporaryDirectory() stringByAppendingPathComponent: [[NSUUID UUID] UUIDString]];
	NSURL* directoryURL = [NSURL fileURLWithPath: directory isDirectory: YES];
	CHECK([[NSFileManager defaultManager] createDirectoryAtURL: directoryURL
		withIntermediateDirectories: NO attributes: nil error: &error]);
	NSURL* mainURL = [directoryURL URLByAppendingPathComponent: @"dynlib-main.metallib"];
	NSURL* dependencyURL = [directoryURL URLByAppendingPathComponent: @"dynlib-lib.metallib"];
	CHECK([[NSFileManager defaultManager] copyItemAtURL: fixtureURL(@"dynlib-main.metallib") toURL: mainURL error: &error]);
	CHECK([[NSFileManager defaultManager] copyItemAtURL: fixtureURL(@"dynlib-lib.metallib") toURL: dependencyURL error: &error]);
	id<MTLLibrary> main = [device newLibraryWithURL: mainURL error: &error];
	CHECK(main != nil && error == nil);
	if (main != nil) {
		id<MTLComputePipelineState> first = metallibPipeline(device, main, @[], &error);
		CHECK(first != nil && error == nil);
		CHECK([[NSFileManager defaultManager] removeItemAtURL: dependencyURL error: &error]);
		id<MTLComputePipelineState> second = metallibPipeline(device, main, @[], &error);
		CHECK(second != nil && error == nil);
		[first release];
		[second release];
	}
	[main release];
	[[NSFileManager defaultManager] removeItemAtURL: directoryURL error: nil];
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
		testMetallibLookup(device, dynamic);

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
		testSourceLibraries(device);
		[mainLibrary release];
		[roundTrip release];
		[dynamic release];
	}
	printf(failures ? "FAILED\n" : "PASSED\n");
	return failures ? 1 : 0;
}
