// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNGroupNormalization_h
#define MPSCNNGroupNormalization_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>
#import <MetalPerformanceShaders/MPSCNNNormalizationWeights.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSCNNGroupNormalization, MPSCNNGroupNormalizationGradientState;

typedef NSArray<MPSCNNGroupNormalizationGradientState *> MPSCNNGroupNormalizationGradientStateBatch;

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@protocol MPSCNNGroupNormalizationDataSource <NSObject, NSCopying>

- (nullable float *)gamma;
- (nullable float *)beta;
@property (nonatomic, readonly) NSUInteger numberOfFeatureChannels;
@property (nonatomic) NSUInteger numberOfGroups;
- (nullable NSString *)label;

@optional
- (nullable MPSCNNNormalizationGammaAndBetaState *)updateGammaAndBetaWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    groupNormalizationStateBatch:(MPSCNNGroupNormalizationGradientStateBatch *)states;
- (BOOL)updateGammaAndBetaWithGroupNormalizationStateBatch:(MPSCNNGroupNormalizationGradientStateBatch *)states;
- (float)epsilon;
- (void)encodeWithCoder:(NSCoder *)coder;
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
@property (class, readonly) BOOL supportsSecureCoding;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;

@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSCNNGroupNormalization : MPSCNNKernel

@property (nonatomic) float epsilon;
@property (nonatomic, readonly, retain) id<MPSCNNGroupNormalizationDataSource> dataSource;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device dataSource:(id<MPSCNNGroupNormalizationDataSource>)dataSource NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)reloadGammaAndBetaFromDataSource;
- (void)reloadGammaAndBetaWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    gammaAndBetaState:(MPSCNNNormalizationGammaAndBetaState *)gammaAndBetaState;
- (nullable MPSCNNGroupNormalizationGradientState *)resultStateForSourceImage:(MPSImage *)sourceImage
    sourceStates:(NSArray<MPSState *> * _Nullable)sourceStates destinationImage:(MPSImage *)destinationImage;
- (nullable MPSCNNGroupNormalizationGradientState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImage *)sourceImage sourceStates:(NSArray<MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage;

@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSCNNGroupNormalizationGradient : MPSCNNGradientKernel

@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSCNNGroupNormalizationGradientState : MPSNNGradientState

@property (nonatomic, readonly, retain) MPSCNNGroupNormalization *groupNormalization;
@property (nonatomic, readonly) id<MTLBuffer> _Nullable gamma;
@property (nonatomic, readonly) id<MTLBuffer> _Nullable beta;
@property (nonatomic, readonly) id<MTLBuffer> gradientForGamma;
@property (nonatomic, readonly) id<MTLBuffer> gradientForBeta;

+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer textureDescriptor:(MTLTextureDescriptor *)descriptor NS_UNAVAILABLE;
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer bufferSize:(size_t)bufferSize NS_UNAVAILABLE;
- (instancetype)initWithResource:(nullable id<MTLResource>)resource NS_UNAVAILABLE;
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device textureDescriptor:(MTLTextureDescriptor *)descriptor NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device bufferSize:(size_t)bufferSize NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END

#endif
