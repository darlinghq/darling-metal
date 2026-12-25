// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLLibraryInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLLibraryInternal (LibraryExtras)

- (void)newIntersectionFunctionWithDescriptor: (MTLIntersectionFunctionDescriptor * _Nonnull)a0 completionHandler: (void (^ _Nonnull)(id<MTLFunction> _Nullable, NSError * _Nullable))a1
{
	if (a1) {
		a1(nil, unsupported());
	}
}

- (id<MTLFunction> _Nullable)newIntersectionFunctionWithDescriptor: (MTLIntersectionFunctionDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1
{
	if (a1 != NULL) {
		*a1 = unsupported();
	}
	return nil;
}

- (MTLFunctionReflection * _Nullable)reflectionForFunctionWithName: (NSString * _Nonnull)a0
{
	return nil;
}

@end

#endif // DARLING_METAL_ENABLED
