// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLBinaryArchiveInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLBinaryArchiveInternal (BinaryArchiveExtras)

- (BOOL)addFunctionWithDescriptor: (MTLFunctionDescriptor * _Nonnull)a0 library: (id<MTLLibrary> _Nonnull)a1 error: (NSError * _Nullable * _Nullable)a2
{
	if (a2 != NULL) {
		*a2 = unsupported();
	}
	return NO;
}

- (BOOL)addLibraryWithDescriptor: (MTLStitchedLibraryDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return NO;
}

- (BOOL)addMeshRenderPipelineFunctionsWithDescriptor: (MTLMeshRenderPipelineDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return NO;
}

- (BOOL)addTileRenderPipelineFunctionsWithDescriptor: (MTLTileRenderPipelineDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return NO;
}

@end

#endif // DARLING_METAL_ENABLED
