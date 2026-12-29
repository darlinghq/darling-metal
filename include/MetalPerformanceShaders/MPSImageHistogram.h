// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImageHistogram_h
#define MPSImageHistogram_h

#import <MetalPerformanceShaders/MPSImageKernel.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    NSUInteger numberOfHistogramEntries;
    BOOL histogramForAlpha;
    vector_float4 minPixelValue;
    vector_float4 maxPixelValue;
} MPSImageHistogramInfo;

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageHistogram : MPSKernel

@property (nonatomic) MTLRegion clipRectSource;
@property (nonatomic) BOOL zeroHistogram;
@property (nonatomic) vector_float4 minPixelThresholdValue;
@property (nonatomic, readonly) MPSImageHistogramInfo histogramInfo;

- (instancetype)initWithDevice:(id<MTLDevice>)device histogramInfo:(const MPSImageHistogramInfo *)histogramInfo NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)source
                    histogram:(id<MTLBuffer>)histogram
               histogramOffset:(NSUInteger)histogramOffset;
- (size_t)histogramSizeForSourceFormat:(MTLPixelFormat)sourceFormat;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageNormalizedHistogram : MPSKernel

@property (nonatomic) MTLRegion clipRectSource;
@property (nonatomic) BOOL zeroHistogram;
@property (nonatomic, readonly) MPSImageHistogramInfo histogramInfo;

- (instancetype)initWithDevice:(id<MTLDevice>)device histogramInfo:(const MPSImageHistogramInfo *)histogramInfo NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)source
                minmaxTexture:(id<MTLTexture>)minmaxTexture
                    histogram:(id<MTLBuffer>)histogram
               histogramOffset:(NSUInteger)histogramOffset;
- (size_t)histogramSizeForSourceFormat:(MTLPixelFormat)sourceFormat;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageHistogramEqualization : MPSUnaryImageKernel

@property (nonatomic, readonly) MPSImageHistogramInfo histogramInfo;

- (instancetype)initWithDevice:(id<MTLDevice>)device histogramInfo:(const MPSImageHistogramInfo *)histogramInfo NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

- (void)encodeTransformToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                          sourceTexture:(id<MTLTexture>)source

                              histogram:(id<MTLBuffer>)histogram
                         histogramOffset:(NSUInteger)histogramOffset;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageHistogramSpecification : MPSUnaryImageKernel

@property (nonatomic, readonly) MPSImageHistogramInfo histogramInfo;

- (instancetype)initWithDevice:(id<MTLDevice>)device histogramInfo:(const MPSImageHistogramInfo *)histogramInfo NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

- (void)encodeTransformToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                          sourceTexture:(id<MTLTexture>)source

                        sourceHistogram:(id<MTLBuffer>)sourceHistogram
                  sourceHistogramOffset:(NSUInteger)sourceHistogramOffset
                       desiredHistogram:(id<MTLBuffer>)desiredHistogram
                 desiredHistogramOffset:(NSUInteger)desiredHistogramOffset;

@end

NS_ASSUME_NONNULL_END
#endif
