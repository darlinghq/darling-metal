// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixRandom_h
#define MPSMatrixRandom_h

#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSMatrixTypes.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, MPSMatrixRandomDistribution) {
    MPSMatrixRandomDistributionDefault NS_SWIFT_NAME(default) = 1U,
    MPSMatrixRandomDistributionUniform NS_SWIFT_NAME(uniform) = 2U,
    MPSMatrixRandomDistributionNormal NS_SWIFT_NAME(normal) = 3U,
};

API_AVAILABLE(macos(10.15), ios(13), macCatalyst(13.0), tvos(13))
@interface MPSMatrixRandomDistributionDescriptor : NSObject <NSCopying> {
#if !__OBJC2__
    void *_private;
#endif
}
@property (nonatomic) MPSMatrixRandomDistribution distributionType;
@property (nonatomic) float minimum;
@property (nonatomic) float maximum;
@property (nonatomic) float mean;
@property (nonatomic) float standardDeviation;

+ (MPSMatrixRandomDistributionDescriptor *)defaultDistributionDescriptor;
+ (MPSMatrixRandomDistributionDescriptor *)uniformDistributionDescriptorWithMinimum:(float)minimum maximum:(float)maximum;
+ (MPSMatrixRandomDistributionDescriptor *)normalDistributionDescriptorWithMean:(float)mean standardDeviation:(float)standardDeviation
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
+ (MPSMatrixRandomDistributionDescriptor *)normalDistributionDescriptorWithMean:(float)mean standardDeviation:(float)standardDeviation
                                                                         minimum:(float)minimum maximum:(float)maximum
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
@end

API_AVAILABLE(macos(10.15), ios(13), macCatalyst(13.0), tvos(13))
@interface MPSMatrixRandom : MPSKernel
@property (nonatomic, readonly) MPSDataType destinationDataType;
@property (nonatomic, readonly) MPSMatrixRandomDistribution distributionType;
@property (nonatomic) NSUInteger batchStart;
@property (nonatomic) NSUInteger batchSize;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer destinationVector:(MPSVector *)destinationVector
    NS_SWIFT_NAME(encode(commandBuffer:destinationVector:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer destinationMatrix:(MPSMatrix *)destinationMatrix
    NS_SWIFT_NAME(encode(commandBuffer:destinationMatrix:));
@end

API_AVAILABLE(macos(10.15), ios(13), macCatalyst(13.0), tvos(13))
@interface MPSMatrixRandomMTGP32 : MPSMatrixRandom
- (instancetype)initWithDevice:(id<MTLDevice>)device;
- (instancetype)initWithDevice:(id<MTLDevice>)device destinationDataType:(MPSDataType)destinationDataType seed:(NSUInteger)seed;
- (instancetype)initWithDevice:(id<MTLDevice>)device destinationDataType:(MPSDataType)destinationDataType seed:(NSUInteger)seed
           distributionDescriptor:(MPSMatrixRandomDistributionDescriptor *)distributionDescriptor NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)synchronizeStateOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;
@end

API_AVAILABLE(macos(10.15), ios(13), macCatalyst(13.0), tvos(13))
@interface MPSMatrixRandomPhilox : MPSMatrixRandom
- (instancetype)initWithDevice:(id<MTLDevice>)device;
- (instancetype)initWithDevice:(id<MTLDevice>)device destinationDataType:(MPSDataType)destinationDataType seed:(NSUInteger)seed;
- (instancetype)initWithDevice:(id<MTLDevice>)device destinationDataType:(MPSDataType)destinationDataType seed:(NSUInteger)seed
           distributionDescriptor:(MPSMatrixRandomDistributionDescriptor *)distributionDescriptor NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
@end

NS_ASSUME_NONNULL_END
#endif
