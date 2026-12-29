// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNNormalizationInternal.h"

#if __OBJC2__
#import <float.h>
#import <math.h>

static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-output.metal.inc"
#include "mps/cnn-activation.metal.inc"
#include "mps/cnn-normalize.metal.inc"
;

// GUESS: Expose normalization parameters and gradients as float32 channel arrays.
NSUInteger CNNNormFloatBytes(NSUInteger channels) {
    CNNRequire(channels != 0, @"Normalization requires at least one feature channel");
    return MPSCheckedMultiply(channels, sizeof(float));
}

MPSState *CNNNormAllocateState(Class cls, id<MTLDevice> device, id<MTLCommandBuffer> cb,
                              const NSUInteger *lengths, NSUInteger count) {
    if (cb) {
        CNNRequire(cb.device == device, @"Normalization state and command buffer must use one device");
        MPSStateResourceList *list = [MPSStateResourceList resourceList];
        for (NSUInteger i = 0; i < count; ++i) [list appendBuffer:lengths[i]];
        return [cls temporaryStateWithCommandBuffer:cb resourceList:list];
    }
    NSMutableArray *buffers = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; ++i) [buffers addObject:CNNSharedBuffer(device, lengths[i])];
    return [[[cls alloc] initWithResources:buffers] autorelease];
}

static id<MTLBuffer> newValues(id<MTLDevice> device, NSUInteger channels, const float *data, float fallback) {
    NSUInteger length = CNNNormFloatBytes(channels);
    id<MTLBuffer> buffer = CNNSharedBuffer(device, length);
    if (data) {
        memcpy(buffer.contents, data, length);
    } else {
        float *values = buffer.contents;
        for (NSUInteger c = 0; c < channels; ++c) values[c] = fallback;
    }
    return buffer;
}

static BOOL loadSource(id source, CNNNormKind kind) {
    if (kind == NormGroup || ![source respondsToSelector:@selector(load)]) return YES;
    return [source load];
}

static void purgeSource(id source, CNNNormKind kind) {
    if (kind != NormGroup && [source respondsToSelector:@selector(purge)]) [source purge];
}

static void replaceBuffer(id<MTLBuffer> *slot, id<MTLBuffer> value) {
    [value retain];
    [*slot release];
    *slot = value;
}

static void validateGeometry(uint32_t channels, uint32_t groups, float epsilon) {
    CNNRequire(channels && groups && channels % groups == 0, @"Normalization channels must divide evenly into groups");
    CNNRequire(isfinite(epsilon) && epsilon >= 0.0f, @"Normalization epsilon must be finite and nonnegative");
}

static void validateUpdate(id<MTLCommandBuffer> cb, NSString *operation) {
    CNNRequire(!cb || cb.status == MTLCommandBufferStatusCompleted,
        [NSString stringWithFormat:@"Finish the GPU normalization update before %@", operation]);
}

__attribute__((visibility("hidden")))
@interface MPSCNNNormSnapshot : NSObject <MPSCNNBatchNormalizationDataSource, MPSCNNGroupNormalizationDataSource,
    MPSCNNInstanceNormalizationDataSource>
@property (nonatomic) NSUInteger numberOfGroups;
@property (nonatomic) NSUInteger numberOfFeatureChannels;
@property (nonatomic) float epsilon;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSData *gammaValues;
@property (nonatomic, copy) NSData *betaValues;
@property (nonatomic, copy) NSData *meanValues;
@property (nonatomic, copy) NSData *varianceValues;
@end

@implementation MPSCNNNormSnapshot
- (float *)gamma { return (float *)_gammaValues.bytes; }
- (float *)beta { return (float *)_betaValues.bytes; }
- (float *)mean { return (float *)_meanValues.bytes; }
- (float *)variance { return (float *)_varianceValues.bytes; }
- (BOOL)load { return YES; }
- (void)purge { }
- (id)copyWithZone:(NSZone *)zone {
    MPSCNNNormSnapshot *copy = [[[self class] allocWithZone:zone] init];
    copy.numberOfGroups = self.numberOfGroups;
    copy.numberOfFeatureChannels = self.numberOfFeatureChannels;
    copy.epsilon = self.epsilon;
    copy.label = self.label;
    copy.gammaValues = self.gammaValues;
    copy.betaValues = self.betaValues;
    copy.meanValues = self.meanValues;
    copy.varianceValues = self.varianceValues;
    return copy;
}
- (void)dealloc {
    [_gammaValues release];
    [_betaValues release];
    [_meanValues release];
    [_varianceValues release];
    [_label release];
    [super dealloc];
}
@end

static NSData *bufferData(id<MTLBuffer> buffer) {
    return buffer ? [NSData dataWithBytes:buffer.contents length:buffer.length] : nil;
}

@implementation MPSCNNNormConfiguration
- (BOOL)mpsLoad:(id)dataSource device:(id<MTLDevice>)device initial:(BOOL)initial weights:(BOOL)weights statistics:(BOOL)statistics {
    CNNRequire(dataSource != nil, @"Normalization requires a data source");
    if (!loadSource(dataSource, kind)) return NO;
    @try {
        uint32_t c = CNNSize([dataSource numberOfFeatureChannels]);
        uint32_t g = kind == NormGroup ? CNNSize([dataSource numberOfGroups]) : c;
        float e = [dataSource respondsToSelector:@selector(epsilon)] ? [dataSource epsilon] : FLT_MIN;
        // GUESS: Groups occupy consecutive feature channels.
        validateGeometry(c, g, e);
        CNNRequire(initial || (channels == c && groups == g), @"Reloaded normalization data must preserve its geometry");
        id<MTLBuffer> nextGamma = nil, nextBeta = nil, nextMean = nil, nextVariance = nil;
        const float *gData = NULL, *bData = NULL;
        if (weights) {
            gData = [(id<MPSCNNBatchNormalizationDataSource>)dataSource gamma];
            bData = [(id<MPSCNNBatchNormalizationDataSource>)dataSource beta];
            // GUESS: Missing scale, mean and variance use identity statistics.
            nextGamma = newValues(device, c, gData, 1.0f);
            nextBeta = newValues(device, c, bData, 0.0f);
        }
        if (statistics) {
            nextMean = newValues(device, c, [(id<MPSCNNBatchNormalizationDataSource>)dataSource mean], 0.0f);
            nextVariance = newValues(device, c, [(id<MPSCNNBatchNormalizationDataSource>)dataSource variance], 1.0f);
        }
        if (weights) {
            replaceBuffer(&gamma, nextGamma);
            replaceBuffer(&beta, nextBeta);
            hasGamma = gData != NULL;
            hasBeta = bData != NULL;
            [weightUpdate release];
            weightUpdate = nil;
        }
        if (statistics) {
            replaceBuffer(&mean, nextMean);
            replaceBuffer(&variance, nextVariance);
            [statisticsUpdate release];
            statisticsUpdate = nil;
        }
        if (initial) {
            channels = c;
            groups = g;
            epsilon = e;
            sourceLabel = [[dataSource label] copy];
        }
        [dataSource retain];
        [source release];
        source = dataSource;
    } @finally {
        purgeSource(dataSource, kind);
    }
    return YES;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device source:(id)dataSource kind:(CNNNormKind)value
    neuron:(MPSNNNeuronDescriptor *)descriptor {
    if (!(self = [super init])) return nil;
    kind = value;
    @try {
        if (![self mpsLoad:dataSource device:device initial:YES weights:YES statistics:kind == NormBatch]) {
            [self release];
            return nil;
        }
        neuron = [descriptor copy];
    } @catch (id error) {
        [self release];
        @throw;
    }
    return self;
}

- (void)dealloc {
    [source release];
    [sourceLabel release];
    [neuron release];
    [gamma release];
    [beta release];
    [mean release];
    [variance release];
    [weightUpdate release];
    [statisticsUpdate release];
    [super dealloc];
}

- (void)reloadFromSource:(id)dataSource device:(id<MTLDevice>)device weights:(BOOL)weights statistics:(BOOL)statistics {
    CNNRequire([self mpsLoad:dataSource device:device initial:NO weights:weights statistics:statistics],
        @"The normalization data source could not reload its parameters");
}

static void copyPair(id<MTLCommandBuffer> cb, id<MTLBuffer> a, id<MTLBuffer> b, id<MTLBuffer> dstA, id<MTLBuffer> dstB) {
    CNNRequire(a.device == cb.device && b.device == cb.device && a.length >= dstA.length && b.length >= dstB.length,
        @"Normalization update buffers have the wrong size or device");
    MPSImageKeepAlive(cb, @[a, b, dstA, dstB]);
    id<MTLBlitCommandEncoder> encoder = [cb blitCommandEncoder];
    CNNRequire(encoder != nil, @"Could not open a normalization update encoder");
    [encoder copyFromBuffer:a sourceOffset:0 toBuffer:dstA destinationOffset:0 size:dstA.length];
    [encoder copyFromBuffer:b sourceOffset:0 toBuffer:dstB destinationOffset:0 size:dstB.length];
    [encoder endEncoding];
}

- (void)reloadWeights:(MPSCNNNormalizationGammaAndBetaState *)state commandBuffer:(id<MTLCommandBuffer>)cb device:(id<MTLDevice>)device {
    CNNRequire(cb.device == device && state != nil, @"Normalization weight reload requires a state and command buffer on the kernel device");
    [state mpsCheckCommandBuffer:cb];
    id<MTLBuffer> a = CNNSharedBuffer(device, CNNNormFloatBytes(channels));
    id<MTLBuffer> b = CNNSharedBuffer(device, CNNNormFloatBytes(channels));
    copyPair(cb, state.gamma, state.beta, a, b);
    replaceBuffer(&gamma, a);
    replaceBuffer(&beta, b);
    hasGamma = hasBeta = YES;
    [cb retain];
    [weightUpdate release];
    weightUpdate = cb;
    // GUESS: A GPU reload consumes one temporary state read.
    CNNConsumeState(state);
}

- (void)reloadStatistics:(MPSCNNNormalizationMeanAndVarianceState *)state commandBuffer:(id<MTLCommandBuffer>)cb device:(id<MTLDevice>)device {
    CNNRequire(cb.device == device && state != nil, @"Normalization statistics reload requires a state and command buffer on the kernel device");
    [state mpsCheckCommandBuffer:cb];
    id<MTLBuffer> a = CNNSharedBuffer(device, CNNNormFloatBytes(channels));
    id<MTLBuffer> b = CNNSharedBuffer(device, CNNNormFloatBytes(channels));
    copyPair(cb, state.mean, state.variance, a, b);
    replaceBuffer(&mean, a);
    replaceBuffer(&variance, b);
    [cb retain];
    [statisticsUpdate release];
    statisticsUpdate = cb;
    CNNConsumeState(state);
}

- (void)encodeWithCoder:(NSCoder *)coder {
    validateUpdate(weightUpdate, @"archiving weights");
    validateUpdate(statisticsUpdate, @"archiving statistics");
    // Darling archives a snapshot when the optional data source coding methods are absent.
    Class cls = [source class];
    if ([source respondsToSelector:@selector(encodeWithCoder:)] &&
        (!coder.requiresSecureCoding || ([cls respondsToSelector:@selector(supportsSecureCoding)] && [cls supportsSecureCoding]))) {
        [coder encodeObject:NSStringFromClass(cls) forKey:@"normalizationSourceClass"];
        [coder encodeObject:source forKey:@"normalizationSource"];
    }
    [coder encodeObject:sourceLabel forKey:@"normalizationLabel"];
    [coder encodeObject:neuron forKey:@"normalizationNeuron"];
    [coder encodeInt64:channels forKey:@"normalizationChannels"];
    [coder encodeInt64:groups forKey:@"normalizationGroups"];
    [coder encodeFloat:epsilon forKey:@"normalizationEpsilon"];
    [coder encodeBool:hasGamma forKey:@"normalizationHasGamma"];
    [coder encodeBool:hasBeta forKey:@"normalizationHasBeta"];
    [coder encodeObject:bufferData(gamma) forKey:@"normalizationGamma"];
    [coder encodeObject:bufferData(beta) forKey:@"normalizationBeta"];
    if (kind == NormBatch) {
        [coder encodeObject:bufferData(mean) forKey:@"normalizationMean"];
        [coder encodeObject:bufferData(variance) forKey:@"normalizationVariance"];
    }
}

static id<MTLBuffer> decodeValues(NSCoder *coder, id<MTLDevice> device, NSUInteger channels, NSString *key) {
    NSData *bytes = [coder decodeObjectOfClass:[NSData class] forKey:key];
    CNNRequire(bytes.length == CNNNormFloatBytes(channels), @"Invalid normalization parameter archive");
    return newValues(device, channels, bytes.bytes, 0);
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device kind:(CNNNormKind)value {
    if (!(self = [super init])) return nil;
    @try {
        kind = value;
        channels = CNNSize([coder decodeInt64ForKey:@"normalizationChannels"]);
        groups = CNNSize([coder decodeInt64ForKey:@"normalizationGroups"]);
        epsilon = [coder decodeFloatForKey:@"normalizationEpsilon"];
        validateGeometry(channels, groups, epsilon);
        hasGamma = [coder decodeBoolForKey:@"normalizationHasGamma"];
        hasBeta = [coder decodeBoolForKey:@"normalizationHasBeta"];
        sourceLabel = [[coder decodeObjectOfClass:[NSString class] forKey:@"normalizationLabel"] copy];
        neuron = [[coder decodeObjectOfClass:[MPSNNNeuronDescriptor class] forKey:@"normalizationNeuron"] copy];
        Protocol *expected = kind == NormGroup ? @protocol(MPSCNNGroupNormalizationDataSource) :
            kind == NormInstance ? @protocol(MPSCNNInstanceNormalizationDataSource) : @protocol(MPSCNNBatchNormalizationDataSource);
        gamma = [decodeValues(coder, device, channels, @"normalizationGamma") retain];
        beta = [decodeValues(coder, device, channels, @"normalizationBeta") retain];
        if (kind == NormBatch) {
            mean = [decodeValues(coder, device, channels, @"normalizationMean") retain];
            variance = [decodeValues(coder, device, channels, @"normalizationVariance") retain];
        }
        NSString *className = [coder decodeObjectOfClass:[NSString class] forKey:@"normalizationSourceClass"];
        if (className) {
            Class cls = NSClassFromString(className);
            CNNRequire([cls conformsToProtocol:expected], @"Invalid normalization data source class in archive");
            source = [[coder decodeObjectOfClass:cls forKey:@"normalizationSource"] retain];
            CNNRequire([source conformsToProtocol:expected], @"Invalid normalization data source in archive");
        } else {
            MPSCNNNormSnapshot *snapshot = [[MPSCNNNormSnapshot alloc] init];
            snapshot.numberOfFeatureChannels = channels;
            snapshot.numberOfGroups = groups;
            snapshot.epsilon = epsilon;
            snapshot.label = sourceLabel;
            snapshot.gammaValues = hasGamma ? bufferData(gamma) : nil;
            snapshot.betaValues = hasBeta ? bufferData(beta) : nil;
            snapshot.meanValues = bufferData(mean);
            snapshot.varianceValues = bufferData(variance);
            source = snapshot;
        }
    } @catch (id error) {
        [self release];
        @throw;
    }
    return self;
}

- (MPSCNNNormConfiguration *)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSCNNNormConfiguration *next = [[[self class] allocWithZone:zone] init];
    @try {
        if ([source respondsToSelector:@selector(copyWithZone:device:)]) next->source = [source copyWithZone:zone device:device];
        else if ([source respondsToSelector:@selector(copyWithZone:)]) next->source = [source copyWithZone:zone];
        else next->source = [source retain];
        next->sourceLabel = [sourceLabel copy];
        next->neuron = [neuron copy];
        next->kind = kind;
        next->channels = channels;
        next->groups = groups;
        next->epsilon = epsilon;
        next->hasGamma = hasGamma;
        next->hasBeta = hasBeta;
        if (gamma.device == device) {
            next->gamma = [gamma retain];
            next->beta = [beta retain];
            next->mean = [mean retain];
            next->variance = [variance retain];
            next->weightUpdate = [weightUpdate retain];
            next->statisticsUpdate = [statisticsUpdate retain];
        } else {
            validateUpdate(weightUpdate, @"copying weights to another device");
            validateUpdate(statisticsUpdate, @"copying statistics to another device");
            next->gamma = [newValues(device, channels, gamma.contents, 1.0f) retain];
            next->beta = [newValues(device, channels, beta.contents, 0.0f) retain];
            if (kind == NormBatch) {
                next->mean = [newValues(device, channels, mean.contents, 0.0f) retain];
                next->variance = [newValues(device, channels, variance.contents, 1.0f) retain];
            }
        }
    } @catch (id error) {
        [next release];
        @throw;
    }
    return next;
}
@end

static id<MTLBuffer> tilesFor(MPSKernel *kernel, CNNNormPass *p) {
    NSUInteger pixels = CNNSize(MPSCheckedMultiply(p->width, p->height));
    p->tiles = CNNSize((pixels + CNNNormTilePixels - 1) / CNNNormTilePixels);
    NSUInteger count = CNNSize(MPSCheckedMultiply(MPSCheckedMultiply(p->images, p->src.channels), p->tiles));
    return CNNSharedBuffer(kernel.device, MPSCheckedMultiply(count, 4 * sizeof(float)));
}

void CNNNormStats(MPSKernel *kernel, id<MTLCommandBuffer> cb, MPSImage *src, CNNNormPass p, CNNNormBuffers buffers) {
    id<MTLBuffer> tiles = tilesFor(kernel, &p);
    CNNDispatch(kernel, cb, shader, @"cnnNormStatsTiles", @[src], nil, &p, sizeof(p), @[tiles], NULL,
        MTLSizeMake(p.tiles, p.src.channels, p.images));
    CNNDispatch(kernel, cb, shader, @"cnnNormStats", @[], nil, &p, sizeof(p),
        @[tiles, buffers.mean, buffers.variance, buffers.samples], NULL, MTLSizeMake(p.groups, 1, p.batch ? 1 : p.images));
}

void CNNNormForward(MPSKernel *kernel, id<MTLCommandBuffer> cb, MPSImage *src, MPSImage *dst,
                    CNNNormPass p, CNNNormBuffers buffers, MPSNNNeuronDescriptor *neuron) {
    p.activation = CNNNeuronParameters(neuron);
    id<MTLBuffer> slopes = CNNNeuronSlopes(kernel.device, neuron, p.src.channels);
    CNNDispatch(kernel, cb, shader, @"cnnNormForward", @[src], dst, &p, sizeof(p),
        @[buffers.gamma, buffers.beta, buffers.mean, buffers.variance, slopes], NULL, CNNGrid(p.dst));
}

void CNNNormGradientSums(MPSKernel *kernel, id<MTLCommandBuffer> cb, MPSImage *src, MPSImage *grad,
                        CNNNormPass p, CNNNormBuffers buffers, MPSNNNeuronDescriptor *neuron) {
    id<MTLBuffer> tiles = tilesFor(kernel, &p);
    p.activation = CNNNeuronParameters(neuron);
    id<MTLBuffer> slopes = CNNNeuronSlopes(kernel.device, neuron, p.src.channels);
    CNNDispatch(kernel, cb, shader, @"cnnNormGradientTiles", @[src, grad], nil, &p, sizeof(p),
        @[buffers.gamma, buffers.beta, buffers.mean, buffers.variance, slopes, tiles], NULL,
        MTLSizeMake(p.tiles, p.src.channels, p.images));
    CNNDispatch(kernel, cb, shader, @"cnnNormGradientSums", @[], nil, &p, sizeof(p),
        @[tiles, buffers.dGamma, buffers.dBeta], NULL, MTLSizeMake(p.src.channels, 1, p.batch ? 1 : p.images));
}

void CNNNormGradient(MPSKernel *kernel, id<MTLCommandBuffer> cb, MPSImage *src, MPSImage *grad,
                     MPSImage *dst, CNNNormPass p, CNNNormBuffers buffers, MPSNNNeuronDescriptor *neuron) {
    p.activation = CNNNeuronParameters(neuron);
    id<MTLBuffer> slopes = CNNNeuronSlopes(kernel.device, neuron, p.src.channels);
    id<MTLBuffer> dg = buffers.dGamma, db = buffers.dBeta;
    if (!p.batch) {
        NSUInteger size = CNNNormFloatBytes(MPSCheckedMultiply(p.groups, p.images));
        dg = CNNSharedBuffer(kernel.device, size);
        db = CNNSharedBuffer(kernel.device, size);
        CNNDispatch(kernel, cb, shader, @"cnnNormGroupGradientSums", @[], nil, &p, sizeof(p),
            @[buffers.gamma, buffers.dGamma, buffers.dBeta, dg, db], NULL, MTLSizeMake(p.groups, 1, p.images));
    }
    CNNDispatch(kernel, cb, shader, @"cnnNormGradient", @[src, grad], dst, &p, sizeof(p),
        @[buffers.gamma, buffers.beta, buffers.mean, buffers.variance, slopes, dg, db, buffers.samples],
        NULL, CNNGrid(p.dst));
}
#endif
