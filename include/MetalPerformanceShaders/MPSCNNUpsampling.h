// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNUpsampling_h
#define MPSCNNUpsampling_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNUpsampling : MPSCNNKernel

@property (nonatomic, readonly) double scaleFactorX;
@property (nonatomic, readonly) double scaleFactorY;
@property (nonatomic, readonly) BOOL alignCorners;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNUpsamplingGradient : MPSCNNGradientKernel

@property (nonatomic, readonly) double scaleFactorX;
@property (nonatomic, readonly) double scaleFactorY;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNUpsamplingBilinear : MPSCNNUpsampling

- (instancetype)initWithDevice:(id<MTLDevice>)device
    integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY
    alignCorners:(BOOL)alignCorners NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNUpsamplingBilinearGradient : MPSCNNUpsamplingGradient

- (instancetype)initWithDevice:(id<MTLDevice>)device
    integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNUpsamplingNearest : MPSCNNUpsampling

- (instancetype)initWithDevice:(id<MTLDevice>)device
    integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNUpsamplingNearestGradient : MPSCNNUpsamplingGradient

- (instancetype)initWithDevice:(id<MTLDevice>)device
    integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END
#endif
