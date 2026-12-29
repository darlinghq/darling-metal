// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNNormalizationInternal.h"

// Registers the data source protocols also where no code refers to them (32-bit).
__attribute__((used))
static void normalizationProtocols(Protocol **protocols) {
    protocols[0] = @protocol(MPSCNNBatchNormalizationDataSource);
    protocols[1] = @protocol(MPSCNNGroupNormalizationDataSource);
    protocols[2] = @protocol(MPSCNNInstanceNormalizationDataSource);
}

#if __OBJC2__
static void checkPair(id<MTLBuffer> a, id<MTLBuffer> b) {
    CNNRequire(a && b && a.device == b.device, @"Normalization state requires two buffers on one device");
}

#define NORMALIZATION_PAIR(first, second, constructor) \
- (id<MTLBuffer>)first { return (id)[self resourceAtIndex:0 allocateMemory:YES]; } \
- (id<MTLBuffer>)second { return (id)[self resourceAtIndex:1 allocateMemory:YES]; } \
- (instancetype)constructor:(id<MTLBuffer>)a second:(id<MTLBuffer>)b { \
    checkPair(a, b); \
    return [super initWithResources:@[a, b]]; \
} \
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)cb numberOfFeatureChannels:(NSUInteger)channels { \
    NSUInteger length = CNNNormFloatBytes(channels); \
    NSUInteger lengths[] = {length, length}; \
    return (id)CNNNormAllocateState(self, cb.device, cb, lengths, 2); \
}
#endif

@implementation MPSCNNNormalizationGammaAndBetaState
#if __OBJC2__
NORMALIZATION_PAIR(gamma, beta, initWithGamma)
#endif
@end

@implementation MPSCNNNormalizationMeanAndVarianceState
#if __OBJC2__
NORMALIZATION_PAIR(mean, variance, initWithMean)
#endif
@end
