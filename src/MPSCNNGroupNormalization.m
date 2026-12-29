// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNNormalizationInternal.h"

#if __OBJC2__
#import <math.h>

typedef struct {
    uint32_t groups, channelOffset;
    float epsilon;
    BOOL hasGamma, hasBeta, encoded;
} GroupRecord;

@protocol MPSCNNGroupState <NSObject>
@property (nonatomic, retain) MPSCNNKernel *mpsOwner;
@property (nonatomic, retain) id<MTLBuffer> mpsGamma;
@property (nonatomic, retain) id<MTLBuffer> mpsBeta;
@property (nonatomic) GroupRecord mpsRecord;
@end

@interface MPSCNNGroupNormalizationGradientState () <MPSCNNGroupState>
@end
@interface MPSCNNInstanceNormalizationGradientState () <MPSCNNGroupState>
@end

enum { GroupMean, GroupVariance, GroupCount, GroupGammaGradient, GroupBetaGradient };

static id<MTLBuffer> resource(MPSState *state, NSUInteger index) {
    return (id)[state resourceAtIndex:index allocateMemory:YES];
}

static CNNNormBuffers groupBuffers(MPSState<MPSCNNGroupState> *state) {
    return (CNNNormBuffers){state.mpsGamma, state.mpsBeta, resource(state, GroupMean), resource(state, GroupVariance),
        resource(state, GroupCount), resource(state, GroupGammaGradient), resource(state, GroupBetaGradient)};
}

static MPSState *makeState(MPSCNNKernel *kernel, MPSCNNNormConfiguration *config, Class cls,
                           id<MTLCommandBuffer> cb, MPSImage *src, MPSImage *dst) {
    NSUInteger stats = CNNNormFloatBytes(MPSCheckedMultiply(config->groups, dst.numberOfImages));
    NSUInteger gradients = CNNNormFloatBytes(MPSCheckedMultiply(config->channels, dst.numberOfImages));
    NSUInteger sizes[] = {stats, stats, stats, gradients, gradients};
    MPSNNGradientState<MPSCNNGroupState> *state = (id)CNNNormAllocateState(cls, kernel.device, cb, sizes, 5);
    state.mpsOwner = kernel;
    state.mpsGamma = config->gamma;
    state.mpsBeta = config->beta;
    state.mpsRecord = (GroupRecord){config->groups, CNNSize(kernel.destinationFeatureChannelOffset),
        config->epsilon, config->hasGamma, config->hasBeta, NO};
    [state mpsSetSource:src destination:dst kernel:kernel];
    return state;
}

static void forward(MPSCNNKernel *kernel, MPSCNNNormConfiguration *config, id<MTLCommandBuffer> cb, MPSImage *src,
                    MPSNNGradientState<MPSCNNGroupState> *state, MPSImage *dst) {
    CNNNormPass p = {0};
    p.dst = CNNOutput(kernel, dst, config->channels);
    if (!p.dst.count || !p.dst.width || !p.dst.height) return;
    CNNSource geometry = *[kernel mpsSourceAtIndex:0];
    p.src = CNNImage(src, geometry, p.dst.count);
    CNNRequire(p.src.channels == config->channels, @"Normalization image channels do not match its data source");
    p.groups = config->groups;
    p.images = p.dst.count;
    p.width = p.src.width;
    p.height = p.src.height;
    p.epsilon = config->epsilon;
    CNNNormBuffers buffers;
    if (state) {
        CNNRequire([state conformsToProtocol:@protocol(MPSCNNGroupState)] && state.mpsOwner == kernel,
            @"Normalization requires a state from the forward kernel");
        state.mpsGamma = config->gamma;
        state.mpsBeta = config->beta;
        state.mpsRecord = (GroupRecord){config->groups, CNNSize(kernel.destinationFeatureChannelOffset),
            config->epsilon, config->hasGamma, config->hasBeta, YES};
        [state mpsSetSource:src destination:dst kernel:kernel];
        buffers = groupBuffers(state);
    } else {
        NSUInteger length = CNNNormFloatBytes(MPSCheckedMultiply(p.groups, p.images));
        buffers = (CNNNormBuffers){config->gamma, config->beta, CNNSharedBuffer(kernel.device, length),
            CNNSharedBuffer(kernel.device, length), CNNSharedBuffer(kernel.device, length)};
    }
    CNNNormPass stats = p;
    stats.src.x = stats.src.y = 0;
    CNNNormStats(kernel, cb, src, stats, buffers);
    CNNNormForward(kernel, cb, src, dst, p, buffers, nil);
}

static void gradient(MPSCNNGradientKernel *kernel, id<MTLCommandBuffer> cb, NSArray<MPSImage *> *images,
                     MPSNNGradientState<MPSCNNGroupState> *state, MPSImage *dst) {
    CNNRequire([state conformsToProtocol:@protocol(MPSCNNGroupState)] && state.mpsRecord.encoded,
        @"Normalization gradient requires statistics from the forward kernel");
    GroupRecord record = state.mpsRecord;
    CNNSource source = state.mpsForwardSource;
    MTLRegion clip = state.mpsForwardClip;
    CNNNormPass p = {0};
    p.dst = CNNOutput(kernel, dst, CNNChannels(images[1], &source));
    p.dst.count = MIN(p.dst.count, clip.size.depth);
    if (!p.dst.count || !p.dst.width || !p.dst.height) return;
    p.src = CNNImage(images[1], source, p.dst.count);
    p.src.x = p.src.y = 0;
    CNNSource incoming = *[kernel mpsSourceAtIndex:0];
    incoming.offset = (MPSOffset){(NSInteger)clip.origin.x - source.offset.x, (NSInteger)clip.origin.y - source.offset.y, clip.origin.z};
    incoming.channelOffset = record.channelOffset;
    incoming.channelLimit = p.src.channels;
    incoming.edge = MPSImageEdgeModeZero;
    p.grad = CNNImage(images[0], incoming, p.dst.count);
    p.groups = record.groups;
    p.images = p.dst.count;
    p.width = p.src.width;
    p.height = p.src.height;
    p.epsilon = record.epsilon;
    p.statisticsGradient = YES;
    p.clipX = CNNSize(clip.origin.x);
    p.clipY = CNNSize(clip.origin.y);
    p.clipWidth = CNNSize(clip.size.width);
    p.clipHeight = CNNSize(clip.size.height);
    CNNNormBuffers buffers = groupBuffers(state);
    CNNNormGradientSums(kernel, cb, images[1], images[0], p, buffers, nil);
    CNNNormGradient(kernel, cb, images[1], images[0], dst, p, buffers, nil);
}

#define GROUP_STATE(type, owner) \
@synthesize mpsOwner = _mpsOwner, mpsGamma = _mpsGamma, mpsBeta = _mpsBeta, mpsRecord = _mpsRecord; \
- (type *)owner { return (type *)self.mpsOwner; } \
- (id<MTLBuffer>)gamma { return self.mpsRecord.hasGamma ? self.mpsGamma : nil; } \
- (id<MTLBuffer>)beta { return self.mpsRecord.hasBeta ? self.mpsBeta : nil; } \
- (id<MTLBuffer>)gradientForGamma { return resource(self, GroupGammaGradient); } \
- (id<MTLBuffer>)gradientForBeta { return resource(self, GroupBetaGradient); } \
- (void)dealloc { [_mpsOwner release]; [_mpsGamma release]; [_mpsBeta release]; [super dealloc]; }

#define GROUP_KERNEL(type, protocol, stateClass, kindValue) \
- (id<protocol>)dataSource { return _normalization->source; } \
- (float)epsilon { return _normalization->epsilon; } \
- (void)setEpsilon:(float)value { \
    CNNRequire(isfinite(value) && value >= 0.0f, @"Normalization epsilon must be finite and nonnegative"); \
    _normalization->epsilon = value; \
} \
- (instancetype)initWithDevice:(id<MTLDevice>)device dataSource:(id<protocol>)source { \
    if ((self = [super initWithDevice:device])) { \
        _normalization = [[MPSCNNNormConfiguration alloc] initWithDevice:device source:source kind:kindValue neuron:nil]; \
        if (!_normalization) { [self release]; return nil; } \
        self.label = _normalization->sourceLabel; \
    } \
    return self; \
} \
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device configuration:(MPSCNNNormConfiguration *)configuration { \
    if ((self = [super initWithDevice:device])) _normalization = [configuration retain]; \
    return self; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) \
        _normalization = [[MPSCNNNormConfiguration alloc] initWithCoder:coder device:device kind:kindValue]; \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { [super encodeWithCoder:coder]; [_normalization encodeWithCoder:coder]; } \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    MPSCNNNormConfiguration *copy = [[_normalization copyWithZone:zone device:device] autorelease]; \
    return [[[self class] allocWithZone:zone] mpsInitWithDevice:device configuration:copy]; \
} \
- (void)dealloc { [_normalization release]; [super dealloc]; } \
- (void)reloadGammaAndBetaFromDataSource { \
    [_normalization reloadFromSource:self.dataSource device:self.device weights:YES statistics:NO]; \
} \
- (void)reloadGammaAndBetaWithCommandBuffer:(id<MTLCommandBuffer>)cb gammaAndBetaState:(MPSCNNNormalizationGammaAndBetaState *)state { \
    [_normalization reloadWeights:state commandBuffer:cb device:self.device]; \
} \
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)images { return _normalization->channels; } \
- (stateClass *)resultStateForSourceImage:(MPSImage *)src sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst { \
    return (id)makeState(self, _normalization, [stateClass class], nil, src, dst); \
} \
- (stateClass *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)src \
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst { \
    return (id)makeState(self, _normalization, [stateClass class], cb, src, dst); \
} \
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst { \
    forward(self, _normalization, cb, images[0], (id)state, dst); \
}

#define GROUP_GRADIENT(stateClass) \
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst { \
    CNNRequire([state isKindOfClass:[stateClass class]], @"Normalization gradient requires its matching state"); \
    gradient(self, cb, images, (id)state, dst); \
}
#endif

@implementation MPSCNNGroupNormalizationGradientState
#if __OBJC2__
GROUP_STATE(MPSCNNGroupNormalization, groupNormalization)
#endif
@end

@implementation MPSCNNInstanceNormalizationGradientState
#if __OBJC2__
GROUP_STATE(MPSCNNInstanceNormalization, instanceNormalization)
#endif
@end

@implementation MPSCNNGroupNormalization {
#if __OBJC2__
    MPSCNNNormConfiguration *_normalization;
#endif
}
#if __OBJC2__
GROUP_KERNEL(MPSCNNGroupNormalization, MPSCNNGroupNormalizationDataSource, MPSCNNGroupNormalizationGradientState, NormGroup)
#endif
@end

@implementation MPSCNNInstanceNormalization {
#if __OBJC2__
    MPSCNNNormConfiguration *_normalization;
#endif
}
#if __OBJC2__
GROUP_KERNEL(MPSCNNInstanceNormalization, MPSCNNInstanceNormalizationDataSource, MPSCNNInstanceNormalizationGradientState, NormInstance)
- (void)reloadDataSource:(id<MPSCNNInstanceNormalizationDataSource>)dataSource {
    [_normalization reloadFromSource:dataSource device:self.device weights:YES statistics:NO];
}
#endif
@end

@implementation MPSCNNGroupNormalizationGradient
#if __OBJC2__
GROUP_GRADIENT(MPSCNNGroupNormalizationGradientState)
#endif
@end
@implementation MPSCNNInstanceNormalizationGradient
#if __OBJC2__
GROUP_GRADIENT(MPSCNNInstanceNormalizationGradientState)
#endif
@end
