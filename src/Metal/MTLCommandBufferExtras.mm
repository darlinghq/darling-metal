// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLCommandBufferInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLCommandBufferInternal (CommandBufferExtras)

- (id<MTLAccelerationStructureCommandEncoder> _Nullable)accelerationStructureCommandEncoder
{
	return nil;
}

- (id<MTLAccelerationStructureCommandEncoder> _Nonnull)accelerationStructureCommandEncoderWithDescriptor: (MTLAccelerationStructurePassDescriptor * _Nonnull)a0
{
	return nil;
}

- (id<MTLResourceStateCommandEncoder> _Nullable)resourceStateCommandEncoder
{
	return nil;
}

- (id<MTLResourceStateCommandEncoder> _Nullable)resourceStateCommandEncoderWithDescriptor: (MTLResourceStatePassDescriptor * _Nonnull)a0
{
	return nil;
}

@end

#endif // DARLING_METAL_ENABLED
