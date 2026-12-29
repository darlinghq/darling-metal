// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNImageOperations.h"

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-output.metal.inc"
#include "mps/cnn-local-normalization.metal.inc"
;

enum { LocalCrossChannel, LocalSpatial, LocalContrast };

typedef struct {
    CNNLocalConfig values;
    uint32_t operation, width, height;
} LocalConfig;

static LocalConfig configuration(uint32_t operation, NSUInteger width, NSUInteger height) {
    CNNRequire(width && height && (operation == LocalCrossChannel || width == height),
        @"Spatial normalization requires a positive square window");
    CNNSize(MPSCheckedMultiply(width, height));
    CNNLocalConfig defaults = operation == LocalContrast ?
        (CNNLocalConfig){0.0f, 0.5f, 1.0f / 1024.0f, 1.0f, 0.0f, 1.0f} :
        (CNNLocalConfig){1.0f, 5.0f, 1.0f, 1.0f, 0.0f, 1.0f};
    return (LocalConfig){defaults, operation, CNNSize(width), CNNSize(height)};
}

static void encode(MPSKernel<MPSCNNInternal> *kernel, id<MTLCommandBuffer> cb, NSArray<MPSImage *> *images,
                   MPSState *state, MPSImage *dst, LocalConfig config, BOOL gradient) {
    CNNLocalPass p = {0};
    p.config = config.values;
    p.operation = config.operation;
    p.kw = config.width;
    p.kh = config.height;
    p.dst = CNNOutput(kernel, dst, [kernel mpsOutputChannels:images]);
    CNNRequire(p.config.alpha >= 0.0f, @"Normalization alpha must be nonnegative");
    if (!gradient) {
        p.src = CNNImage(images[0], *[kernel mpsSourceAtIndex:0], p.dst.count);
        CNNRequire(p.src.edge <= MPSImageEdgeModeClamp, @"Normalization supports zero and clamp edges");
        CNNDispatch(kernel, cb, shader, @"cnnLocalNormalize", images, dst, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
        return;
    }
    MPSNNGradientState *record = [state isKindOfClass:[MPSNNGradientState class]] ? (id)state : nil;
    MTLRegion clip = record ? record.mpsForwardClip : MTLRegionMake3D(0, 0, 0, images[0].width, images[0].height, p.dst.count);
    CNNSource source = record ? record.mpsForwardSource : *[kernel mpsSourceAtIndex:1];
    CNNSource incoming = *[kernel mpsSourceAtIndex:0];
    if (record) {
        incoming.offset.x = 0;
        incoming.offset.y = 0;
        incoming.offset.z = clip.origin.z;
    }
    p.count = CNNSize(MIN(clip.size.depth, p.dst.count));
    p.src = CNNImage(images[1], source, p.count);
    p.grad = CNNImage(images[0], incoming, p.count);
    CNNRequire(p.src.edge <= MPSImageEdgeModeClamp, @"Normalization supports zero and clamp edges");
    p.clipX = CNNSize(clip.origin.x);
    p.clipY = CNNSize(clip.origin.y);
    p.width = CNNSize(clip.size.width);
    p.height = CNNSize(clip.size.height);
    NSUInteger pixels = MPSCheckedMultiply(MPSCheckedMultiply(p.width, p.height), p.count);
    NSUInteger elements = CNNSize(MPSCheckedMultiply(pixels, p.src.channels));
    if (!elements) {
        p.count = 0;
    }
    id<MTLBuffer> terms = CNNSharedBuffer(kernel.device, MPSCheckedMultiply(MAX(1, elements), 4 * sizeof(float)));
    CNNDispatch(kernel, cb, shader, @"cnnLocalNormalizeTerms", @[images[1], images[0]], nil, &p, sizeof(p), @[terms], NULL,
        MTLSizeMake(p.width, p.height, (NSUInteger)p.count * p.src.channels));
    CNNDispatch(kernel, cb, shader, @"cnnLocalNormalizeGradient", @[images[1]], dst, &p, sizeof(p), @[terms], NULL, CNNGrid(p.dst));
}

#define LOCAL_STORAGE \
- (float)alpha { return _local.values.alpha; } \
- (void)setAlpha:(float)value { _local.values.alpha = value; } \
- (float)beta { return _local.values.beta; } \
- (void)setBeta:(float)value { _local.values.beta = value; } \
- (float)delta { return _local.values.delta; } \
- (void)setDelta:(float)value { _local.values.delta = value; } \
CNN_CODER_CONFIG(_local, @"localNormalization")

#define LOCAL_CONTRAST \
- (float)p0 { return _local.values.p0; } \
- (void)setP0:(float)value { _local.values.p0 = value; } \
- (float)pm { return _local.values.pm; } \
- (void)setPm:(float)value { _local.values.pm = value; } \
- (float)ps { return _local.values.ps; } \
- (void)setPs:(float)value { _local.values.ps = value; }

#define LOCAL_WINDOW(type, operation) \
- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)width kernelHeight:(NSUInteger)height { \
    if ((self = [super initWithDevice:device])) { \
        _local = configuration(operation, width, height); \
        CNNSetWindow([self mpsSourceAtIndex:0], width, height, 1, 1, 1, 1); \
    } \
    return self; \
} \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    type *copy = [[[self class] allocWithZone:zone] initWithDevice:device kernelWidth:_local.width kernelHeight:_local.height]; \
    if (copy) copy->_local = _local; \
    return copy; \
}

#define LOCAL_CHANNEL(type) \
- (NSUInteger)kernelSize { return _local.width; } \
- (instancetype)initWithDevice:(id<MTLDevice>)device kernelSize:(NSUInteger)width { \
    if ((self = [super initWithDevice:device])) _local = configuration(LocalCrossChannel, width, 1); \
    return self; \
} \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    type *copy = [[[self class] allocWithZone:zone] initWithDevice:device kernelSize:self.kernelSize]; \
    if (copy) copy->_local = _local; \
    return copy; \
}

#define LOCAL_ENCODE(gradient) \
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst { \
    encode((id)self, cb, images, state, dst, _local, gradient); \
}

#define LOCAL_FORWARD_STATE \
- (MPSState *)resultStateForSourceImage:(MPSImage *)src sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst { \
    return CNNResultState([MPSNNGradientState class], nil, src, dst, self, nil); \
} \
- (MPSState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)src \
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst { \
    return CNNResultState([MPSNNGradientState class], cb, src, dst, self, nil); \
}
#endif

@implementation MPSCNNCrossChannelNormalization {
#if __OBJC2__
    LocalConfig _local;
#endif
}
#if __OBJC2__
LOCAL_STORAGE
LOCAL_CHANNEL(MPSCNNCrossChannelNormalization)
LOCAL_ENCODE(NO)
LOCAL_FORWARD_STATE
#endif
@end

@implementation MPSCNNCrossChannelNormalizationGradient {
#if __OBJC2__
    LocalConfig _local;
#endif
}
#if __OBJC2__
LOCAL_STORAGE
LOCAL_CHANNEL(MPSCNNCrossChannelNormalizationGradient)
- (instancetype)initWithDevice:(id<MTLDevice>)device { return [self initWithDevice:device kernelSize:5]; }
LOCAL_ENCODE(YES)
#endif
@end

@implementation MPSCNNSpatialNormalization {
#if __OBJC2__
    LocalConfig _local;
#endif
}
#if __OBJC2__
LOCAL_STORAGE
LOCAL_WINDOW(MPSCNNSpatialNormalization, LocalSpatial)
LOCAL_ENCODE(NO)
LOCAL_FORWARD_STATE
#endif
@end

@implementation MPSCNNSpatialNormalizationGradient {
#if __OBJC2__
    LocalConfig _local;
#endif
}
#if __OBJC2__
LOCAL_STORAGE
LOCAL_WINDOW(MPSCNNSpatialNormalizationGradient, LocalSpatial)
- (instancetype)initWithDevice:(id<MTLDevice>)device { return [self initWithDevice:device kernelWidth:5 kernelHeight:5]; }
LOCAL_ENCODE(YES)
#endif
@end

@implementation MPSCNNLocalContrastNormalization {
#if __OBJC2__
    LocalConfig _local;
#endif
}
#if __OBJC2__
LOCAL_STORAGE
LOCAL_CONTRAST
LOCAL_WINDOW(MPSCNNLocalContrastNormalization, LocalContrast)
LOCAL_ENCODE(NO)
LOCAL_FORWARD_STATE
#endif
@end

@implementation MPSCNNLocalContrastNormalizationGradient {
#if __OBJC2__
    LocalConfig _local;
#endif
}
#if __OBJC2__
LOCAL_STORAGE
LOCAL_CONTRAST
LOCAL_WINDOW(MPSCNNLocalContrastNormalizationGradient, LocalContrast)
- (instancetype)initWithDevice:(id<MTLDevice>)device { return [self initWithDevice:device kernelWidth:5 kernelHeight:5]; }
LOCAL_ENCODE(YES)
#endif
@end
