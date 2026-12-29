// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLRenderPipelineInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/MTLTypesInternal.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLRenderPipelineStateInternal (RenderPipelineExtras)

- (id<MTLFunctionHandle> _Nullable)functionHandleWithBinaryFunction: (id<MTL4BinaryFunction> _Nonnull)a0 stage: (MTLRenderStages)a1
{
	return nil;
}

- (id<MTLFunctionHandle> _Nullable)functionHandleWithName: (NSString * _Nonnull)a0 stage: (MTLRenderStages)a1
{
	return nil;
}

- (NSUInteger)imageblockMemoryLengthForDimensions: (MTLSize)a0
{
	return self.state->tileImageblockMemoryLength(MTLSizeToIndium(a0));
}

- (NSUInteger)imageblockSampleLength
{
	return self.state->tileImageblockSampleLength();
}

- (NSUInteger)maxTotalThreadgroupsPerMeshGrid
{
	return static_cast<NSUInteger>(0);
}

- (NSUInteger)maxTotalThreadsPerMeshThreadgroup
{
	return static_cast<NSUInteger>(0);
}

- (NSUInteger)maxTotalThreadsPerObjectThreadgroup
{
	return static_cast<NSUInteger>(0);
}

- (NSUInteger)maxTotalThreadsPerThreadgroup
{
	return self.state->maxTotalThreadsPerThreadgroup();
}

- (NSUInteger)meshThreadExecutionWidth
{
	return static_cast<NSUInteger>(0);
}

- (id<MTLIntersectionFunctionTable> _Nullable)newIntersectionFunctionTableWithDescriptor: (MTLIntersectionFunctionTableDescriptor * _Nonnull)a0 stage: (MTLRenderStages)a1
{
	return nil;
}

- (MTL4PipelineDescriptor * _Nonnull)newRenderPipelineDescriptorForSpecialization
{
	return nil;
}

- (id<MTLRenderPipelineState> _Nullable)newRenderPipelineStateWithAdditionalBinaryFunctions: (MTLRenderPipelineFunctionsDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (id<MTLRenderPipelineState> _Nullable)newRenderPipelineStateWithBinaryFunctions: (MTL4RenderPipelineBinaryFunctionsDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (NSUInteger)objectThreadExecutionWidth
{
	return static_cast<NSUInteger>(0);
}

- (MTLRenderPipelineReflection * _Nullable)reflection
{
	return nil;
}

- (MTLSize)requiredThreadsPerMeshThreadgroup
{
	return MTLSize {};
}

- (MTLSize)requiredThreadsPerObjectThreadgroup
{
	return MTLSize {};
}

- (MTLSize)requiredThreadsPerTileThreadgroup
{
	return MTLSize {};
}

- (MTLShaderValidation)shaderValidation
{
	return static_cast<MTLShaderValidation>(0);
}

- (BOOL)threadgroupSizeMatchesTileSize
{
	return self.state->threadgroupSizeMatchesTileSize();
}

@end

#endif // DARLING_METAL_ENABLED
