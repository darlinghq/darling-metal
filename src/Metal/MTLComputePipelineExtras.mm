// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLComputePipelineInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLComputePipelineStateInternal (ComputePipelineExtras)

- (id<MTLFunctionHandle> _Nullable)functionHandleWithBinaryFunction: (id<MTL4BinaryFunction> _Nonnull)a0
{
	return nil;
}

- (id<MTLFunctionHandle> _Nullable)functionHandleWithName: (NSString * _Nonnull)a0
{
	return nil;
}

- (id<MTLComputePipelineState> _Nullable)newComputePipelineStateWithBinaryFunctions: (NSArray<id<MTL4BinaryFunction>> * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (MTLComputePipelineReflection * _Nullable)reflection
{
	return nil;
}

- (MTLShaderValidation)shaderValidation
{
	return static_cast<MTLShaderValidation>(0);
}

@end

#endif // DARLING_METAL_ENABLED
