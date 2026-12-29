// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNNormalizationInternal.h"

#if __OBJC2__
#import <math.h>

enum { BatchMean, BatchVariance, BatchCount, BatchGammaGradient, BatchBetaGradient };

@interface MPSCNNBatchNormalizationState ()
@property (nonatomic, retain) MPSCNNBatchNormalization *mpsOwner;
@property (nonatomic, retain) id<MTLBuffer> mpsGamma;
@property (nonatomic, retain) id<MTLBuffer> mpsBeta;
@property (nonatomic, retain) id<MTLBuffer> mpsFixedMean;
@property (nonatomic, retain) id<MTLBuffer> mpsFixedVariance;
@property (nonatomic) float mpsEpsilon;
@property (nonatomic) BOOL mpsHasGamma;
@property (nonatomic) BOOL mpsHasBeta;
@property (nonatomic) BOOL mpsHasStats;
@property (nonatomic) BOOL mpsHasGradient;
@property (nonatomic) NSUInteger mpsChannelOffset;
@end

static id<MTLBuffer> resource(MPSState *state, NSUInteger index) {
    return (id)[state resourceAtIndex:index allocateMemory:YES];
}

static CNNNormBuffers batchBuffers(MPSCNNBatchNormalizationState *state) {
    // GUESS: Prefer accumulated batch statistics when available.
    return (CNNNormBuffers){state.mpsGamma, state.mpsBeta,
        state.mpsHasStats ? resource(state, BatchMean) : state.mpsFixedMean,
        state.mpsHasStats ? resource(state, BatchVariance) : state.mpsFixedVariance,
        resource(state, BatchCount), resource(state, BatchGammaGradient), resource(state, BatchBetaGradient)};
}

static void bindConfiguration(MPSCNNBatchNormalizationState *state, MPSCNNNormConfiguration *config) {
    state.mpsGamma = config->gamma;
    state.mpsBeta = config->beta;
    state.mpsFixedMean = config->mean;
    state.mpsFixedVariance = config->variance;
    state.mpsHasGamma = config->hasGamma;
    state.mpsHasBeta = config->hasBeta;
    state.mpsEpsilon = config->epsilon;
}

static void checkState(MPSKernel *kernel, id<MTLCommandBuffer> cb, MPSCNNBatchNormalizationState *state) {
    CNNRequire([state isKindOfClass:[MPSCNNBatchNormalizationState class]] && state.batchNormalization.device == kernel.device &&
        cb.device == kernel.device, @"Batch normalization needs a state and command buffer on the kernel device");
    [state mpsCheckCommandBuffer:cb];
    CNNRequire(!state.isTemporary || state.readCount, @"The batch normalization state has expired");
}

static CNNNormPass batchGradientPass(MPSCNNGradientKernel *kernel, MPSImage *src, MPSImage *grad,
                                     MPSCNNBatchNormalizationState *batchState, NSUInteger images) {
    MTLRegion clip = batchState.mpsForwardClip;
    CNNSource source = *[kernel mpsSourceAtIndex:1];
    CNNSource incoming = *[kernel mpsSourceAtIndex:0];
    if (clip.size.depth) {
        source = batchState.mpsForwardSource;
        incoming.offset = (MPSOffset){(NSInteger)clip.origin.x - source.offset.x, (NSInteger)clip.origin.y - source.offset.y, clip.origin.z};
        incoming.channelOffset = batchState.mpsChannelOffset;
    } else {
        clip = MTLRegionMake3D(0, 0, 0, grad.width, grad.height, grad.numberOfImages);
    }
    incoming.channelLimit = batchState.batchNormalization.numberOfFeatureChannels;
    incoming.edge = MPSImageEdgeModeZero;
    CNNNormPass p = {0};
    p.src = CNNImage(src, source, images);
    p.src.x = p.src.y = 0;
    p.grad = CNNImage(grad, incoming, images);
    p.batch = YES;
    p.groups = CNNSize(batchState.batchNormalization.numberOfFeatureChannels);
    CNNRequire(p.src.channels == p.groups && p.grad.channels == p.groups,
        @"Batch normalization gradient channels must match the data source");
    p.images = CNNSize(images);
    p.width = p.src.width;
    p.height = p.src.height;
    p.clipX = CNNSize(clip.origin.x);
    p.clipY = CNNSize(clip.origin.y);
    p.clipWidth = CNNSize(clip.size.width);
    p.clipHeight = CNNSize(clip.size.height);
    p.epsilon = batchState.mpsEpsilon;
    p.statisticsGradient = batchState.mpsHasStats;
    return p;
}

#define FUSED_GRADIENT_CONFIGURATION \
- (instancetype)initWithDevice:(id<MTLDevice>)device { return [self initWithDevice:device fusedNeuronDescriptor:nil]; } \
- (instancetype)initWithDevice:(id<MTLDevice>)device fusedNeuronDescriptor:(MPSNNNeuronDescriptor *)neuron { \
    if ((self = [super initWithDevice:device])) _neuron = [neuron copy]; \
    return self; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) \
        _neuron = [[coder decodeObjectOfClass:[MPSNNNeuronDescriptor class] forKey:@"fusedNeuron"] copy]; \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { [super encodeWithCoder:coder]; [coder encodeObject:_neuron forKey:@"fusedNeuron"]; } \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    return [[[self class] allocWithZone:zone] initWithDevice:device fusedNeuronDescriptor:_neuron]; \
} \
- (void)dealloc { [_neuron release]; [super dealloc]; }
#endif

@implementation MPSCNNBatchNormalizationState
#if __OBJC2__
- (void)dealloc {
    [_mpsOwner release];
    [_mpsGamma release];
    [_mpsBeta release];
    [_mpsFixedMean release];
    [_mpsFixedVariance release];
    [super dealloc];
}
- (MPSCNNBatchNormalization *)batchNormalization { return self.mpsOwner; }
- (id<MTLBuffer>)gamma { return self.mpsHasGamma ? self.mpsGamma : nil; }
- (id<MTLBuffer>)beta { return self.mpsHasBeta ? self.mpsBeta : nil; }
- (id<MTLBuffer>)mean { return self.mpsHasStats ? resource(self, BatchMean) : nil; }
- (id<MTLBuffer>)variance { return self.mpsHasStats ? resource(self, BatchVariance) : nil; }
- (id<MTLBuffer>)gradientForGamma { return self.mpsHasGradient ? resource(self, BatchGammaGradient) : nil; }
- (id<MTLBuffer>)gradientForBeta { return self.mpsHasGradient ? resource(self, BatchBetaGradient) : nil; }
- (void)reset {
    // GUESS: The next statistics encode starts a new population after reset.
    self.mpsHasStats = NO;
    self.mpsHasGradient = NO;
}
#endif
@end

@implementation MPSCNNBatchNormalization {
#if __OBJC2__
    MPSCNNNormConfiguration *_normalization;
#endif
}
#if __OBJC2__
- (NSUInteger)numberOfFeatureChannels { return _normalization->channels; }
- (float)epsilon { return _normalization->epsilon; }
- (void)setEpsilon:(float)value {
    CNNRequire(isfinite(value) && value >= 0.0f, @"Normalization epsilon must be finite and nonnegative");
    _normalization->epsilon = value;
}
- (id<MPSCNNBatchNormalizationDataSource>)dataSource { return _normalization->source; }
- (instancetype)initWithDevice:(id<MTLDevice>)device dataSource:(id<MPSCNNBatchNormalizationDataSource>)source {
    return [self initWithDevice:device dataSource:source fusedNeuronDescriptor:nil];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device dataSource:(id<MPSCNNBatchNormalizationDataSource>)source
    fusedNeuronDescriptor:(MPSNNNeuronDescriptor *)neuron {
    if ((self = [super initWithDevice:device])) {
        _normalization = [[MPSCNNNormConfiguration alloc] initWithDevice:device source:source kind:NormBatch neuron:neuron];
        if (!_normalization) { [self release]; return nil; }
        self.label = _normalization->sourceLabel;
    }
    return self;
}
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device configuration:(MPSCNNNormConfiguration *)copy {
    if ((self = [super initWithDevice:device])) _normalization = [copy retain];
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device]))
        _normalization = [[MPSCNNNormConfiguration alloc] initWithCoder:coder device:device kind:NormBatch];
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [_normalization encodeWithCoder:coder];
}
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSCNNNormConfiguration *copy = [[_normalization copyWithZone:zone device:device] autorelease];
    return [[[self class] allocWithZone:zone] mpsInitWithDevice:device configuration:copy];
}
- (void)dealloc { [_normalization release]; [super dealloc]; }
- (void)reloadDataSource:(id<MPSCNNBatchNormalizationDataSource>)source {
    [_normalization reloadFromSource:source device:self.device weights:YES statistics:YES];
}
- (void)reloadGammaAndBetaFromDataSource {
    [_normalization reloadFromSource:self.dataSource device:self.device weights:YES statistics:NO];
}
- (void)reloadMeanAndVarianceFromDataSource {
    [_normalization reloadFromSource:self.dataSource device:self.device weights:NO statistics:YES];
}
- (void)reloadGammaAndBetaWithCommandBuffer:(id<MTLCommandBuffer>)cb gammaAndBetaState:(MPSCNNNormalizationGammaAndBetaState *)state {
    [_normalization reloadWeights:state commandBuffer:cb device:self.device];
}
- (void)reloadMeanAndVarianceWithCommandBuffer:(id<MTLCommandBuffer>)cb meanAndVarianceState:(MPSCNNNormalizationMeanAndVarianceState *)state {
    [_normalization reloadStatistics:state commandBuffer:cb device:self.device];
}
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)images { return _normalization->channels; }

- (MPSCNNBatchNormalizationState *)mpsMakeState:(id<MTLCommandBuffer>)cb {
    NSUInteger size = CNNNormFloatBytes(_normalization->channels);
    NSUInteger lengths[] = {size, size, size, size, size};
    MPSCNNBatchNormalizationState *state = (id)CNNNormAllocateState([MPSCNNBatchNormalizationState class],
        self.device, cb, lengths, 5);
    state.mpsOwner = self;
    bindConfiguration(state, _normalization);
    return state;
}
- (MPSCNNBatchNormalizationState *)resultStateForSourceImage:(MPSImage *)src sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst {
    return [self mpsMakeState:nil];
}
- (MPSCNNBatchNormalizationState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)src
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst {
    return [self mpsMakeState:cb];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)src
    batchNormalizationState:(MPSCNNBatchNormalizationState *)state destinationImage:(MPSImage *)dst {
    checkState(self, cb, state);
    CNNInvoke(self, cb, @[src], state, dst);
    CNNConsumeState(state);
}
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)sources
    batchNormalizationState:(MPSCNNBatchNormalizationState *)state destinationImages:(MPSImageBatch *)destinations {
    CNNCheckBatch(sources, destinations.count);
    CNNCheckBatch(destinations, destinations.count);
    CNNBeginBatch();
    @try {
        for (NSUInteger i = 0; i < sources.count; ++i) {
            CNNSetBatchIndex(i);
            [self encodeToCommandBuffer:cb sourceImage:sources[i] batchNormalizationState:state destinationImage:destinations[i]];
        }
    } @finally {
        CNNEndBatch();
    }
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNNormPass p = {0};
    p.dst = CNNOutput(self, dst, self.numberOfFeatureChannels);
    p.src = CNNImage(images[0], *[self mpsSourceAtIndex:0], p.dst.count);
    p.batch = YES;
    p.groups = _normalization->channels;
    p.epsilon = _normalization->epsilon;
    CNNRequire(p.src.channels == p.groups, @"Batch normalization image channels must match its data source");
    // QUIRK: plain encodes use the data source's statistics. Evidence: black box on macOS 27.3,
    // arm64 (tier 2). Test: guest/mps_cnn2.m.
    CNNNormBuffers buffers = {_normalization->gamma, _normalization->beta, _normalization->mean, _normalization->variance};
    if (state) {
        MPSCNNBatchNormalizationState *record = (id)state;
        CNNRequire([record isKindOfClass:[MPSCNNBatchNormalizationState class]] && record.batchNormalization == self,
            @"Batch normalization requires a state from the forward kernel");
        bindConfiguration(record, _normalization);
        buffers = batchBuffers(record);
        record.mpsChannelOffset = self.destinationFeatureChannelOffset;
        [record mpsSetSource:images[0] destination:dst kernel:self];
    }
    CNNNormForward(self, cb, images[0], dst, p, buffers, _normalization->neuron);
}
#endif
@end

@implementation MPSCNNBatchNormalizationStatistics
#if __OBJC2__
CNN_INHERIT_INITIALIZERS
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)sources
    batchNormalizationState:(MPSCNNBatchNormalizationState *)state {
    checkState(self, cb, state);
    CNNCheckBatch(sources, sources.count);
    if (!sources.count) return;
    CNNNormBuffers buffers = {nil, nil, resource(state, BatchMean), resource(state, BatchVariance), resource(state, BatchCount)};
    CNNBeginBatch();
    @try {
        for (NSUInteger i = 0; i < sources.count; ++i) {
            MPSImage *src = sources[i];
            [src mpsCheckCommandBuffer:cb];
            CNNNormPass p = {0};
            p.src = CNNImage(src, *[self mpsSourceAtIndex:0], src.numberOfImages);
            p.width = p.src.width;
            p.height = p.src.height;
            p.images = CNNSize(src.numberOfImages);
            p.batch = YES;
            p.groups = CNNSize(state.batchNormalization.numberOfFeatureChannels);
            // QUIRK: each statistics encode replaces the state's statistics; only the images of
            // one batch are accumulated. Evidence: black box on macOS 27.3, arm64 (tier 2).
            // Test: guest/mps_cnn2.m.
            p.accumulate = i > 0;
            CNNRequire(p.groups == p.src.channels, @"Batch statistics channels must match the normalization data source");
            CNNNormStats(self, cb, src, p, buffers);
            state.mpsHasStats = YES;
            state.mpsHasGradient = NO;
            CNNConsumeImage(src);
        }
    } @finally {
        CNNEndBatch();
    }
}
#endif
@end

@implementation MPSCNNBatchNormalizationStatisticsGradient {
#if __OBJC2__
    MPSNNNeuronDescriptor *_neuron;
#endif
}
#if __OBJC2__
FUSED_GRADIENT_CONFIGURATION
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradients:(MPSImageBatch *)gradients
    sourceImages:(MPSImageBatch *)sources batchNormalizationState:(MPSCNNBatchNormalizationState *)state {
    checkState(self, cb, state);
    CNNCheckBatch(sources, gradients.count);
    CNNCheckBatch(gradients, sources.count);
    if (!sources.count) return;
    CNNNormBuffers buffers = batchBuffers(state);
    CNNBeginBatch();
    @try {
        for (NSUInteger i = 0; i < sources.count; ++i) {
            CNNSetBatchIndex(i);
            MPSImage *src = sources[i], *grad = gradients[i];
            [src mpsCheckCommandBuffer:cb];
            [grad mpsCheckCommandBuffer:cb];
            CNNNormPass p = batchGradientPass(self, src, grad, state, src.numberOfImages);
            p.accumulate = state.mpsHasGradient;
            CNNNormGradientSums(self, cb, src, grad, p, buffers, _neuron);
            state.mpsHasGradient = YES;
            CNNConsumeImage(src);
            CNNConsumeImage(grad);
        }
        CNNConsumeState(state);
    } @finally {
        CNNEndBatch();
    }
}
#endif
@end

@implementation MPSCNNBatchNormalizationGradient {
#if __OBJC2__
    MPSNNNeuronDescriptor *_neuron;
#endif
}
#if __OBJC2__
FUSED_GRADIENT_CONFIGURATION
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradient:(MPSImage *)grad sourceImage:(MPSImage *)src
    batchNormalizationState:(MPSCNNBatchNormalizationState *)state destinationGradient:(MPSImage *)dst {
    [super encodeToCommandBuffer:cb sourceGradient:grad sourceImage:src gradientState:state destinationGradient:dst];
}
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradient:(MPSImage *)grad sourceImage:(MPSImage *)src
    batchNormalizationState:(MPSCNNBatchNormalizationState *)state {
    return [super encodeToCommandBuffer:cb sourceGradient:grad sourceImage:src gradientState:state];
}
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradients:(MPSImageBatch *)gradients
    sourceImages:(MPSImageBatch *)sources batchNormalizationState:(MPSCNNBatchNormalizationState *)state
    destinationGradients:(MPSImageBatch *)destinations {
    CNNRequire(state != nil, @"Batch normalization gradient requires a state");
    NSMutableArray *states = [NSMutableArray arrayWithCapacity:sources.count];
    for (NSUInteger i = 0; i < sources.count; ++i) [states addObject:state];
    [super encodeBatchToCommandBuffer:cb sourceGradients:gradients sourceImages:sources gradientStates:states destinationGradients:destinations];
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradients:(MPSImageBatch *)gradients
    sourceImages:(MPSImageBatch *)sources batchNormalizationState:(MPSCNNBatchNormalizationState *)state {
    CNNRequire(state != nil, @"Batch normalization gradient requires a state");
    NSMutableArray *states = [NSMutableArray arrayWithCapacity:sources.count];
    for (NSUInteger i = 0; i < sources.count; ++i) [states addObject:state];
    return [super encodeBatchToCommandBuffer:cb sourceGradients:gradients sourceImages:sources gradientStates:states];
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    MPSCNNBatchNormalizationState *batchState = (id)state;
    checkState(self, cb, batchState);
    CNNRequire(batchState.mpsHasGradient, @"Batch normalization gradient requires a completed statistics gradient encode");
    CNNNormPass p = batchGradientPass(self, images[1], images[0], batchState, dst.numberOfImages);
    p.dst = CNNOutput(self, dst, p.src.channels);
    CNNNormGradient(self, cb, images[1], images[0], dst, p, batchBuffers(batchState), _neuron);
}
#endif
@end
