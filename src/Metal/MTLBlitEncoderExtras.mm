// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLBlitCommandEncoderInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLBlitCommandEncoderInternal (BlitEncoderExtras)

- (void)copyFromTensor: (id<MTLTensor> _Nonnull)a0 sourceOrigin: (MTLTensorExtents * _Nonnull)a1 sourceDimensions: (MTLTensorExtents * _Nonnull)a2 toTensor: (id<MTLTensor> _Nonnull)a3 destinationOrigin: (MTLTensorExtents * _Nonnull)a4 destinationDimensions: (MTLTensorExtents * _Nonnull)a5
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support tensors"];
}

- (void)getTextureAccessCounters: (id<MTLTexture> _Nonnull)a0 region: (MTLRegion)a1 mipLevel: (NSUInteger)a2 slice: (NSUInteger)a3 resetCounters: (BOOL)a4 countersBuffer: (id<MTLBuffer> _Nonnull)a5 countersBufferOffset: (NSUInteger)a6
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support sparse textures"];
}

- (void)resetTextureAccessCounters: (id<MTLTexture> _Nonnull)a0 region: (MTLRegion)a1 mipLevel: (NSUInteger)a2 slice: (NSUInteger)a3
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support sparse textures"];
}

@end

#endif // DARLING_METAL_ENABLED
