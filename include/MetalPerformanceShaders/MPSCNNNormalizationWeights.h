// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNNormalizationWeights_h
#define MPSCNNNormalizationWeights_h

#import <MetalPerformanceShaders/MPSState.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNNormalizationGammaAndBetaState : MPSState

@property (nonatomic, readonly) id<MTLBuffer> gamma;
@property (nonatomic, readonly) id<MTLBuffer> beta;

- (instancetype)initWithGamma:(id<MTLBuffer>)gamma beta:(id<MTLBuffer>)beta;
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    numberOfFeatureChannels:(NSUInteger)numberOfFeatureChannels;

@end

NS_ASSUME_NONNULL_END

#endif
