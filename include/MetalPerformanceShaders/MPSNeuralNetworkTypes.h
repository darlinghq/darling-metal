// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNeuralNetworkTypes_h
#define MPSNeuralNetworkTypes_h

#import <MetalPerformanceShaders/MPSState.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, MPSCNNConvolutionFlags) {
    MPSCNNConvolutionFlagsNone = 0,
};

typedef NS_ENUM(NSUInteger, MPSCNNBinaryConvolutionFlags) {
    MPSCNNBinaryConvolutionFlagsNone = 0,
    MPSCNNBinaryConvolutionFlagsUseBetaScaling = 1UL << 0,
};

typedef NS_ENUM(NSUInteger, MPSCNNBinaryConvolutionType) {
    MPSCNNBinaryConvolutionTypeBinaryWeights = 0,
    MPSCNNBinaryConvolutionTypeXNOR,
    MPSCNNBinaryConvolutionTypeAND,
};

typedef NS_OPTIONS(NSUInteger, MPSNNConvolutionAccumulatorPrecisionOption) {
    MPSNNConvolutionAccumulatorPrecisionOptionHalf = 0,
    MPSNNConvolutionAccumulatorPrecisionOptionFloat = 1UL << 0,
};

typedef NS_OPTIONS(NSUInteger, MPSNNTrainingStyle) {
    MPSNNTrainingStyleUpdateDeviceNone NS_SWIFT_NAME(UpdateDeviceNone) = 0,
    MPSNNTrainingStyleUpdateDeviceCPU = 1,
    MPSNNTrainingStyleUpdateDeviceGPU = 2,
};

typedef NS_OPTIONS(NSUInteger, MPSCNNBatchNormalizationFlags) {
    MPSCNNBatchNormalizationFlagsDefault NS_SWIFT_NAME(Default) = 0,
    MPSCNNBatchNormalizationFlagsCalculateStatisticsAutomatic NS_SWIFT_NAME(CalculateStatisticsAutomatic) = MPSCNNBatchNormalizationFlagsDefault,
    MPSCNNBatchNormalizationFlagsCalculateStatisticsAlways = 1,
    MPSCNNBatchNormalizationFlagsCalculateStatisticsNever = 2,
    MPSCNNBatchNormalizationFlagsCalculateStatisticsMask = 3,
};

typedef NS_OPTIONS(NSUInteger, MPSNNPaddingMethod) {
    MPSNNPaddingMethodAlignCentered = 0,
    MPSNNPaddingMethodAlignTopLeft = 1,
    MPSNNPaddingMethodAlignBottomRight = 2,
    MPSNNPaddingMethodAlign_reserved = 3,
    MPSNNPaddingMethodAlignMask = MPSNNPaddingMethodAlign_reserved,
    MPSNNPaddingMethodAddRemainderToTopLeft = 0UL << 2,
    MPSNNPaddingMethodAddRemainderToTopRight = 1UL << 2,
    MPSNNPaddingMethodAddRemainderToBottomLeft = 2UL << 2,
    MPSNNPaddingMethodAddRemainderToBottomRight = 3UL << 2,
    MPSNNPaddingMethodAddRemainderToMask = MPSNNPaddingMethodAddRemainderToBottomRight,
    MPSNNPaddingMethodSizeValidOnly = 0,
    MPSNNPaddingMethodSizeSame = 1UL << 4,
    MPSNNPaddingMethodSizeFull = 2UL << 4,
    MPSNNPaddingMethodSize_reserved = 3UL << 4,
    MPSNNPaddingMethodCustomWhitelistForNodeFusion = 1UL << 13,
    MPSNNPaddingMethodCustomAllowForNodeFusion = MPSNNPaddingMethodCustomWhitelistForNodeFusion,
    MPSNNPaddingMethodCustom = 1UL << 14,
    MPSNNPaddingMethodSizeMask = 0x7f0,
    MPSNNPaddingMethodExcludeEdges = 1UL << 15,
};

@protocol MPSImageSizeEncodingState <NSObject>
@property (nonatomic, readonly) NSUInteger sourceWidth;
@property (nonatomic, readonly) NSUInteger sourceHeight;
@end

@protocol MPSNNPadding <NSObject>
- (MPSNNPaddingMethod)paddingMethod;
@optional
- (NSString *)label;
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)sourceImages
    sourceStates:(nullable NSArray<MPSState *> *)sourceStates forKernel:(MPSKernel *)kernel
    suggestedDescriptor:(MPSImageDescriptor *)descriptor;
- (nullable instancetype)inverse API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSNNDefaultPadding : NSObject <MPSNNPadding, NSSecureCoding> {
    MPSNNPaddingMethod _paddingMethod;
    BOOL _clampAveragePooling;
}
+ (instancetype)paddingWithMethod:(MPSNNPaddingMethod)method;
+ (instancetype)paddingForTensorflowAveragePooling API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
+ (instancetype)paddingForTensorflowAveragePoolingValidOnly API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (NSString *)label;
@end

NS_ASSUME_NONNULL_END
#endif
