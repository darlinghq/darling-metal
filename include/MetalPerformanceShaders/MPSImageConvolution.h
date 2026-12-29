// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImageConvolution_h
#define MPSImageConvolution_h

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageConvolution : MPSUnaryImageKernel

@property (nonatomic, readonly) NSUInteger kernelHeight;
@property (nonatomic, readonly) NSUInteger kernelWidth;
@property (nonatomic) float bias;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                   kernelWidth:(NSUInteger)kernelWidth
                  kernelHeight:(NSUInteger)kernelHeight
                       weights:(const float *)kernelWeights NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageLaplacian : MPSUnaryImageKernel

@property (nonatomic) float bias;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageSobel : MPSUnaryImageKernel

@property (nonatomic, readonly) const float *colorTransform;

- (instancetype)initWithDevice:(id<MTLDevice>)device;
- (instancetype)initWithDevice:(id<MTLDevice>)device
       linearGrayColorTransform:(const float *)transform NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(11.0), ios(14.0), tvos(14.0))
@interface MPSImageCanny : MPSUnaryImageKernel

@property (nonatomic, readonly) const float *colorTransform;
@property (nonatomic, readonly) float sigma;
@property (nonatomic) float highThreshold;
@property (nonatomic) float lowThreshold;
@property (nonatomic) BOOL useFastMode;

- (instancetype)initWithDevice:(id<MTLDevice>)device;
- (instancetype)initWithDevice:(id<MTLDevice>)device
      linearToGrayScaleTransform:(const float *)transform
                          sigma:(float)sigma NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageLaplacianPyramid : MPSImagePyramid

@property (nonatomic, getter=getLaplacianBias, setter=setLaplacianBias:) float laplacianBias;
@property (nonatomic, getter=getLaplacianScale, setter=setLaplacianScale:) float laplacianScale;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageLaplacianPyramidAdd : MPSImageLaplacianPyramid
@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageLaplacianPyramidSubtract : MPSImageLaplacianPyramid
@end

NS_ASSUME_NONNULL_END
#endif
