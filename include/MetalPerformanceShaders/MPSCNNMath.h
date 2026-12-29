// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNMath_h
#define MPSCNNMath_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, MPSNNComparisonType) {
    MPSNNComparisonTypeEqual NS_SWIFT_NAME(equal) = 0,
    MPSNNComparisonTypeNotEqual NS_SWIFT_NAME(notEqual) = 1,
    MPSNNComparisonTypeLess = 2,
    MPSNNComparisonTypeLessOrEqual = 3,
    MPSNNComparisonTypeGreater = 4,
    MPSNNComparisonTypeGreaterOrEqual = 5,
};

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNArithmeticGradientState : MPSNNBinaryGradientState

- (instancetype)init NS_UNAVAILABLE;

@end

typedef NSArray<MPSCNNArithmeticGradientState *> MPSCNNArithmeticGradientStateBatch;

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNArithmetic : MPSCNNBinaryKernel

@property (nonatomic) float primaryScale;
@property (nonatomic) float secondaryScale;
@property (nonatomic) float bias;
@property (nonatomic) float minimumValue;
@property (nonatomic) float maximumValue;
@property (nonatomic) NSUInteger primaryStrideInFeatureChannels;
@property (nonatomic) NSUInteger secondaryStrideInFeatureChannels;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primaryImage:(MPSImage *)primaryImage
    secondaryImage:(MPSImage *)secondaryImage destinationState:(MPSCNNArithmeticGradientState *)destinationState
    destinationImage:(MPSImage *)destinationImage
    NS_SWIFT_NAME(encode(commandBuffer:primaryImage:secondaryImage:destinationState:destinationImage:));
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primaryImages:(MPSImageBatch *)primaryImages
    secondaryImages:(MPSImageBatch *)secondaryImages destinationStates:(MPSCNNArithmeticGradientStateBatch *)destinationStates
    destinationImages:(MPSImageBatch *)destinationImages
    NS_SWIFT_NAME(encodeBatch(commandBuffer:primaryImages:secondaryImages:destinationStates:destinationImages:));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNAdd : MPSCNNArithmetic

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNSubtract : MPSCNNArithmetic

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNMultiply : MPSCNNArithmetic

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNDivide : MPSCNNArithmetic

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNArithmeticGradient : MPSCNNGradientKernel

@property (nonatomic) float primaryScale;
@property (nonatomic) float secondaryScale;
@property (nonatomic) float bias;
@property (nonatomic) float minimumValue;
@property (nonatomic) float maximumValue;
@property (nonatomic) NSUInteger secondaryStrideInFeatureChannels;
@property (nonatomic, readonly) BOOL isSecondarySourceFilter;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device isSecondarySourceFilter:(BOOL)isSecondarySourceFilter NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNAddGradient : MPSCNNArithmeticGradient

- (instancetype)initWithDevice:(id<MTLDevice>)device isSecondarySourceFilter:(BOOL)isSecondarySourceFilter NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNSubtractGradient : MPSCNNArithmeticGradient

- (instancetype)initWithDevice:(id<MTLDevice>)device isSecondarySourceFilter:(BOOL)isSecondarySourceFilter NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNMultiplyGradient : MPSCNNArithmeticGradient

- (instancetype)initWithDevice:(id<MTLDevice>)device isSecondarySourceFilter:(BOOL)isSecondarySourceFilter NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNCompare : MPSCNNArithmetic

@property (nonatomic) MPSNNComparisonType comparisonType;
@property (nonatomic) float threshold;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END

#endif
