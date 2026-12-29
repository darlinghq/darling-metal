// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImageEDLines_h
#define MPSImageEDLines_h

#import <MetalPerformanceShaders/MPSKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.15.4), ios(13.2), tvos(13.2))
@interface MPSImageEDLines : MPSKernel

@property (nonatomic) MTLRegion clipRectSource;
@property (nonatomic, readonly) float gaussianSigma;
@property (nonatomic) unsigned short minLineLength;
@property (nonatomic) NSUInteger maxLines;
@property (nonatomic) unsigned short detailRatio;
@property (nonatomic) float gradientThreshold;
@property (nonatomic) float lineErrorThreshold;
@property (nonatomic) float mergeLocalityThreshold;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                   gaussianSigma:(float)gaussianSigma
                    minLineLength:(unsigned short)minLineLength
                         maxLines:(NSUInteger)maxLines
                      detailRatio:(unsigned short)detailRatio
                 gradientThreshold:(float)gradientThreshold
                 lineErrorThreshold:(float)lineErrorThreshold
             mergeLocalityThreshold:(float)mergeLocalityThreshold NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)source
           destinationTexture:(nullable id<MTLTexture>)destination
               endpointBuffer:(id<MTLBuffer>)endpointBuffer
               endpointOffset:(NSUInteger)endpointOffset;

@end

NS_ASSUME_NONNULL_END
#endif
