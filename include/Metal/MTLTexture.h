// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLTEXTURE_H_
#define _METAL_MTLTEXTURE_H_

#import <Foundation/Foundation.h>
#import <Metal/MTLAPITypes.h>
#import <IOSurface/IOSurfaceRef.h>

#import <Metal/MTLDefines.h>
#import <Metal/MTLResource.h>
#import <Metal/MTLTypes.h>
#import <Metal/MTLPixelFormat.h>

typedef NS_ENUM(NSUInteger, MTLTextureType) {
	MTLTextureType1D = 0,
	MTLTextureType1DArray = 1,
	MTLTextureType2D = 2,
	MTLTextureType2DArray = 3,
	MTLTextureType2DMultisample = 4,
	MTLTextureTypeCube = 5,
	MTLTextureTypeCubeArray = 6,
	MTLTextureType3D = 7,
	MTLTextureType2DMultisampleArray = 8,
	MTLTextureTypeTextureBuffer = 9,
};

typedef NS_ENUM(uint8, MTLTextureSwizzle) {
	MTLTextureSwizzleZero = 0,
	MTLTextureSwizzleOne = 1,
	MTLTextureSwizzleRed = 2,
	MTLTextureSwizzleGreen = 3,
	MTLTextureSwizzleBlue = 4,
	MTLTextureSwizzleAlpha = 5,
};

typedef NS_OPTIONS(NSUInteger, MTLTextureUsage) {
	MTLTextureUsageUnknown = 0,
	MTLTextureUsageShaderRead = 1 << 0,
	MTLTextureUsageShaderWrite = 1 << 1,
	MTLTextureUsageRenderTarget = 1 << 2,
	MTLTextureUsagePixelFormatView = 1 << 4,
	MTLTextureUsageShaderAtomic API_AVAILABLE(macos(14.0), ios(17.0), tvos(17.0)) = 1 << 5,
};

typedef struct MTLTextureSwizzleChannels {
	MTLTextureSwizzle red;
	MTLTextureSwizzle green;
	MTLTextureSwizzle blue;
	MTLTextureSwizzle alpha;
} MTLTextureSwizzleChannels API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));

NS_INLINE
API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
MTLTextureSwizzleChannels MTLTextureSwizzleChannelsMake(MTLTextureSwizzle red, MTLTextureSwizzle green, MTLTextureSwizzle blue, MTLTextureSwizzle alpha) {
	MTLTextureSwizzleChannels channels = { red, green, blue, alpha };
	return channels;
};

#define MTLTextureSwizzleChannelsDefault MTLTextureSwizzleChannelsMake(MTLTextureSwizzleRed, MTLTextureSwizzleGreen, MTLTextureSwizzleBlue, MTLTextureSwizzleAlpha)

@protocol MTLBuffer;
@protocol MTLDevice;

MTL_EXPORT
@interface MTLSharedTextureHandle : NSObject <NSSecureCoding>

@property(readonly, nonatomic) id<MTLDevice> device;
@property(nullable, readonly, nonatomic) NSString* label;

@end

@protocol MTLResource;
@class MTLTextureViewDescriptor;

@protocol MTLTexture <MTLResource>

@property(readonly) MTLTextureType textureType;
@property(readonly) MTLPixelFormat pixelFormat;
@property(readonly) NSUInteger width;
@property(readonly) NSUInteger height;
@property(readonly) NSUInteger depth;
@property(readonly) NSUInteger mipmapLevelCount;
@property(readonly) NSUInteger arrayLength;
@property(readonly) NSUInteger sampleCount;
@property(readonly, getter=isFramebufferOnly) BOOL framebufferOnly;
@property(readonly) MTLTextureUsage usage;
@property(readonly) BOOL allowGPUOptimizedContents;
@property(readonly, getter=isShareable) BOOL shareable;
@property(readonly, nonatomic) MTLTextureSwizzleChannels swizzle;
@property(readonly) IOSurfaceRef iosurface;
@property(readonly) NSUInteger iosurfacePlane;
@property(readonly) MTLResourceID gpuResourceID;

// The buffer a texture made with -[MTLBuffer newTextureWithDescriptor:offset:bytesPerRow:] reads its rows from, where
// they start and how far apart they are; nil and 0 for any other texture.
@property(nullable, readonly) id<MTLBuffer> buffer;
@property(readonly) NSUInteger bufferOffset;
@property(readonly) NSUInteger bufferBytesPerRow;

// For a view, the texture it was made from and the first level and slice of it that the view starts at; nil and 0
// for a texture that is not a view.
@property(nullable, readonly) id<MTLTexture> parentTexture;
@property(readonly) NSUInteger parentRelativeLevel;
@property(readonly) NSUInteger parentRelativeSlice;

- (nullable MTLSharedTextureHandle*)newSharedTextureHandle;

- (id<MTLTexture>)newTextureViewWithPixelFormat: (MTLPixelFormat)pixelFormat;

- (nullable id<MTLTexture>)newTextureViewWithPixelFormat: (MTLPixelFormat)pixelFormat
                                             textureType: (MTLTextureType)textureType
                                                  levels: (NSRange)levelRange
                                                  slices: (NSRange)sliceRange NS_REFINED_FOR_SWIFT;

- (id<MTLTexture>)newTextureViewWithPixelFormat: (MTLPixelFormat)pixelFormat
                                    textureType: (MTLTextureType)textureType
                                         levels: (NSRange)levelRange
                                         slices: (NSRange)sliceRange
                                        swizzle: (MTLTextureSwizzleChannels)swizzle;

- (void)replaceRegion: (MTLRegion)region
          mipmapLevel: (NSUInteger)level
            withBytes: (const void*)pixelBytes
          bytesPerRow: (NSUInteger)bytesPerRow;

- (void)replaceRegion: (MTLRegion)region
          mipmapLevel: (NSUInteger)level
                slice: (NSUInteger)slice
            withBytes: (const void*)pixelBytes
          bytesPerRow: (NSUInteger)bytesPerRow
        bytesPerImage: (NSUInteger)bytesPerImage;

- (void)getBytes: (void*)pixelBytes
     bytesPerRow: (NSUInteger)bytesPerRow
      fromRegion: (MTLRegion)region
     mipmapLevel: (NSUInteger)level;

- (void)getBytes: (void*)pixelBytes
     bytesPerRow: (NSUInteger)bytesPerRow
   bytesPerImage: (NSUInteger)bytesPerImage
      fromRegion: (MTLRegion)region
     mipmapLevel: (NSUInteger)level
           slice: (NSUInteger)slice;

- (MTLTextureCompressionType)compressionType;
- (NSUInteger)firstMipmapInTail;
- (BOOL)isSparse;
- (id<MTLTexture> _Nullable)newRemoteTextureViewForDevice: (id<MTLDevice> _Nonnull)a0;
- (id<MTLTexture>)remoteStorageTexture;
- (MTLTextureSparseTier)sparseTextureTier;
- (NSUInteger)tailSizeInBytes;
- (id<MTLResource> _Nullable)rootResource;
- (id<MTLTexture> _Nullable)newTextureViewWithDescriptor: (MTLTextureViewDescriptor * _Nonnull)a0;
@end

#endif // _METAL_MTLTEXTURE_H_
