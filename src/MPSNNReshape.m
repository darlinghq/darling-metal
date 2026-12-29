// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNImageOperations.h"

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-output.metal.inc"
#include "mps/cnn-geometry.metal.inc"
;

enum { GeometrySlice, GeometryReshape, GeometryPad };

__attribute__((visibility("hidden")))
@interface MPSReshapeState : MPSNNGradientState
@property (nonatomic) NSUInteger sourceChannels;
@property (nonatomic) NSUInteger sourceImages;
@property (nonatomic) MTLSize destinationShape;
@property (nonatomic) NSUInteger destinationChannelOffset;
@property (nonatomic) NSUInteger destinationChannels;
@end
@implementation MPSReshapeState
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states
    forKernel:(MPSKernel *)kernel suggestedDescriptor:(MPSImageDescriptor *)descriptor {
    descriptor = [super destinationImageDescriptorForSourceImages:images sourceStates:states forKernel:kernel
                                              suggestedDescriptor:descriptor];
    if ([kernel isKindOfClass:[MPSNNReshapeGradient class]] || [kernel isKindOfClass:[MPSNNPadGradient class]]) {
        descriptor.numberOfImages = self.sourceImages;
    }
    return descriptor;
}
@end

__attribute__((visibility("hidden")))
@interface MPSPadState : MPSReshapeState
@property (nonatomic) NSUInteger channelPadding;
@end
@implementation MPSPadState
@end

static uint32_t elements(NSUInteger width, NSUInteger height, NSUInteger channels) {
    return CNNSize(MPSCheckedMultiply(MPSCheckedMultiply(width, height), channels));
}

static void encodeGeometry(MPSKernel<MPSCNNInternal> *kernel, id<MTLCommandBuffer> cb, MPSImage *image, MPSImage *dst,
                           CNNGeometryPass p, id<MTLBuffer> data) {
    if (!data) data = CNNSharedBuffer(kernel.device, sizeof(float));
    CNNDispatch(kernel, cb, shader, @"cnnGeometry", @[image], dst, &p, sizeof(p), @[data], NULL, CNNGrid(p.dst));
}

#define FORWARD_STATE(type) \
- (type *)resultStateForSourceImage:(MPSImage *)src sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst { \
    return [self mpsMakeState:nil source:src destination:dst]; \
} \
- (type *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)src \
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst { \
    return [self mpsMakeState:cb source:src destination:dst]; \
}
#endif

@implementation MPSNNSlice
#if __OBJC2__
CNN_INHERIT_INITIALIZERS
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNGeometryPass p = {0};
    // GUESS: Limit the selected channels to the capacity after the destination channel offset.
    CNNRequire(self.destinationFeatureChannelOffset <= dst.featureChannels, @"Slice channel offset is out of bounds");
    NSUInteger channels = MIN([self mpsOutputChannels:images], dst.featureChannels - self.destinationFeatureChannelOffset);
    p.dst = CNNOutput(self, dst, channels);
    p.src = CNNImage(images[0], *[self mpsSourceAtIndex:0], p.dst.count);
    p.operation = GeometrySlice;
    encodeGeometry((id)self, cb, images[0], dst, p, nil);
}
#endif
@end

@implementation MPSNNReshape {
#if __OBJC2__
    MPSImageCoordinate _shape;
#endif
}
#if __OBJC2__
CNN_INHERIT_INITIALIZERS
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)images {
    return _shape.channel ?: [super mpsOutputChannels:images];
}
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    if (!_shape.channel) return [super destinationImageDescriptorForSourceImages:images sourceStates:states];
    MPSImage *src = images[0];
    self.offset = (MPSOffset){0, 0, 0};
    return CNNImageShape(src, _shape.x, _shape.y, MPSCheckedAdd(_shape.channel, self.destinationFeatureChannelOffset),
        src.numberOfImages);
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNGeometryPass p = {0};
    CNNRequire(self.destinationFeatureChannelOffset < dst.featureChannels, @"Reshape channel offset is out of bounds");
    NSUInteger channels = _shape.channel ?: dst.featureChannels - self.destinationFeatureChannelOffset;
    p.dst = CNNOutput(self, dst, channels);
    p.src = CNNImage(images[0], *[self mpsSourceAtIndex:0], p.dst.count);
    p.width = CNNSize(dst.width);
    p.height = CNNSize(dst.height);
    // GUESS: A reshape preserves the number of elements per image.
    CNNRequire(elements(p.src.width, p.src.height, p.src.channels) == elements(p.width, p.height, channels),
        @"Reshape requires equal source and destination element counts");
    p.operation = GeometryReshape;
    if ([state isKindOfClass:[MPSReshapeState class]]) {
        MPSReshapeState *record = (id)state;
        record.destinationChannels = channels;
        record.destinationShape = MTLSizeMake(dst.width, dst.height, dst.numberOfImages);
        [record mpsSetSource:images[0] destination:dst kernel:self];
    }
    encodeGeometry((id)self, cb, images[0], dst, p, nil);
}
- (MPSReshapeState *)mpsMakeState:(id<MTLCommandBuffer>)cb source:(MPSImage *)src destination:(MPSImage *)dst {
    MPSReshapeState *state = (id)CNNResultState([MPSReshapeState class], cb, src, dst, self, nil);
    state.sourceChannels = src.featureChannels;
    state.sourceImages = src.numberOfImages;
    state.destinationShape = MTLSizeMake(dst.width, dst.height, dst.numberOfImages);
    state.destinationChannelOffset = self.destinationFeatureChannelOffset;
    state.destinationChannels = _shape.channel ?: dst.featureChannels - self.destinationFeatureChannelOffset;
    return state;
}
FORWARD_STATE(MPSReshapeState)

- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)src
    reshapedWidth:(NSUInteger)width reshapedHeight:(NSUInteger)height reshapedFeatureChannels:(NSUInteger)channels {
    return [self encodeToCommandBuffer:cb sourceImage:src destinationState:NULL destinationStateIsTemporary:NO
        reshapedWidth:width reshapedHeight:height reshapedFeatureChannels:channels];
}
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)src
    destinationState:(MPSState **)state destinationStateIsTemporary:(BOOL)temporary
    reshapedWidth:(NSUInteger)width reshapedHeight:(NSUInteger)height reshapedFeatureChannels:(NSUInteger)channels {
    CNNRequire(width && height && channels, @"Reshape dimensions must be positive");
    _shape = (MPSImageCoordinate){width, height, channels};
    @try {
        return [super encodeToCommandBuffer:cb sourceImage:src destinationState:state destinationStateIsTemporary:temporary];
    } @finally {
        _shape = (MPSImageCoordinate){0};
    }
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)src
    reshapedWidth:(NSUInteger)width reshapedHeight:(NSUInteger)height reshapedFeatureChannels:(NSUInteger)channels {
    return [self encodeBatchToCommandBuffer:cb sourceImages:src destinationStates:NULL destinationStateIsTemporary:NO
        reshapedWidth:width reshapedHeight:height reshapedFeatureChannels:channels];
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)src
    destinationStates:(MPSStateBatch **)states destinationStateIsTemporary:(BOOL)temporary
    reshapedWidth:(NSUInteger)width reshapedHeight:(NSUInteger)height reshapedFeatureChannels:(NSUInteger)channels {
    CNNRequire(width && height && channels, @"Reshape dimensions must be positive");
    _shape = (MPSImageCoordinate){width, height, channels};
    @try {
        return [super encodeBatchToCommandBuffer:cb sourceImages:src destinationStates:states destinationStateIsTemporary:temporary];
    } @finally {
        _shape = (MPSImageCoordinate){0};
    }
}
#endif
@end

@implementation MPSNNReshapeGradient
#if __OBJC2__
CNN_INHERIT_INITIALIZERS
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)images { return images[1].featureChannels; }
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNRequire([state isKindOfClass:[MPSReshapeState class]], @"Reshape gradient requires the forward reshape state");
    MPSReshapeState *record = (id)state;
    CNNSource forward = record.mpsForwardSource;
    MTLRegion clip = record.mpsForwardClip;
    CNNSource source = *[self mpsSourceAtIndex:0];
    source.channelOffset = record.destinationChannelOffset;
    source.channelLimit = record.destinationChannels;
    source.offset = (MPSOffset){0, 0, clip.origin.z};
    CNNGeometryPass p = {0};
    p.dst = CNNOutput(self, dst, record.sourceChannels);
    p.regions = CNNSize(clip.size.depth);
    p.imageBase = CNNSize((NSUInteger)forward.offset.z);
    p.src = CNNImage(images[0], source, p.regions);
    p.other = CNNImage(images[1], forward, p.regions);
    p.width = CNNSize(record.destinationShape.width);
    p.height = CNNSize(record.destinationShape.height);
    p.clipX = CNNSize(clip.origin.x);
    p.clipY = CNNSize(clip.origin.y);
    p.clipWidth = CNNSize(clip.size.width);
    p.clipHeight = CNNSize(clip.size.height);
    p.channelBase = CNNSize(forward.channelOffset);
    CNNRequire(p.src.channels == record.destinationChannels &&
        elements(p.other.width, p.other.height, p.other.channels) == elements(p.width, p.height, p.src.channels),
        @"Reshape gradient needs the forward destination shape");
    CNNDispatch(self, cb, shader, @"cnnReshapeGradient", @[images[0]], dst, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
#endif
@end

@implementation MPSNNPad {
#if __OBJC2__
    struct { MPSImageCoordinate before, after; float fill; } _paddingConfig;
    NSData *_fillValues;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device paddingSizeBefore:(MPSImageCoordinate){0} paddingSizeAfter:(MPSImageCoordinate){0}
        fillValueArray:nil];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device paddingSizeBefore:(MPSImageCoordinate)before
    paddingSizeAfter:(MPSImageCoordinate)after {
    return [self initWithDevice:device paddingSizeBefore:before paddingSizeAfter:after fillValueArray:nil];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device paddingSizeBefore:(MPSImageCoordinate)before
    paddingSizeAfter:(MPSImageCoordinate)after fillValueArray:(NSData *)values {
    if ((self = [super initWithDevice:device])) {
        _paddingConfig.before = before;
        _paddingConfig.after = after;
        _fillValues = [values copy];
    }
    return self;
}
- (void)dealloc {
    [_fillValues release];
    [super dealloc];
}
- (MPSImageCoordinate)paddingSizeBefore { return _paddingConfig.before; }
- (MPSImageCoordinate)paddingSizeAfter { return _paddingConfig.after; }
- (void)setPaddingSizeBefore:(MPSImageCoordinate)size { _paddingConfig.before = size; }
- (void)setPaddingSizeAfter:(MPSImageCoordinate)size { _paddingConfig.after = size; }
- (float)fillValue { return _paddingConfig.fill; }
- (void)setFillValue:(float)value { _paddingConfig.fill = value; }
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        NSData *bytes = [coder decodeObjectOfClass:[NSData class] forKey:@"paddingSizes"];
        CNNRequire(bytes.length == sizeof(_paddingConfig), @"Invalid pad archive");
        [bytes getBytes:&_paddingConfig length:sizeof(_paddingConfig)];
        _fillValues = [[coder decodeObjectOfClass:[NSData class] forKey:@"paddingValues"] copy];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeObject:[NSData dataWithBytes:&_paddingConfig length:sizeof(_paddingConfig)] forKey:@"paddingSizes"];
    [coder encodeObject:_fillValues forKey:@"paddingValues"];
}
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSNNPad *copy = [[[self class] allocWithZone:zone] initWithDevice:device paddingSizeBefore:self.paddingSizeBefore
        paddingSizeAfter:self.paddingSizeAfter fillValueArray:_fillValues];
    copy.fillValue = self.fillValue;
    return copy;
}
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)images {
    return MPSCheckedAdd([super mpsOutputChannels:images], MPSCheckedAdd(self.paddingSizeBefore.channel, self.paddingSizeAfter.channel));
}
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    MPSImage *src = images[0];
    MPSImageCoordinate a = self.paddingSizeBefore, b = self.paddingSizeAfter;
    NSUInteger width = CNNSize(MPSCheckedAdd(src.width, MPSCheckedAdd(a.x, b.x)));
    NSUInteger height = CNNSize(MPSCheckedAdd(src.height, MPSCheckedAdd(a.y, b.y)));
    self.offset = (MPSOffset){-(NSInteger)a.x, -(NSInteger)a.y, 0};
    self.clipRect = MTLRegionMake3D(0, 0, 0, width, height, src.numberOfImages);
    return CNNImageShape(src, width, height, MPSCheckedAdd(self.destinationFeatureChannelOffset, [self mpsOutputChannels:images]),
        src.numberOfImages);
}
- (MPSPadState *)mpsMakeState:(id<MTLCommandBuffer>)cb source:(MPSImage *)src destination:(MPSImage *)dst {
    MPSPadState *state = (id)CNNResultState([MPSPadState class], cb, src, dst, self, nil);
    state.sourceChannels = src.featureChannels;
    state.sourceImages = src.numberOfImages;
    state.destinationShape = MTLSizeMake(dst.width, dst.height, dst.numberOfImages);
    state.destinationChannelOffset = self.destinationFeatureChannelOffset;
    state.destinationChannels = [self mpsOutputChannels:@[src]];
    state.channelPadding = self.paddingSizeBefore.channel;
    return state;
}
FORWARD_STATE(MPSPadState)
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNGeometryPass p = {0};
    p.dst = CNNOutput(self, dst, [self mpsOutputChannels:images]);
    p.src = CNNImage(images[0], *[self mpsSourceAtIndex:0], p.dst.count);
    CNNRequire(p.src.channels != 0, @"Padding requires at least one source channel");
    p.before = CNNSize(self.paddingSizeBefore.channel);
    p.operation = GeometryPad;
    p.fill = self.fillValue;
    id<MTLBuffer> buffer = nil;
    if (p.src.edge == MPSImageEdgeModeConstant && _fillValues) {
        NSUInteger length = MPSCheckedMultiply(p.dst.channels, sizeof(float));
        CNNRequire(_fillValues.length >= length, @"Padding requires one fill value per written channel");
        buffer = CNNSharedBuffer(self.device, length);
        memcpy(buffer.contents, _fillValues.bytes, length);
        p.regions = 1;
    }
    if ([state isKindOfClass:[MPSPadState class]]) [(MPSPadState *)state mpsSetSource:images[0] destination:dst kernel:self];
    encodeGeometry((id)self, cb, images[0], dst, p, buffer);
}
#endif
@end

@implementation MPSNNPadGradient
#if __OBJC2__
CNN_INHERIT_INITIALIZERS
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)images { return images[1].featureChannels; }
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNRequire([state isKindOfClass:[MPSPadState class]], @"Pad gradient requires the forward padding state");
    MPSPadState *record = (id)state;
    CNNSource geometry = record.mpsForwardSource;
    MTLRegion clip = record.mpsForwardClip;
    CNNGeometryPass p = {0};
    p.dst = CNNOutput(self, dst, images[1].featureChannels);
    p.imageBase = CNNSize((NSUInteger)geometry.offset.z);
    p.regions = CNNSize(clip.size.depth);
    CNNSource incoming = *[self mpsSourceAtIndex:0];
    incoming.offset.z = clip.origin.z;
    incoming.channelOffset = record.destinationChannelOffset;
    incoming.channelLimit = record.destinationChannels;
    p.src = CNNImage(images[0], incoming, p.regions);
    p.other = CNNImage(images[1], geometry, clip.size.depth);
    p.clipX = CNNSize(clip.origin.x);
    p.clipY = CNNSize(clip.origin.y);
    p.clipWidth = CNNSize(clip.size.width);
    p.clipHeight = CNNSize(clip.size.height);
    p.shiftX = MPSImageShaderOffset((NSInteger)p.other.x - (NSInteger)p.clipX);
    p.shiftY = MPSImageShaderOffset((NSInteger)p.other.y - (NSInteger)p.clipY);
    p.channelBase = CNNSize(geometry.channelOffset);
    p.channelCount = CNNSize(record.destinationChannels);
    p.before = CNNSize(record.channelPadding);
    CNNDispatch(self, cb, shader, @"cnnPadGradient", @[images[0]], dst, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
#endif
@end
