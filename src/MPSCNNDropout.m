// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNImageOperations.h"

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-output.metal.inc"
#include "mps/cnn-dropout.metal.inc"
;

typedef struct {
    NSUInteger seed;
    MTLSize stride;
    float probability;
} DropoutConfig;

typedef struct {
    CNNOutputInfo output;
    uint32_t width, height, count, outputOffset;
} DropoutRecord;

@interface MPSCNNDropoutGradientState ()
@property (nonatomic, retain) NSMutableDictionary<NSNumber *, NSData *> *mpsRecords;
@property (nonatomic, copy) NSArray<id<MTLBuffer>> *mpsReadback;
@end

static NSUInteger maskLength(MPSImage *image, NSUInteger channels) {
    return MPSCheckedMultiply(sizeof(float), MPSCheckedMultiply(MPSCheckedMultiply(image.width, image.height),
        MPSCheckedMultiply(image.numberOfImages, channels)));
}

#define DROPOUT_CONFIG \
- (float)keepProbability { return _config.probability; } \
- (NSUInteger)seed { return _config.seed; } \
- (MTLSize)maskStrideInPixels { return _config.stride; } \
- (instancetype)initWithDevice:(id<MTLDevice>)device keepProbability:(float)probability seed:(NSUInteger)seed \
    maskStrideInPixels:(MTLSize)stride { \
    CNNRequire(probability > 0.0f && probability < 1.0f, @"Dropout keep probability must be between zero and one"); \
    CNNRequire(stride.width <= 1 && stride.height <= 1 && stride.depth <= 1, @"Dropout mask strides must be zero or one"); \
    if ((self = [super initWithDevice:device])) { \
        _config.seed = seed; _config.stride = stride; _config.probability = probability; \
    } \
    return self; \
} \
CNN_CODER_CONFIG(_config, @"dropout") \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    return [[[self class] allocWithZone:zone] initWithDevice:device keepProbability:self.keepProbability \
        seed:self.seed maskStrideInPixels:self.maskStrideInPixels]; \
}
#endif

@implementation MPSCNNDropoutGradientState
#if __OBJC2__
- (void)dealloc {
    [_mpsRecords release];
    [_mpsReadback release];
    [super dealloc];
}
- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)cb {
    [super synchronizeOnCommandBuffer:cb];
    if (!self.isTemporary) return;
    NSMutableArray *copies = [NSMutableArray arrayWithCapacity:self.resourceCount];
    id<MTLBlitCommandEncoder> encoder = [cb blitCommandEncoder];
    CNNRequire(encoder != nil, @"Could not open a dropout mask readback encoder");
    for (NSUInteger i = 0; i < self.resourceCount; ++i) {
        id<MTLBuffer> mask = (id)[self resourceAtIndex:i allocateMemory:YES];
        id<MTLBuffer> copy = CNNSharedBuffer(cb.device, mask.length);
        [encoder copyFromBuffer:mask sourceOffset:0 toBuffer:copy destinationOffset:0 size:mask.length];
        MPSImageKeepAlive(cb, @[mask]);
        [copies addObject:copy];
    }
    [encoder endEncoding];
    MPSImageKeepAlive(cb, copies);
    self.mpsReadback = copies;
}
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states
    forKernel:(MPSKernel *)kernel suggestedDescriptor:(MPSImageDescriptor *)descriptor {
    if ([kernel isKindOfClass:[MPSCNNDropoutGradient class]]) {
        NSUInteger item = self.resourceCount > 1 ? CNNBatchIndex() : 0;
        NSData *bytes = self.mpsRecords[@(item)];
        if (bytes.length == sizeof(DropoutRecord)) {
            DropoutRecord record;
            [bytes getBytes:&record length:sizeof(record)];
            MPSCNNDropoutGradient *gradient = (id)kernel;
            gradient.primaryOffset = (MPSOffset){record.output.x, record.output.y, record.output.image};
            gradient.secondaryOffset = gradient.primaryOffset;
            gradient.primarySourceFeatureChannelOffset = record.outputOffset;
            gradient.primarySourceFeatureChannelMaxCount = record.output.channels;
        }
    }
    return descriptor;
}
- (NSData *)maskData {
    CNNRequire(self.mpsRecords.count > 0, @"The dropout mask has not been encoded");
    CNNRequire(!self.isTemporary || self.mpsReadback, @"Synchronize the temporary dropout mask before reading it");
    NSMutableData *data = [NSMutableData data];
    // GUESS: Export float32 masks in image, channel, row, column order.
    for (NSUInteger i = 0; i < self.resourceCount; ++i) {
        id<MTLBuffer> mask = self.isTemporary ? self.mpsReadback[i] : (id)[self resourceAtIndex:i allocateMemory:NO];
        [data appendBytes:mask.contents length:mask.length];
    }
    return [[data copy] autorelease];
}
#endif
@end

@implementation MPSCNNDropout {
#if __OBJC2__
    DropoutConfig _config;
    uint32_t _sequence;
#endif
}
#if __OBJC2__
DROPOUT_CONFIG

- (BOOL)isResultStateReusedAcrossBatch { return YES; }
- (MPSCNNDropoutGradientState *)mpsMakeState:(id<MTLCommandBuffer>)cb sources:(NSArray<MPSImage *> *)sources
    destinations:(NSArray<MPSImage *> *)destinations {
    if (!destinations.count) return nil;
    MPSStateResourceList *resources = [MPSStateResourceList resourceList];
    NSMutableArray *buffers = [NSMutableArray arrayWithCapacity:destinations.count];
    for (NSUInteger i = 0; i < destinations.count; ++i) {
        NSUInteger length = maskLength(destinations[i], [self mpsOutputChannels:@[sources[i]]]);
        if (cb) [resources appendBuffer:length];
        else [buffers addObject:CNNSharedBuffer(self.device, length)];
    }
    MPSCNNDropoutGradientState *state = cb ?
        [MPSCNNDropoutGradientState temporaryStateWithCommandBuffer:cb resourceList:resources] :
        [[[MPSCNNDropoutGradientState alloc] initWithResources:buffers] autorelease];
    state.mpsRecords = [NSMutableDictionary dictionary];
    return state;
}
- (MPSCNNDropoutGradientState *)resultStateForSourceImage:(MPSImage *)src sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst {
    return [self mpsMakeState:nil sources:@[src] destinations:@[dst]];
}
- (MPSCNNDropoutGradientState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)src
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst {
    return [self mpsMakeState:cb sources:@[src] destinations:@[dst]];
}
- (MPSCNNDropoutGradientState *)resultStateBatchForSourceImage:(MPSImageBatch *)sources
    sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations {
    CNNCheckBatch(sources, destinations.count);
    CNNCheckBatch(destinations, destinations.count);
    return [self mpsMakeState:nil sources:sources destinations:destinations];
}
- (MPSCNNDropoutGradientStateBatch *)temporaryResultStateBatchForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImageBatch *)sources
    sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations {
    CNNCheckBatch(sources, destinations.count);
    CNNCheckBatch(destinations, destinations.count);
    MPSCNNDropoutGradientState *state = [self mpsMakeState:cb sources:sources destinations:destinations];
    NSMutableArray *batch = [NSMutableArray arrayWithCapacity:destinations.count];
    for (NSUInteger i = 0; i < destinations.count; ++i) [batch addObject:state];
    return batch.count ? batch : nil;
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)sources
    destinationStates:(MPSStateBatch **)states destinationStateIsTemporary:(BOOL)temporary {
    if (!states) return [super encodeBatchToCommandBuffer:cb sourceImages:sources destinationStates:NULL destinationStateIsTemporary:temporary];
    CNNCheckBatch(sources, sources.count);
    NSMutableArray *destinations = [NSMutableArray arrayWithCapacity:sources.count];
    NSMutableArray *records = [NSMutableArray arrayWithCapacity:sources.count];
    CNNBeginBatch();
    @try {
        for (NSUInteger i = 0; i < sources.count; ++i) {
            CNNSetBatchIndex(i);
            [destinations addObject:CNNAllocate(self, cb, @[sources[i]], nil)];
        }
        // GUESS: Share one state and store a separate mask for each image.
        MPSCNNDropoutGradientState *state = [self mpsMakeState:temporary ? cb : nil sources:sources destinations:destinations];
        for (NSUInteger i = 0; i < sources.count; ++i) {
            CNNSetBatchIndex(i);
            [self encodeToCommandBuffer:cb sourceImage:sources[i] destinationState:state destinationImage:destinations[i]];
            [records addObject:state];
        }
    } @finally {
        CNNEndBatch();
    }
    *states = records.count ? records : nil;
    return destinations;
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNDropoutPass p = {0};
    p.dst = CNNOutput(self, dst, [self mpsOutputChannels:images]);
    p.src = CNNImage(images[0], *[self mpsSourceAtIndex:0], p.dst.count);
    p.probability = self.keepProbability;
    uint64_t seed = self.seed;
    p.seed = (uint32_t)(seed ^ (seed >> 32));
    p.sequence = _sequence++;
    p.width = CNNSize(dst.width);
    p.height = CNNSize(dst.height);
    p.channels = p.dst.channels;
    p.strideX = CNNSize(self.maskStrideInPixels.width);
    p.strideY = CNNSize(self.maskStrideInPixels.height);
    p.strideC = CNNSize(self.maskStrideInPixels.depth);
    id<MTLBuffer> mask;
    if (state) {
        CNNRequire([state isKindOfClass:[MPSCNNDropoutGradientState class]], @"Dropout requires a dropout gradient state");
        MPSCNNDropoutGradientState *record = (id)state;
        NSUInteger item = record.resourceCount > 1 ? CNNBatchIndex() : 0;
        mask = (id)[record resourceAtIndex:item allocateMemory:YES];
        CNNRequire(mask.length >= maskLength(dst, p.channels), @"Dropout mask buffer is too small");
        p.writeMask = YES;
        DropoutRecord metadata = {p.dst, p.width, p.height, CNNSize(dst.numberOfImages), CNNSize(self.destinationFeatureChannelOffset)};
        record.mpsRecords[@(item)] = [NSData dataWithBytes:&metadata length:sizeof(metadata)];
        [record mpsSetSource:images[0] destination:dst kernel:self];
        MPSImageKeepAlive(cb, @[mask]);
        id<MTLBlitCommandEncoder> encoder = [cb blitCommandEncoder];
        CNNRequire(encoder != nil, @"Could not open a dropout mask initialization encoder");
        [encoder fillBuffer:mask range:NSMakeRange(0, mask.length) value:0];
        [encoder endEncoding];
    } else {
        mask = CNNSharedBuffer(self.device, sizeof(float));
    }
    CNNDispatch(self, cb, shader, @"cnnDropout", images, dst, &p, sizeof(p), @[mask], NULL, CNNGrid(p.dst));
}
#endif
@end

@implementation MPSCNNDropoutGradient {
#if __OBJC2__
    DropoutConfig _config;
#endif
}
#if __OBJC2__
DROPOUT_CONFIG
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNRequire([state isKindOfClass:[MPSCNNDropoutGradientState class]], @"Dropout gradient requires the forward dropout state");
    MPSCNNDropoutGradientState *record = (id)state;
    NSUInteger item = record.resourceCount > 1 ? CNNBatchIndex() : 0;
    NSData *bytes = record.mpsRecords[@(item)];
    CNNRequire(bytes.length == sizeof(DropoutRecord), @"The forward dropout mask has not been encoded");
    DropoutRecord metadata;
    [bytes getBytes:&metadata length:sizeof(metadata)];
    CNNDropoutPass p = {0};
    p.dst = CNNOutput(self, dst, [self mpsOutputChannels:images]);
    CNNSource incoming = *[self mpsSourceAtIndex:0];
    CNNRequire(incoming.offset.z >= 0 && (NSUInteger)incoming.offset.z <= images[0].numberOfImages,
        @"Dropout incoming gradient image offset is out of bounds");
    p.gradientCount = CNNSize(MIN(p.dst.count, images[0].numberOfImages - (NSUInteger)incoming.offset.z));
    p.src = CNNImage(images[0], incoming, p.gradientCount);
    p.width = metadata.width;
    p.height = metadata.height;
    p.channels = metadata.output.channels;
    p.clipX = metadata.output.x;
    p.clipY = metadata.output.y;
    p.clipWidth = metadata.output.width;
    p.clipHeight = metadata.output.height;
    p.probability = self.keepProbability;
    MPSOffset offset = self.secondaryOffset;
    p.maskX = MPSImageShaderOffset(offset.x);
    p.maskY = MPSImageShaderOffset(offset.y);
    CNNRequire(offset.z >= 0 && (NSUInteger)offset.z <= metadata.count, @"Dropout mask image offset is out of bounds");
    p.maskImage = CNNSize(offset.z);
    p.clipImage = metadata.output.image;
    p.clipCount = metadata.output.count;
    p.maskChannel = CNNSize(self.secondarySourceFeatureChannelOffset);
    id<MTLBuffer> mask = (id)[record resourceAtIndex:item allocateMemory:YES];
    CNNDispatch(self, cb, shader, @"cnnDropoutGradient", @[images[0]], dst, &p, sizeof(p), @[mask], NULL, CNNGrid(p.dst));
}
#endif
@end
