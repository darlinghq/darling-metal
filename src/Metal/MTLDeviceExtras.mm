// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLDeviceInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/MTLArgumentInternal.h>
#import <Metal/MTLLibraryInternal.h>
#import <Metal/MTLPipelineInternal.h>
#import <Metal/MTLRenderPipelineInternal.h>
#import <Metal/MTLTypesInternal.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>
#import <dispatch/dispatch.h>

#include <cstring>

#if DARLING_METAL_ENABLED
#include <Metal/MTLCompilationTasks.h>

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

static id<MTLLibrary> sourceLibraryFromData(MTLDeviceInternal* device, NSData* data,
	NSUInteger depth, NSError** error)
{
	if (depth >= 64) {
		if (error) *error = [NSError errorWithDomain: MTLDynamicLibraryDomain
			code: MTLDynamicLibraryErrorInvalidFile
			userInfo: @{ NSLocalizedDescriptionKey: @"The source dynamic library dependencies are nested too deeply" }];
		return nil;
	}
	NSString* source = nil;
	MTLCompileOptions* options = nil;
	NSArray<NSData*>* dependencyData = nil;
	if (!MTLReadSourceDynamicLibraryData(data, &source, &options, &dependencyData, error)) return nil;
	NSMutableArray<id<MTLDynamicLibrary>>* dependencies = [NSMutableArray array];
	for (NSData* serialized in dependencyData) {
		id<MTLLibrary> dependencyLibrary = sourceLibraryFromData(device, serialized, depth + 1, error);
		if (dependencyLibrary == nil) return nil;
		id<MTLDynamicLibrary> dependency = [device newDynamicLibrary: dependencyLibrary error: error];
		[dependencyLibrary release];
		if (dependency == nil) return nil;
		[dependencies addObject: dependency];
		[dependency release];
	}
	options.libraries = dependencies;
	return [device newLibraryWithSource: source options: options error: error];
}

@implementation MTLDeviceInternal (DeviceExtras)

- (MTLArchitecture * _Nonnull)architecture
{
	return [[[MTLArchitecture alloc] initWithName: self.name] autorelease];
}

- (uint64_t)queryTimestampFrequency
{
	// -sampleTimestamps:gpuTimestamp: reports the GPU's clock in nanoseconds
	return 1000000000;
}

- (id<MTLDynamicLibrary> _Nullable)newDynamicLibrary: (id<MTLLibrary> _Nonnull)library error: (NSError * _Nullable * _Nullable)error
{
	if (error) *error = nil;
	if (![library isKindOfClass: [MTLLibraryInternal class]] || library.device != self) {
		if (error) {
			*error = [NSError errorWithDomain: MTLDynamicLibraryDomain code: MTLDynamicLibraryErrorInvalidFile
				userInfo: @{ NSLocalizedDescriptionKey: @"The library was not created by this device" }];
		}
		return nil;
	}
	if (library.type != MTLLibraryTypeDynamic || library.installName.length == 0) {
		if (error) {
			*error = [NSError errorWithDomain: MTLDynamicLibraryDomain code: MTLDynamicLibraryErrorInvalidFile
				userInfo: @{ NSLocalizedDescriptionKey: @"The library is not a dynamic library with an install name" }];
		}
		return nil;
	}
	return [[MTLDynamicLibraryInternal alloc] initWithLibrary: (MTLLibraryInternal*)library];
}

- (id<MTLDynamicLibrary> _Nullable)newDynamicLibraryWithURL: (NSURL * _Nonnull)url error: (NSError * _Nullable * _Nullable)error
{
	NSData* data = [NSData dataWithContentsOfURL: url options: 0 error: error];
	if (data == nil) return nil;
	NSError* libraryError = nil;
	id<MTLLibrary> library = nil;
	if (data.length >= 4 && memcmp(data.bytes, "DMSL", 4) == 0) {
		library = sourceLibraryFromData(self, data, 0, &libraryError);
		[(MTLLibraryInternal*)library setSourceURL: url];
	} else {
		library = [self newLibraryWithBytes: data.bytes length: data.length error: &libraryError];
		[(MTLLibraryInternal*)library setSourceURL: url];
	}
	if (library == nil) {
		if (error) {
			NSMutableDictionary* userInfo = [NSMutableDictionary dictionaryWithObject:
				(libraryError.localizedDescription ?: @"The dynamic library file could not be read")
				forKey: NSLocalizedDescriptionKey];
			if (libraryError) userInfo[NSUnderlyingErrorKey] = libraryError;
			*error = [NSError errorWithDomain: MTLDynamicLibraryDomain code: MTLDynamicLibraryErrorInvalidFile userInfo: userInfo];
		}
		return nil;
	}
	id<MTLDynamicLibrary> result = [self newDynamicLibrary: library error: error];
	[library release];
	return result;
}

- (id<MTLIOCommandQueue> _Nullable)newIOCommandQueueWithDescriptor: (MTLIOCommandQueueDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = [NSError errorWithDomain: MTLIOErrorDomain code: MTLIOErrorInternal userInfo: nil];
	}
	return nil;
}

- (id<MTLIOFileHandle> _Nullable)newIOFileHandleWithURL: (NSURL * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = [NSError errorWithDomain: MTLIOErrorDomain code: MTLIOErrorInternal userInfo: nil];
	}
	return nil;
}

- (id<MTLIOFileHandle> _Nullable)newIOFileHandleWithURL: (NSURL * _Nonnull)a0 compressionMethod: (MTLIOCompressionMethod)a1 error: (NSError * _Nullable * _Nullable)a2
{
	if (a2 != NULL) {
		*a2 = [NSError errorWithDomain: MTLIOErrorDomain code: MTLIOErrorInternal userInfo: nil];
	}
	return nil;
}

- (id<MTLIOFileHandle> _Nullable)newIOHandleWithURL: (NSURL * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = [NSError errorWithDomain: MTLIOErrorDomain code: MTLIOErrorInternal userInfo: nil];
	}
	return nil;
}

- (id<MTLIOFileHandle> _Nullable)newIOHandleWithURL: (NSURL * _Nonnull)a0 compressionMethod: (MTLIOCompressionMethod)a1 error: (NSError * _Nullable * _Nullable)a2
{
	if (a2 != NULL) {
		*a2 = [NSError errorWithDomain: MTLIOErrorDomain code: MTLIOErrorInternal userInfo: nil];
	}
	return nil;
}

- (id<MTLLogState> _Nullable)newLogStateWithDescriptor: (MTLLogStateDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = [NSError errorWithDomain: MTLLogStateErrorDomain code: MTLLogStateErrorInvalid userInfo: nil];
	}
	return nil;
}

- (id<MTLTensor> _Nullable)newTensorWithDescriptor: (MTLTensorDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = [NSError errorWithDomain: MTLTensorDomain code: MTLTensorErrorInternalError userInfo: nil];
	}
	return nil;
}

- (void)convertSparsePixelRegions: (const MTLRegion * _Nonnull)a0 toTileRegions: (MTLRegion * _Nonnull)a1 withTileSize: (MTLSize)a2 alignmentMode: (MTLSparseTextureRegionAlignmentMode)a3 numRegions: (NSUInteger)a4
{
	// there are no sparse textures to convert regions for
}

- (void)convertSparseTileRegions: (const MTLRegion * _Nonnull)a0 toPixelRegions: (MTLRegion * _Nonnull)a1 withTileSize: (MTLSize)a2 numRegions: (NSUInteger)a3
{
	// there are no sparse textures to convert regions for
}

- (MTLAccelerationStructureSizes)accelerationStructureSizesWithDescriptor: (MTLAccelerationStructureDescriptor * _Nonnull)a0
{
	return MTLAccelerationStructureSizes {};
}

- (id<MTLFunctionHandle> _Nullable)functionHandleWithBinaryFunction: (id<MTL4BinaryFunction> _Nonnull)a0
{
	return nil;
}

- (id<MTLFunctionHandle> _Nullable)functionHandleWithFunction: (id<MTLFunction> _Nonnull)a0
{
	return nil;
}

- (MTLSizeAndAlign)heapAccelerationStructureSizeAndAlignWithDescriptor: (MTLAccelerationStructureDescriptor * _Nonnull)a0
{
	return MTLSizeAndAlign {};
}

- (MTLSizeAndAlign)heapAccelerationStructureSizeAndAlignWithSize: (NSUInteger)a0
{
	return MTLSizeAndAlign {};
}

- (id<MTLAccelerationStructure> _Nullable)newAccelerationStructureWithDescriptor: (MTLAccelerationStructureDescriptor * _Nonnull)a0
{
	return nil;
}

- (id<MTLAccelerationStructure> _Nullable)newAccelerationStructureWithSize: (NSUInteger)a0
{
	return nil;
}

- (id<MTL4Archive> _Nullable)newArchiveWithURL: (NSURL * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (id<MTLArgumentEncoder> _Nonnull)newArgumentEncoderWithBufferBinding: (id<MTLBufferBinding> _Nonnull)a0
{
	return nil;
}

- (id<MTL4ArgumentTable> _Nullable)newArgumentTableWithDescriptor: (MTL4ArgumentTableDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (id<MTLBuffer> _Nullable)newBufferWithLength: (NSUInteger)a0 options: (MTLResourceOptions)a1 placementSparsePageSize: (MTLSparsePageSize)a2
{
	return nil;
}

- (id<MTL4CommandAllocator> _Nullable)newCommandAllocator
{
	return nil;
}

- (id<MTL4CommandAllocator> _Nullable)newCommandAllocatorWithDescriptor: (MTL4CommandAllocatorDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (id<MTL4CommandBuffer> _Nullable)newCommandBuffer
{
	return nil;
}

- (id<MTL4Compiler> _Nullable)newCompilerWithDescriptor: (MTL4CompilerDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (id<MTL4CounterHeap> _Nullable)newCounterHeapWithDescriptor: (MTL4CounterHeapDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (id<MTL4CommandQueue> _Nullable)newMTL4CommandQueue
{
	return nil;
}

- (id<MTL4CommandQueue> _Nullable)newMTL4CommandQueueWithDescriptor: (MTL4CommandQueueDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (id<MTL4PipelineDataSetSerializer> _Nonnull)newPipelineDataSetSerializerWithDescriptor: (MTL4PipelineDataSetSerializerDescriptor * _Nonnull)a0
{
	return nil;
}

- (id<MTLRasterizationRateMap> _Nullable)newRasterizationRateMapWithDescriptor: (MTLRasterizationRateMapDescriptor * _Nonnull)a0
{
	return nil;
}

- (void)newRenderPipelineStateWithMeshDescriptor: (MTLMeshRenderPipelineDescriptor * _Nonnull)a0 options: (MTLPipelineOption)a1 completionHandler: (MTLNewRenderPipelineStateWithReflectionCompletionHandler _Nonnull)a2
{
	MTLNewRenderPipelineStateWithReflectionCompletionHandler handler = [a2 copy];
	MTLMeshRenderPipelineDescriptor* descriptor = [a0 copy];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		@autoreleasepool {
			NSError* error = nil;
			MTLAutoreleasedRenderPipelineReflection reflection = nil;
			id<MTLRenderPipelineState> state = [self newRenderPipelineStateWithMeshDescriptor: descriptor
				options: a1 reflection: &reflection error: &error];
			handler(state, state ? reflection : nil, state ? nil : error);
			[state release];
		}
		[descriptor release];
		[handler release];
	});
}

- (void)newRenderPipelineStateWithTileDescriptor: (MTLTileRenderPipelineDescriptor * _Nonnull)a0 options: (MTLPipelineOption)a1 completionHandler: (MTLNewRenderPipelineStateWithReflectionCompletionHandler _Nonnull)a2
{
	if (!a2) {
		return;
	}
	MTLNewRenderPipelineStateWithReflectionCompletionHandler handler = [a2 copy];
	MTLTileRenderPipelineDescriptor* descriptor = [a0 copy];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		@autoreleasepool {
			NSError* error = nil;
			MTLRenderPipelineReflection* reflection = nil;
			id<MTLRenderPipelineState> state = [self newRenderPipelineStateWithTileDescriptor: descriptor options: a1 reflection: &reflection error: &error];
			handler(state, reflection, state ? nil : error);
			[state release];
		}
		[descriptor release];
		[handler release];
	});
}

- (id<MTLRenderPipelineState> _Nullable)newRenderPipelineStateWithTileDescriptor: (MTLTileRenderPipelineDescriptor * _Nonnull)a0 options: (MTLPipelineOption)a1 reflection: (MTLAutoreleasedRenderPipelineReflection * _Nullable)a2 error: (NSError * _Nullable * _Nullable)a3
{
	if (a2 != NULL) {
		*a2 = nil;
	}
	if (a3 != NULL) {
		*a3 = nil;
	}
	if (a0 == nil || !MTLObjectIsInstanceOf(a0.tileFunction, [MTLFunctionInternal class])) {
		if (a3 != NULL) {
			*a3 = MTLErrorWithCode(MTLLibraryErrorCompileFailure, @"A tile render pipeline requires a tile function");
		}
		return nil;
	}
	if ((a1 & ~(MTLPipelineOptionBindingInfo | MTLPipelineOptionBufferTypeInfo)) != 0) {
		if (a3 != NULL) {
			*a3 = MTLErrorWithCode(MTLLibraryErrorUnsupported, @"Unsupported tile pipeline option");
		}
		return nil;
	}
	Indium::TileRenderPipelineDescriptor descriptor;
	descriptor.tileFunction = ((MTLFunctionInternal*)a0.tileFunction).function;
	descriptor.tileBuffers = [a0.tileBuffers asIndiumDescriptors];
	descriptor.rasterSampleCount = a0.rasterSampleCount;
	descriptor.threadgroupSizeMatchesTileSize = a0.threadgroupSizeMatchesTileSize;
	descriptor.maxTotalThreadsPerThreadgroup = a0.maxTotalThreadsPerThreadgroup;
	descriptor.requiredThreadsPerThreadgroup = MTLSizeToIndium(a0.requiredThreadsPerThreadgroup);
	for (NSUInteger i = 0; i < a0.colorAttachments.count; ++i) {
		descriptor.colorAttachments.push_back(static_cast<Indium::PixelFormat>(a0.colorAttachments[i].pixelFormat));
	}
	auto pso = MTLCallIndium(a3, MTLLibraryErrorCompileFailure, [&]() {
		MTLCompilationTasks::Task task([self compilationTasks]);
		return self.device->newTileRenderPipelineState(descriptor);
	});
	if (!pso) {
		return nil;
	}
	if (a2 != NULL) {
		*a2 = [[[MTLRenderPipelineReflection alloc] initWithTileFunction: descriptor.tileFunction options: a1] autorelease];
	}
	return [[MTLRenderPipelineStateInternal alloc] initWithState: pso device: self label: a0.label];
}

- (id<MTLTextureViewPool> _Nullable)newTextureViewPoolWithDescriptor: (MTLResourceViewPoolDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (NSUInteger)sizeOfCounterHeapEntry: (MTL4CounterHeapType)a0
{
	return static_cast<NSUInteger>(0);
}

- (MTLSizeAndAlign)tensorSizeAndAlignWithDescriptor: (MTLTensorDescriptor * _Nonnull)a0
{
	return MTLSizeAndAlign {};
}

@end

#endif // DARLING_METAL_ENABLED
