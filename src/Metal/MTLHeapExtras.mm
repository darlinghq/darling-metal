// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLHeapInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLHeapInternal (HeapExtras)

- (id<MTLAccelerationStructure> _Nullable)newAccelerationStructureWithDescriptor: (MTLAccelerationStructureDescriptor * _Nonnull)a0
{
	return nil;
}

- (id<MTLAccelerationStructure> _Nullable)newAccelerationStructureWithDescriptor: (MTLAccelerationStructureDescriptor * _Nonnull)a0 offset: (NSUInteger)a1
{
	return nil;
}

- (id<MTLAccelerationStructure> _Nullable)newAccelerationStructureWithSize: (NSUInteger)a0
{
	return nil;
}

- (id<MTLAccelerationStructure> _Nullable)newAccelerationStructureWithSize: (NSUInteger)a0 offset: (NSUInteger)a1
{
	return nil;
}

@end

#endif // DARLING_METAL_ENABLED
