// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImageThreshold_h
#define MPSImageThreshold_h

#import <MetalPerformanceShaders/MPSImageKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageThresholdBinary : MPSUnaryImageKernel

@property (nonatomic, readonly) float thresholdValue;
@property (nonatomic, readonly) float maximumValue;
@property (nonatomic, readonly) const float *transform;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                  thresholdValue:(float)thresholdValue
                    maximumValue:(float)maximumValue
         linearGrayColorTransform:(nullable const float *)transform NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageThresholdBinaryInverse : MPSUnaryImageKernel

@property (nonatomic, readonly) float thresholdValue;
@property (nonatomic, readonly) float maximumValue;
@property (nonatomic, readonly) const float *transform;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                  thresholdValue:(float)thresholdValue
                    maximumValue:(float)maximumValue
         linearGrayColorTransform:(nullable const float *)transform NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageThresholdToZero : MPSUnaryImageKernel

@property (nonatomic, readonly) float thresholdValue;
@property (nonatomic, readonly) const float *transform;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                  thresholdValue:(float)thresholdValue
         linearGrayColorTransform:(nullable const float *)transform NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageThresholdToZeroInverse : MPSUnaryImageKernel

@property (nonatomic, readonly) float thresholdValue;
@property (nonatomic, readonly) const float *transform;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                  thresholdValue:(float)thresholdValue
         linearGrayColorTransform:(nullable const float *)transform NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageThresholdTruncate : MPSUnaryImageKernel

@property (nonatomic, readonly) float thresholdValue;
@property (nonatomic, readonly) const float *transform;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                  thresholdValue:(float)thresholdValue
         linearGrayColorTransform:(nullable const float *)transform NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
#endif
