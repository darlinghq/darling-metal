// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNBatchNormalization_h
#define MPSCNNBatchNormalization_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>
#import <MetalPerformanceShaders/MPSCNNNormalizationWeights.h>
#import <MetalPerformanceShaders/MPSCNNNeuron.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSCNNBatchNormalization, MPSCNNBatchNormalizationState;

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSCNNNormalizationMeanAndVarianceState : MPSState

@property (nonatomic, readonly) id<MTLBuffer> mean;
@property (nonatomic, readonly) id<MTLBuffer> variance;

- (instancetype)initWithMean:(id<MTLBuffer>)mean variance:(id<MTLBuffer>)variance;
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    numberOfFeatureChannels:(NSUInteger)numberOfFeatureChannels;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@protocol MPSCNNBatchNormalizationDataSource <NSObject, NSCopying>

- (NSUInteger)numberOfFeatureChannels;
- (nullable float *)gamma;
- (nullable float *)beta;
- (nullable float *)mean;
- (nullable float *)variance;
- (BOOL)load;
- (void)purge;
- (nullable NSString *)label;

@optional
- (nullable MPSCNNNormalizationGammaAndBetaState *)updateGammaAndBetaWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState;
- (nullable MPSCNNNormalizationMeanAndVarianceState *)updateMeanAndVarianceWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (BOOL)updateGammaAndBetaWithBatchNormalizationState:(MPSCNNBatchNormalizationState *)state;
- (BOOL)updateMeanAndVarianceWithBatchNormalizationState:(MPSCNNBatchNormalizationState *)state API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (float)epsilon;
- (void)encodeWithCoder:(NSCoder *)coder;
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
@property (class, readonly) BOOL supportsSecureCoding;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNBatchNormalization : MPSCNNKernel

@property (nonatomic, readonly) NSUInteger numberOfFeatureChannels;
@property (nonatomic) float epsilon;
@property (nonatomic, readonly, retain) id<MPSCNNBatchNormalizationDataSource> dataSource;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device dataSource:(id<MPSCNNBatchNormalizationDataSource>)dataSource;
- (instancetype)initWithDevice:(id<MTLDevice>)device dataSource:(id<MPSCNNBatchNormalizationDataSource>)dataSource
    fusedNeuronDescriptor:(nullable MPSNNNeuronDescriptor *)fusedNeuronDescriptor NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)reloadDataSource:(id<MPSCNNBatchNormalizationDataSource>)dataSource API_DEPRECATED("Use the separate weight and statistics reload methods", macos(10.13.4, 10.14), ios(11.3, 12.0), tvos(11.3, 12.0)) API_UNAVAILABLE(macCatalyst);
- (void)reloadGammaAndBetaFromDataSource API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (void)reloadMeanAndVarianceFromDataSource API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (void)reloadMeanAndVarianceWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    meanAndVarianceState:(MPSCNNNormalizationMeanAndVarianceState *)state API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState destinationImage:(MPSImage *)destinationImage;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImages
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState destinationImages:(MPSImageBatch *)destinationImages;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage destinationState:(MPSState *)destinationState destinationImage:(MPSImage *)destinationImage NS_UNAVAILABLE;
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage destinationState:(MPSState * _Nullable *)outState destinationStateIsTemporary:(BOOL)isTemporary NS_UNAVAILABLE;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImages destinationStates:(nullable MPSStateBatch *)destinationStates destinationImages:(MPSImageBatch *)destinationImages NS_UNAVAILABLE;
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImages destinationStates:(MPSStateBatch * _Nullable *)outStates destinationStateIsTemporary:(BOOL)isTemporary NS_UNAVAILABLE;
- (void)reloadGammaAndBetaWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    gammaAndBetaState:(MPSCNNNormalizationGammaAndBetaState *)gammaAndBetaState;
- (nullable MPSCNNBatchNormalizationState *)resultStateForSourceImage:(MPSImage *)sourceImage
    sourceStates:(NSArray<MPSState *> * _Nullable)sourceStates destinationImage:(MPSImage *)destinationImage;
- (nullable MPSCNNBatchNormalizationState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImage *)sourceImage sourceStates:(NSArray<MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNBatchNormalizationState : MPSNNGradientState

@property (nonatomic, readonly, retain) MPSCNNBatchNormalization *batchNormalization;

+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer textureDescriptor:(MTLTextureDescriptor *)descriptor NS_UNAVAILABLE;
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer bufferSize:(size_t)bufferSize NS_UNAVAILABLE;
- (instancetype)initWithResource:(nullable id<MTLResource>)resource NS_UNAVAILABLE;
- (void)reset;
- (nullable id<MTLBuffer>)gamma;
- (nullable id<MTLBuffer>)beta;
- (nullable id<MTLBuffer>)mean;
- (nullable id<MTLBuffer>)variance;
- (nullable id<MTLBuffer>)gradientForGamma;
- (nullable id<MTLBuffer>)gradientForBeta;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNBatchNormalizationGradient : MPSCNNGradientKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device fusedNeuronDescriptor:(nullable MPSNNNeuronDescriptor *)fusedNeuronDescriptor NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradient:(MPSImage *)sourceGradient sourceImage:(MPSImage *)sourceImage
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState destinationGradient:(MPSImage *)destinationGradient;
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradient:(MPSImage *)sourceGradient sourceImage:(MPSImage *)sourceImage
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradients:(MPSImageBatch *)sourceGradients sourceImages:(MPSImageBatch *)sourceImages
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState destinationGradients:(MPSImageBatch *)destinationGradients;
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradients:(MPSImageBatch *)sourceGradients sourceImages:(MPSImageBatch *)sourceImages
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState;
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImage:(MPSImage *)primaryImage secondaryImage:(MPSImage *)secondaryImage NS_UNAVAILABLE;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImage:(MPSImage *)primaryImage secondaryImage:(MPSImage *)secondaryImage destinationImage:(MPSImage *)destinationImage NS_UNAVAILABLE;
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImages:(MPSImageBatch *)primaryImages secondaryImages:(MPSImageBatch *)secondaryImages NS_UNAVAILABLE;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImages:(MPSImageBatch *)primaryImages secondaryImages:(MPSImageBatch *)secondaryImages destinationImages:(MPSImageBatch *)destinationImages NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNBatchNormalizationStatistics : MPSCNNKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImages
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage destinationImage:(MPSImage *)destinationImage NS_UNAVAILABLE;
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage NS_UNAVAILABLE;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImages destinationImages:(MPSImageBatch *)destinationImages NS_UNAVAILABLE;
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImages NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNBatchNormalizationStatisticsGradient : MPSCNNGradientKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device fusedNeuronDescriptor:(nullable MPSNNNeuronDescriptor *)fusedNeuronDescriptor NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradients:(MPSImageBatch *)sourceGradients sourceImages:(MPSImageBatch *)sourceImages
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradient:(MPSImage *)sourceGradient sourceImage:(MPSImage *)sourceImage
    gradientState:(MPSState *)state destinationGradient:(MPSImage *)destinationGradient NS_UNAVAILABLE;
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradient:(MPSImage *)sourceGradient sourceImage:(MPSImage *)sourceImage
    gradientState:(MPSState *)state NS_UNAVAILABLE;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradients:(MPSImageBatch *)sourceGradients sourceImages:(MPSImageBatch *)sourceImages
    gradientStates:(MPSStateBatch *)states destinationGradients:(MPSImageBatch *)destinationGradients NS_UNAVAILABLE;
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradients:(MPSImageBatch *)sourceGradients sourceImages:(MPSImageBatch *)sourceImages
    gradientStates:(MPSStateBatch *)states NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END

#endif
