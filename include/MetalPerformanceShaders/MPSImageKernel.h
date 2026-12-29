// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImageKernel_h
#define MPSImageKernel_h

#import <MetalPerformanceShaders/MPSKernel.h>
#import <MetalPerformanceShaders/MPSImage.h>

NS_ASSUME_NONNULL_BEGIN

typedef id<MTLTexture> (^MPSCopyAllocator)(MPSKernel *filter, id<MTLCommandBuffer> commandBuffer,
                                           id<MTLTexture> sourceTexture) NS_RETURNS_RETAINED;

API_AVAILABLE(macos(10.13), ios(9.0), tvos(9.0))
@interface MPSUnaryImageKernel : MPSKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

@property (nonatomic) MTLRegion clipRect;
@property (nonatomic) MPSOffset offset;
@property (nonatomic) MPSImageEdgeMode edgeMode;

- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                sourceTexture: (id<MTLTexture>)sourceTexture
           destinationTexture: (id<MTLTexture>)destinationTexture;

- (BOOL)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
               inPlaceTexture: (id<MTLTexture> _Nonnull __strong * _Nonnull)texture
        fallbackCopyAllocator: (nullable MPSCopyAllocator)copyAllocator;

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
            destinationImage:(MPSImage *)destinationImage;
- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)destinationSize;

@end

API_AVAILABLE(macos(10.13), ios(9.0), tvos(9.0))
@interface MPSBinaryImageKernel : MPSKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

@property (nonatomic) MPSOffset primaryOffset;
@property (nonatomic) MPSOffset secondaryOffset;
@property (nonatomic) MPSImageEdgeMode primaryEdgeMode;
@property (nonatomic) MPSImageEdgeMode secondaryEdgeMode;
@property (nonatomic) MTLRegion clipRect;

- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
               primaryTexture: (id<MTLTexture>)primaryTexture
             secondaryTexture: (id<MTLTexture>)secondaryTexture
           destinationTexture: (id<MTLTexture>)destinationTexture;

- (BOOL)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
        inPlacePrimaryTexture: (id<MTLTexture> _Nonnull __strong * _Nonnull)inPlacePrimaryTexture
             secondaryTexture: (id<MTLTexture>)secondaryTexture
        fallbackCopyAllocator: (nullable MPSCopyAllocator)copyAllocator;

- (BOOL)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
               primaryTexture: (id<MTLTexture>)primaryTexture
      inPlaceSecondaryTexture: (id<MTLTexture> _Nonnull __strong * _Nonnull)inPlaceSecondaryTexture
        fallbackCopyAllocator: (nullable MPSCopyAllocator)copyAllocator;

- (MPSRegion)primarySourceRegionForDestinationSize: (MTLSize)destinationSize;
- (MPSRegion)secondarySourceRegionForDestinationSize: (MTLSize)destinationSize;

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primaryImage:(MPSImage *)primaryImage
              secondaryImage:(MPSImage *)secondaryImage destinationImage:(MPSImage *)destinationImage;

@end

NS_ASSUME_NONNULL_END
#endif
