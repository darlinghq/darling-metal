// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNLossInternal.h"
#import <MetalPerformanceShaders/MPSCNNLoss.h>

#if __OBJC2__
#import "MPSCNNLossTypes.h"

static NSString *const lossSource = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-output.metal.inc"
#include "mps/cnn-loss.metal.inc"
;

typedef NS_ENUM(uint32_t, LossOutput) {
    LossElements, LossScalar, LossPredictionGradient, LossLabelGradient
};

@interface MPSCNNLossDescriptor () <NSSecureCoding>
@end

@implementation MPSCNNLossDescriptor

+ (instancetype)cnnLossDescriptorWithType:(MPSCNNLossType)type reductionType:(MPSCNNReductionType)reduction {
    MPSCNNLossDescriptor *descriptor = [[[self alloc] mpsInitLossDescriptor] autorelease];
    descriptor.lossType = type;
    descriptor.reductionType = reduction;
    return descriptor;
}

- (instancetype)mpsInitLossDescriptor {
    if ((self = [super init])) {
        _weight = 1;
        _numberOfClasses = 1;
        _epsilon = 1e-7f;
        _delta = 1;
    }
    return self;
}

+ (BOOL)supportsSecureCoding { return YES; }

- (void)encodeWithCoder:(NSCoder *)coder {
    // A keyed archive of the descriptor parameters (Darling's format).
    [coder encodeInt32:self.lossType forKey:@"type"];
    [coder encodeInt32:self.reductionType forKey:@"reduction"];
    [coder encodeBool:self.reduceAcrossBatch forKey:@"across"];
    [coder encodeInt64:(int64_t)self.numberOfClasses forKey:@"classes"];
    [coder encodeFloat:self.weight forKey:@"weight"];
    [coder encodeFloat:self.labelSmoothing forKey:@"smoothing"];
    [coder encodeFloat:self.epsilon forKey:@"epsilon"];
    [coder encodeFloat:self.delta forKey:@"delta"];
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [self mpsInitLossDescriptor])) {
        self.lossType = [coder decodeInt32ForKey:@"type"];
        self.reductionType = [coder decodeInt32ForKey:@"reduction"];
        self.reduceAcrossBatch = [coder decodeBoolForKey:@"across"];
        self.numberOfClasses = (NSUInteger)[coder decodeInt64ForKey:@"classes"];
        self.weight = [coder decodeFloatForKey:@"weight"];
        self.labelSmoothing = [coder decodeFloatForKey:@"smoothing"];
        self.epsilon = [coder decodeFloatForKey:@"epsilon"];
        self.delta = [coder decodeFloatForKey:@"delta"];
    }
    return self;
}
@end

MPSCNNLossDescriptor *CNNLossSnapshot(MPSCNNLossDescriptor *source) {
    CNNRequire(source != nil, @"A CNN loss requires a descriptor");
    MPSCNNLossDescriptor *copy = [MPSCNNLossDescriptor cnnLossDescriptorWithType:source.lossType reductionType:source.reductionType];
    copy.reduceAcrossBatch = source.reduceAcrossBatch;
    copy.numberOfClasses = source.numberOfClasses;
    copy.weight = source.weight;
    copy.labelSmoothing = source.labelSmoothing;
    copy.epsilon = source.epsilon;
    copy.delta = source.delta;
    return copy;
}

@implementation MPSCNNLossDataDescriptor {
    NSData *_data;
}

- (instancetype)mpsInitWithData:(NSData *)data layout:(MPSDataLayout)layout size:(MTLSize)size {
    BOOL planar = layout == MPSDataLayoutFeatureChannelsxHeightxWidth;
    if (!data || !size.width || !size.height || !size.depth ||
        (!planar && layout != MPSDataLayoutHeightxWidthxFeatureChannels)) {
        [self release];
        return nil;
    }
    NSUInteger row, plane, bytes;
    if (__builtin_mul_overflow(size.width, planar ? sizeof(float) : size.depth, &row) ||
        (!planar && __builtin_mul_overflow(row, sizeof(float), &row)) ||
        __builtin_mul_overflow(row, size.height, &plane) ||
        __builtin_mul_overflow(plane, planar ? size.depth : 1, &bytes) || data.length < bytes) {
        [self release];
        return nil;
    }
    if ((self = [super init])) {
        _data = [data copy];
        _layout = layout;
        _size = size;
        _bytesPerRow = row;
        _bytesPerImage = plane;
    }
    return self;
}

+ (MPSCNNLossDataDescriptor *)cnnLossDataDescriptorWithData:(NSData *)data layout:(MPSDataLayout)layout size:(MTLSize)size {
    return [[[self alloc] mpsInitWithData:data layout:layout size:size] autorelease];
}

- (MPSImage *)mpsImageWithDevice:(id<MTLDevice>)device {
    BOOL planar = _layout == MPSDataLayoutFeatureChannelsxHeightxWidth;
    NSUInteger row = _size.width * sizeof(float) * (planar ? 1 : _size.depth);
    NSUInteger end = MPSCheckedAdd(MPSCheckedMultiply(_size.height - 1, _bytesPerRow), row);
    CNNRequire(_bytesPerRow >= row && _bytesPerImage >= end, @"Loss data strides are too small");
    if (planar)
        end = MPSCheckedAdd(end, MPSCheckedMultiply(_size.depth - 1, _bytesPerImage));
    CNNRequire(_data.length >= end, @"Loss data does not contain its declared dimensions");
    MPSImageDescriptor *descriptor = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
        width:_size.width height:_size.height featureChannels:_size.depth];
    MPSImage *image = [[[MPSImage alloc] initWithDevice:device imageDescriptor:descriptor] autorelease];
    CNNRequire(image != nil, @"Could not allocate a CNN loss data image");
    [image writeBytes:_data.bytes dataLayout:_layout bytesPerRow:_bytesPerRow bytesPerImage:_bytesPerImage
        region:MTLRegionMake2D(0, 0, _size.width, _size.height)
        featureChannelInfo:(MPSImageReadWriteParams){0, _size.depth} imageIndex:0];
    return image;
}

- (void)dealloc {
    [_data release];
    [super dealloc];
}
@end

@implementation MPSCNNLossLabels {
    MPSImage *_loss, *_labels, *_weights;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device labelsDescriptor:(MPSCNNLossDataDescriptor *)labels {
    return [self initWithDevice:device lossImageSize:MTLSizeMake(1, 1, 1) labelsDescriptor:labels weightsDescriptor:nil];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device lossImageSize:(MTLSize)size
    labelsDescriptor:(MPSCNNLossDataDescriptor *)labels weightsDescriptor:(MPSCNNLossDataDescriptor *)weights {
    return [self initWithDevice:device lossImageSize:size labelsImage:[labels mpsImageWithDevice:device]
        weightsImage:[weights mpsImageWithDevice:device]];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device lossImageSize:(MTLSize)size
    labelsImage:(MPSImage *)labels weightsImage:(MPSImage *)weights {
    BOOL scalar = size.width == 1 && size.height == 1 && size.depth == 1;
    if (!device || labels.device != device || (weights && weights.device != device) ||
        (!scalar && (size.width != labels.width || size.height != labels.height || size.depth != labels.featureChannels))) {
        [self release];
        return nil;
    }
    if ((self = [super initWithResource:nil])) {
        MPSImageDescriptor *desc = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
            width:size.width height:size.height featureChannels:size.depth numberOfImages:labels.numberOfImages
            usage:MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite];
        _loss = [[MPSImage alloc] initWithDevice:device imageDescriptor:desc];
        if (!_loss) {
            [self release];
            return nil;
        }
        _labels = [labels retain];
        _weights = [weights retain];
    }
    return self;
}

- (MPSImage *)lossImage { return _loss; }
- (MPSImage *)labelsImage { return _labels; }
- (MPSImage *)weightsImage { return _weights; }

- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)cb {
    [super synchronizeOnCommandBuffer:cb];
    [_loss synchronizeOnCommandBuffer:cb];
}

- (NSUInteger)resourceSize {
    return MPSCheckedAdd(_loss.resourceSize, MPSCheckedAdd(_labels.resourceSize, _weights.resourceSize));
}

- (void)dealloc {
    [_loss release];
    [_labels release];
    [_weights release];
    [super dealloc];
}
@end

__attribute__((visibility("hidden")))
@interface MPSLossGradientRecord : MPSNNGradientState {
@public
    MPSCNNLossDescriptor *descriptor;
}
@end

@implementation MPSLossGradientRecord
- (void)dealloc {
    [descriptor release];
    [super dealloc];
}
@end

static CNNImageInfo lossImageInfo(MPSImage *image) {
    CNNSource source = {.channelLimit = NSUIntegerMax, .width = 1, .height = 1,
        .strideX = 1, .strideY = 1, .dilationX = 1, .dilationY = 1};
    return CNNImage(image, source, image.numberOfImages);
}

static BOOL sameSize(MPSImage *a, MPSImage *b) {
    return a.width == b.width && a.height == b.height && a.featureChannels == b.featureChannels &&
        a.numberOfImages == b.numberOfImages;
}

static CNNLossPass lossPass(MPSCNNLossDescriptor *d, MPSImage *src, MPSImage *labels, MPSImage *weights,
    MPSImage *incoming, LossOutput mode, id<MTLCommandBuffer> cb) {
    CNNRequire(d.lossType < MPSCNNLossTypeCount && d.reductionType >= MPSCNNReductionTypeNone &&
        d.reductionType < MPSCNNReductionTypeCount && d.numberOfClasses > 0 &&
        (d.lossType != MPSCNNLossTypeCosineDistance || d.reductionType == MPSCNNReductionTypeSum),
        @"Invalid CNN loss type, reduction or class count");
    CNNRequire(src && labels && sameSize(src, labels), @"CNN labels must match the predictions");
    CNNRequire(!weights || ((weights.width == src.width || weights.width == 1) &&
        (weights.height == src.height || weights.height == 1) && (weights.featureChannels == src.featureChannels ||
        weights.featureChannels == 1) && weights.numberOfImages == src.numberOfImages),
        @"CNN loss weights must match or broadcast to the predictions");
    for (MPSImage *image in @[src, labels, weights ?: labels, incoming ?: labels]) {
        [image mpsCheckCommandBuffer:cb];
    }
    if (incoming) {
        BOOL scalar = incoming.width == 1 && incoming.height == 1 && incoming.featureChannels == 1;
        CNNRequire(d.reductionType == MPSCNNReductionTypeNone ? sameSize(src, incoming) :
            (scalar && (d.reduceAcrossBatch || incoming.numberOfImages == src.numberOfImages)),
            @"CNN loss gradient must match the forward loss shape");
    }
    return (CNNLossPass){
        .prediction = lossImageInfo(src), .labels = lossImageInfo(labels),
        .weights = lossImageInfo(weights ?: labels), .incoming = lossImageInfo(incoming ?: labels),
        .images = CNNSize(src.numberOfImages), .type = d.lossType, .reduction = d.reductionType, .mode = mode,
        .weightPresent = weights != nil, .gradPresent = incoming != nil, .classes = CNNSize(d.numberOfClasses),
        .weight = d.weight, .smoothing = d.labelSmoothing, .epsilon = d.epsilon, .delta = d.delta
    };
}

static void lossDispatch(MPSKernel<MPSCNNInternal> *kernel, id<MTLCommandBuffer> cb, MPSImage *src, MPSImage *labels,
    MPSImage *weights, MPSImage *incoming, MPSImage *dst, CNNLossPass p, id<MTLBuffer> partials) {
    NSArray *images = @[src, labels, weights ?: labels, incoming ?: labels];
    [dst mpsCheckCommandBuffer:cb];
    for (MPSImage *image in images)
        CNNRequire(image.mpsBackingTexture != dst.mpsBackingTexture, @"A CNN loss output may not alias an input");
    BOOL scalar = dst.width == 1 && dst.height == 1 && dst.featureChannels == 1 && dst.numberOfImages == src.numberOfImages;
    CNNRequire(p.mode == LossScalar ? scalar : sameSize(src, dst), @"Incorrect CNN loss destination shape");
    p.dst = CNNOutput(kernel, dst, dst.featureChannels);
    CNNDispatch(kernel, cb, lossSource, @"nnLoss", images, dst, &p, sizeof(p), @[partials], NULL, CNNGrid(p.dst));
}

static id<MTLBuffer> lossPartials(MPSKernel *kernel, NSUInteger slots) {
    id<MTLBuffer> buffer = [[kernel.device newBufferWithLength:MPSCheckedMultiply(MAX(1, slots), 2 * sizeof(float))
        options:MTLResourceStorageModePrivate] autorelease];
    CNNRequire(buffer != nil, @"Could not allocate CNN loss partial sums");
    return buffer;
}

static void checkLossBatch(NSArray *batch, NSUInteger count) {
    CNNRequire(batch.count == count, @"CNN loss batch counts must match");
}

static MPSImage *lossWeightAt(NSArray *weights, NSUInteger index) {
    id image = weights ? weights[index] : nil;
    return image == [NSNull null] ? nil : image;
}

static void consumeLossInputs(NSArray *images, NSArray *labels, NSArray *weights, NSArray *incoming, NSArray *states) {
    CNNBeginBatch();
    @try {
        for (NSArray *batch in @[images ?: @[], labels ?: @[], weights ?: @[], incoming ?: @[]])
            for (MPSImage *image in batch)
                if ((id)image != [NSNull null])
                    CNNConsumeImage(image);
        for (MPSState *state in states)
            CNNConsumeState(state);
    } @finally {
        CNNEndBatch();
    }
}

static void encodeLoss(MPSKernel<MPSCNNInternal> *kernel, id<MTLCommandBuffer> cb, MPSCNNLossDescriptor *d,
    NSArray<MPSImage *> *src, NSArray<MPSImage *> *labels, NSArray<MPSImage *> *weights,
    NSArray<MPSImage *> *incoming, NSArray<MPSState *> *inputStates, NSArray<MPSImage *> *dst,
    NSArray<MPSImage *> *combinedGradients, LossOutput mode) {
    CNNRequire(cb.device == kernel.device, @"CNN loss command buffer uses another device");
    NSUInteger count = src.count;
    checkLossBatch(labels, count);
    checkLossBatch(dst, count);
    CNNRequire(!weights || weights.count == count, @"Wrong number of CNN loss weight images");
    if (incoming) checkLossBatch(incoming, count);
    if (inputStates) checkLossBatch(inputStates, count);
    if (combinedGradients) checkLossBatch(combinedGradients, count);
    if (!count)
        return;

    NSUInteger slots = d.reduceAcrossBatch && d.reductionType != MPSCNNReductionTypeNone ? count : 0;
    id<MTLBuffer> partials = lossPartials(kernel, slots);
    NSMutableData *params = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(CNNLossPass))];
    CNNLossPass *passes = params.mutableBytes;
    for (NSUInteger i = 0; i < count; ++i) {
        MPSState *record = inputStates ? inputStates[i] : nil;
        [record mpsCheckCommandBuffer:cb];
        CNNRequire(!record || [record isKindOfClass:[MPSLossGradientRecord class]], @"Incorrect CNN loss gradient state");
        MPSCNNLossDescriptor *settings = record ? ((MPSLossGradientRecord *)record)->descriptor : d;
        MPSImage *upstream = incoming ? incoming[slots ? 0 : i] : nil;
        passes[i] = lossPass(settings, src[i], labels[i], lossWeightAt(weights, i), upstream, mode, cb);
        passes[i].slot = CNNSize(i);
        passes[i].slots = CNNSize(slots);
        passes[i].suppress = i != 0;
    }
    if (slots) {
        for (NSUInteger i = 0; i < count; ++i) {
            CNNDispatch(kernel, cb, lossSource, @"nnLossPartial", @[src[i], labels[i], lossWeightAt(weights, i) ?: labels[i]],
                nil, &passes[i], sizeof(passes[i]), @[partials], NULL, MTLSizeMake(1, 1, 1));
        }
    }
    for (NSUInteger i = 0; i < count; ++i) {
        MPSImage *w = lossWeightAt(weights, i), *upstream = incoming ? incoming[slots ? 0 : i] : nil;
        lossDispatch(kernel, cb, src[i], labels[i], w, upstream, dst[i], passes[i], partials);
        if (combinedGradients) {
            CNNLossPass p = passes[i];
            p.mode = LossPredictionGradient;
            lossDispatch(kernel, cb, src[i], labels[i], w, nil, combinedGradients[i], p, partials);
        }
    }
    consumeLossInputs(src, labels, weights, incoming, inputStates);
}

static MPSImageDescriptor *lossDescriptor(MPSImage *image, BOOL scalar) {
    return [MPSImageDescriptor imageDescriptorWithChannelFormat:image.featureChannelFormat
        width:scalar ? 1 : image.width height:scalar ? 1 : image.height featureChannels:scalar ? 1 : image.featureChannels
        numberOfImages:image.numberOfImages usage:MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite];
}

static MPSImageBatch *allocateLoss(MPSKernel<MPSCNNInternal> *kernel, id<MTLCommandBuffer> cb,
    MPSImageBatch *sources, BOOL scalar) {
    NSMutableArray *output = [NSMutableArray arrayWithCapacity:sources.count];
    for (MPSImage *image in sources) {
        MPSImage *result = [kernel.destinationImageAllocator imageForCommandBuffer:cb
            imageDescriptor:lossDescriptor(image, scalar) kernel:kernel];
        CNNRequire(result != nil, @"Could not allocate a CNN loss output");
        [output addObject:result];
    }
    return output;
}

#define LOSS_CONFIG \
- (instancetype)initWithDevice:(id<MTLDevice>)device lossDescriptor:(MPSCNNLossDescriptor *)descriptor { \
    if ((self = [super initWithDevice:device])) _descriptor = [CNNLossSnapshot(descriptor) retain]; \
    return self; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        _descriptor = [[coder decodeObjectOfClass:[MPSCNNLossDescriptor class] forKey:@"loss"] retain]; \
        if (!_descriptor) { [self release]; return nil; } \
        if ([self isKindOfClass:[MPSNNLossGradient class]]) \
            ((MPSNNLossGradient *)self).computeLabelGradients = [coder decodeBoolForKey:@"labelsGradient"]; \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [coder encodeObject:_descriptor forKey:@"loss"]; \
    if ([self isKindOfClass:[MPSNNLossGradient class]]) \
        [coder encodeBool:((MPSNNLossGradient *)self).computeLabelGradients forKey:@"labelsGradient"]; \
} \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    id copy = [[[self class] allocWithZone:zone] initWithDevice:device lossDescriptor:_descriptor]; \
    if ([self isKindOfClass:[MPSNNLossGradient class]]) \
        [copy setComputeLabelGradients:((MPSNNLossGradient *)self).computeLabelGradients]; \
    return copy; \
} \
- (void)dealloc { [_descriptor release]; [super dealloc]; } \
- (MPSCNNLossType)lossType { return _descriptor.lossType; } \
- (MPSCNNReductionType)reductionType { return _descriptor.reductionType; } \
- (BOOL)reduceAcrossBatch { return _descriptor.reduceAcrossBatch; } \
- (NSUInteger)numberOfClasses { return _descriptor.numberOfClasses; } \
- (float)weight { return _descriptor.weight; } \
- (float)labelSmoothing { return _descriptor.labelSmoothing; } \
- (float)epsilon { return _descriptor.epsilon; } \
- (float)delta { return _descriptor.delta; }

#define LOSS_SETTERS \
- (void)setWeight:(float)value { _descriptor.weight = value; } \
- (void)setLabelSmoothing:(float)value { _descriptor.labelSmoothing = value; } \
- (void)setEpsilon:(float)value { _descriptor.epsilon = value; } \
- (void)setDelta:(float)value { _descriptor.delta = value; }

@implementation MPSCNNLoss {
    MPSCNNLossDescriptor *_descriptor;
}
LOSS_CONFIG

- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)images
    labels:(MPSCNNLossLabelsBatch *)labels destinationImages:(MPSImageBatch *)destinations {
    checkLossBatch(labels, images.count);
    NSMutableArray *targets = [NSMutableArray arrayWithCapacity:labels.count];
    NSMutableArray *weights = [NSMutableArray arrayWithCapacity:labels.count];
    NSMutableArray *values = [NSMutableArray arrayWithCapacity:labels.count];
    BOOL hasWeights = NO;
    for (MPSCNNLossLabels *state in labels) {
        [state mpsCheckCommandBuffer:cb];
        [targets addObject:state.labelsImage];
        [weights addObject:state.weightsImage ?: (id)[NSNull null]];
        [values addObject:state.lossImage];
        hasWeights |= state.weightsImage != nil;
    }
    encodeLoss(self, cb, _descriptor, images, targets, hasWeights ? weights : nil, nil, nil, values, destinations,
        self.reductionType == MPSCNNReductionTypeNone ? LossElements : LossScalar);
}

- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)images
    labels:(MPSCNNLossLabelsBatch *)labels {
    MPSImageBatch *outputs = allocateLoss(self, cb, images, NO);
    [self encodeBatchToCommandBuffer:cb sourceImages:images labels:labels destinationImages:outputs];
    return outputs;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)image labels:(MPSCNNLossLabels *)labels
    destinationImage:(MPSImage *)destination {
    [self encodeBatchToCommandBuffer:cb sourceImages:@[image] labels:@[labels] destinationImages:@[destination]];
}

- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)image labels:(MPSCNNLossLabels *)labels {
    return [self encodeBatchToCommandBuffer:cb sourceImages:@[image] labels:@[labels]].firstObject;
}
@end

@implementation MPSNNForwardLoss {
    MPSCNNLossDescriptor *_descriptor;
}
LOSS_CONFIG
LOSS_SETTERS

- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)images
    labels:(MPSImageBatch *)labels weights:(MPSImageBatch *)weights destinationStates:(MPSStateBatch *)states
    destinationImages:(MPSImageBatch *)destinations {
    if (states) checkLossBatch(states, images.count);
    for (MPSLossGradientRecord *state in states) {
        [state mpsCheckCommandBuffer:cb];
        CNNRequire([state isKindOfClass:[MPSLossGradientRecord class]], @"Use a forward loss result state");
        MPSCNNLossDescriptor *snapshot = [CNNLossSnapshot(_descriptor) retain];
        [state->descriptor release];
        state->descriptor = snapshot;
    }
    encodeLoss(self, cb, _descriptor, images, labels, weights, nil, nil, destinations, nil,
        self.reductionType == MPSCNNReductionTypeNone ? LossElements : LossScalar);
}

- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)images
    labels:(MPSImageBatch *)labels weights:(MPSImageBatch *)weights destinationStates:(MPSStateBatch **)outStates
    destinationStateIsTemporary:(BOOL)temporary {
    return [self mpsEncodeGraph:cb images:images labels:labels weights:weights states:outStates temporary:temporary weightCallback:nil];
}

- (MPSImageBatch *)mpsEncodeGraph:(id<MTLCommandBuffer>)cb images:(MPSImageBatch *)images labels:(MPSImageBatch *)labels
    weights:(MPSImageBatch *)weights states:(MPSStateBatch **)outStates temporary:(BOOL)temporary
    weightCallback:(CNNGraphLossWeight)callback {
    MPSImageBatch *outputs = allocateLoss(self, cb, images, self.reductionType != MPSCNNReductionTypeNone);
    NSMutableArray *states = outStates ? [NSMutableArray arrayWithCapacity:images.count] : nil;
    if (states) {
        for (NSUInteger i = 0; i < images.count; ++i) {
            MPSState *state = temporary ? [MPSLossGradientRecord temporaryStateWithCommandBuffer:cb] :
                [[[MPSLossGradientRecord alloc] initWithResource:nil] autorelease];
            [states addObject:state];
        }
    }
    float previous = self.weight;
    if (callback && images.count)
        self.weight = callback(images.firstObject, outputs.firstObject);
    @try {
        [self encodeBatchToCommandBuffer:cb sourceImages:images labels:labels weights:weights destinationStates:states
            destinationImages:outputs];
    } @finally {
        self.weight = previous;
    }
    if (outStates)
        *outStates = states;
    return outputs;
}
@end

@implementation MPSNNLossGradient {
    MPSCNNLossDescriptor *_descriptor;
}
LOSS_CONFIG
LOSS_SETTERS

- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradients:(MPSImageBatch *)gradients
    sourceImages:(MPSImageBatch *)images labels:(MPSImageBatch *)labels weights:(MPSImageBatch *)weights
    sourceStates:(MPSStateBatch *)states destinationGradients:(MPSImageBatch *)destinations {
    encodeLoss(self, cb, _descriptor, images, labels, weights, gradients, states, destinations, nil,
        self.computeLabelGradients ? LossLabelGradient : LossPredictionGradient);
}

- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradients:(MPSImageBatch *)gradients
    sourceImages:(MPSImageBatch *)images labels:(MPSImageBatch *)labels weights:(MPSImageBatch *)weights
    sourceStates:(MPSStateBatch *)states {
    return [self mpsEncodeGraph:cb gradients:gradients images:images labels:labels weights:weights states:states
        weightCallback:nil];
}

- (MPSImageBatch *)mpsEncodeGraph:(id<MTLCommandBuffer>)cb gradients:(MPSImageBatch *)gradients images:(MPSImageBatch *)images
    labels:(MPSImageBatch *)labels weights:(MPSImageBatch *)weights states:(MPSStateBatch *)states
    weightCallback:(CNNGraphLossWeight)callback {
    MPSImageBatch *outputs = allocateLoss(self, cb, images, NO);
    float previous = self.weight;
    if (callback && images.count)
        self.weight = callback(images.firstObject, outputs.firstObject);
    @try {
        [self encodeBatchToCommandBuffer:cb sourceGradients:gradients sourceImages:images labels:labels weights:weights
            sourceStates:states destinationGradients:outputs];
    } @finally {
        self.weight = previous;
    }
    return outputs;
}

@end

#undef LOSS_CONFIG
#undef LOSS_SETTERS

void CNNFillGradientImage(MPSKernel<MPSCNNInternal> *kernel, id<MTLCommandBuffer> cb,
    MPSImage *image, float value, MTLRegion clip) {
    MTLRegion previousClip = kernel.clipRect;
    kernel.clipRect = clip;
    CNNGradientFillPass pass = {CNNOutput(kernel, image, image.featureChannels - kernel.destinationFeatureChannelOffset), value};
    kernel.clipRect = previousClip;
    CNNDispatch(kernel, cb, lossSource, @"nnInitialGradient", @[], image, &pass, sizeof(pass), nil, NULL, CNNGrid(pass.dst));
}

@implementation MPSNNInitialGradient
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device];
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state
    destination:(MPSImage *)destination {
    CNNFillGradientImage(self, cb, destination, 1, self.clipRect);
}
@end

#else
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
@implementation MPSCNNLossDataDescriptor
@end
@implementation MPSCNNLossDescriptor
@end
@implementation MPSCNNLossLabels
@end
@implementation MPSCNNLoss
@end
@implementation MPSNNForwardLoss
@end
@implementation MPSNNLossGradient
@end
@implementation MPSNNInitialGradient
@end
#endif
