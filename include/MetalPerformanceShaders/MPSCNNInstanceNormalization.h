// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNInstanceNormalization_h
#define MPSCNNInstanceNormalization_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>
#import <MetalPerformanceShaders/MPSCNNNormalizationWeights.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSCNNInstanceNormalization, MPSCNNInstanceNormalizationGradientState;

typedef NSArray<MPSCNNInstanceNormalizationGradientState *> MPSCNNInstanceNormalizationGradientStateBatch;

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@protocol MPSCNNInstanceNormalizationDataSource <NSObject, NSCopying>

- (nullable float *)gamma;
- (nullable float *)beta;
@property (nonatomic, readonly) NSUInteger numberOfFeatureChannels;
- (nullable NSString *)label;

@optional
- (nullable MPSCNNNormalizationGammaAndBetaState *)updateGammaAndBetaWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    instanceNormalizationStateBatch:(MPSCNNInstanceNormalizationGradientStateBatch *)states;
- (BOOL)updateGammaAndBetaWithInstanceNormalizationStateBatch:(MPSCNNInstanceNormalizationGradientStateBatch *)states;
- (float)epsilon;
- (void)encodeWithCoder:(NSCoder *)coder;
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
@property (class, readonly) BOOL supportsSecureCoding;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (BOOL)load API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0));
- (void)purge API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNInstanceNormalization : MPSCNNKernel

@property (nonatomic) float epsilon;
@property (nonatomic, readonly, retain) id<MPSCNNInstanceNormalizationDataSource> dataSource;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device dataSource:(id<MPSCNNInstanceNormalizationDataSource>)dataSource NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)reloadDataSource:(id<MPSCNNInstanceNormalizationDataSource>)dataSource API_DEPRECATED("Use the source clip rectangle", macos(10.13.4, 10.15), ios(11.3, 13.0), tvos(11.3, 13.0)) API_UNAVAILABLE(macCatalyst);
- (void)reloadGammaAndBetaFromDataSource API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (void)reloadGammaAndBetaWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    gammaAndBetaState:(MPSCNNNormalizationGammaAndBetaState *)gammaAndBetaState;
- (nullable MPSCNNInstanceNormalizationGradientState *)resultStateForSourceImage:(MPSImage *)sourceImage
    sourceStates:(NSArray<MPSState *> * _Nullable)sourceStates destinationImage:(MPSImage *)destinationImage;
- (nullable MPSCNNInstanceNormalizationGradientState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImage *)sourceImage sourceStates:(NSArray<MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNInstanceNormalizationGradient : MPSCNNGradientKernel

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNInstanceNormalizationGradientState : MPSNNGradientState

@property (nonatomic, readonly, retain) MPSCNNInstanceNormalization *instanceNormalization;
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
