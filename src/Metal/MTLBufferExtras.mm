// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLBufferInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLBufferInternal (BufferExtras)

- (id<MTLBuffer> _Nullable)newRemoteBufferViewForDevice: (id<MTLDevice> _Nonnull)a0
{
	return nil;
}

- (id<MTLBuffer>)remoteStorageBuffer
{
	return nil;
}

- (MTLBufferSparseTier)sparseBufferTier
{
	return static_cast<MTLBufferSparseTier>(0);
}

- (id<MTLTensor> _Nullable)newTensorWithDescriptor: (MTLTensorDescriptor * _Nonnull)a0 offset: (NSUInteger)a1 error: (NSError * _Nullable * _Nullable)a2
{
	if (a2 != NULL) {
		*a2 = [NSError errorWithDomain: MTLTensorDomain code: MTLTensorErrorInternalError userInfo: nil];
	}
	return nil;
}

@end

#endif // DARLING_METAL_ENABLED
