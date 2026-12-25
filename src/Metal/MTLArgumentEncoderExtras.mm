// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLArgumentEncoderInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLArgumentEncoderInternal (ArgumentEncoderExtras)

- (void)setComputePipelineStates: (id<MTLComputePipelineState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	for (NSUInteger i = 0; i < a1.length; ++i) {
		[self setComputePipelineState: a0[i] atIndex: a1.location + i];
	}
}

- (void)setDepthStencilState: (id<MTLDepthStencilState> _Nullable)a0 atIndex: (NSUInteger)a1
{
	[NSException raise: NSInvalidArgumentException format: @"MTLArgumentEncoder: no depth and stencil state at index %lu", (unsigned long)a1];
}

- (void)setDepthStencilStates: (id<MTLDepthStencilState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	for (NSUInteger i = 0; i < a1.length; ++i) {
		[self setDepthStencilState: a0[i] atIndex: a1.location + i];
	}
}

- (void)setVisibleFunctionTables: (id<MTLVisibleFunctionTable>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	for (NSUInteger i = 0; i < a1.length; ++i) {
		[self setVisibleFunctionTable: a0[i] atIndex: a1.location + i];
	}
}

- (void)setVisibleFunctionTable: (id<MTLVisibleFunctionTable> _Nullable)a0 atIndex: (NSUInteger)a1
{
	[NSException raise: NSInvalidArgumentException format: @"MTLArgumentEncoder: no visible function table at index %lu", (unsigned long)a1];
}

- (void)setAccelerationStructure: (id<MTLAccelerationStructure> _Nullable)a0 atIndex: (NSUInteger)a1
{
	// no acceleration structure can be made, so only nil can arrive here
}

- (void)setIntersectionFunctionTable: (id<MTLIntersectionFunctionTable> _Nullable)a0 atIndex: (NSUInteger)a1
{
	// no intersection function table can be made, so only nil can arrive here
}

- (void)setIntersectionFunctionTables: (id<MTLIntersectionFunctionTable>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	// no intersection function table can be made, so only nil can arrive here
}

@end

#endif // DARLING_METAL_ENABLED
