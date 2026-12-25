// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLTextureInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLTextureInternal (TextureExtras)

- (MTLTextureCompressionType)compressionType
{
	return static_cast<MTLTextureCompressionType>(0);
}

- (NSUInteger)firstMipmapInTail
{
	return static_cast<NSUInteger>(0);
}

- (BOOL)isSparse
{
	return NO;
}

- (id<MTLTexture> _Nullable)newRemoteTextureViewForDevice: (id<MTLDevice> _Nonnull)a0
{
	return nil;
}

- (id<MTLTexture>)remoteStorageTexture
{
	return nil;
}

- (MTLTextureSparseTier)sparseTextureTier
{
	return static_cast<MTLTextureSparseTier>(0);
}

- (NSUInteger)tailSizeInBytes
{
	return static_cast<NSUInteger>(0);
}

- (id<MTLResource> _Nullable)rootResource
{
	id<MTLTexture> texture = self;
	while (texture.parentTexture != nil) {
		texture = texture.parentTexture;
	}
	return texture.buffer != nil ? static_cast<id<MTLResource>>(texture.buffer) : (texture != self ? texture : nil);
}

- (id<MTLTexture> _Nullable)newTextureViewWithDescriptor: (MTLTextureViewDescriptor * _Nonnull)a0
{
	return [self newTextureViewWithPixelFormat: a0.pixelFormat
	                              textureType: a0.textureType
	                                   levels: a0.levelRange
	                                   slices: a0.sliceRange
	                                  swizzle: a0.swizzle];
}

@end

#endif // DARLING_METAL_ENABLED
