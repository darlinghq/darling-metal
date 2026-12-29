// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNImageOperations.h"

#if __OBJC2__
#import <float.h>
#import <math.h>

static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-output.metal.inc"
#include "mps/cnn-arithmetic.metal.inc"
;

enum { ArithmeticAdd, ArithmeticSubtract, ArithmeticMultiply, ArithmeticDivide, ArithmeticCompare };

typedef struct {
    float primary, secondary, bias, minimum, maximum;
    uint32_t firstChannels, secondChannels, secondaryFilter;
} ArithmeticConfig;

typedef struct {
    uint32_t width, height, channels, channelsStride;
    CNNSource source;
} ArithmeticOperand;

static const ArithmeticConfig defaults = {1, 1, 0, -FLT_MAX, FLT_MAX, 1, 1, 0};

@interface MPSCNNArithmeticGradientState ()
@property (nonatomic) ArithmeticOperand mpsFirst;
@property (nonatomic) ArithmeticOperand mpsSecond;
@property (nonatomic) CNNOutputInfo mpsOutput;
@property (nonatomic) MTLSize mpsShape;
@property (nonatomic) BOOL mpsEncoded;
@end

@interface MPSCNNArithmetic ()
- (instancetype)mpsInitArithmeticWithDevice:(id<MTLDevice>)device;
- (uint32_t)mpsOperation;
- (void)mpsFillComparison:(CNNArithmeticPass *)pass;
@end

@interface MPSCNNArithmeticGradient ()
- (instancetype)mpsInitArithmeticGradientWithDevice:(id<MTLDevice>)device secondary:(BOOL)secondary;
- (uint32_t)mpsOperation;
@end

static uint32_t stride(NSUInteger value) {
    CNNRequire(value <= 1, @"Arithmetic broadcast strides must be zero or one");
    return (uint32_t)value;
}

static ArithmeticOperand operand(MPSImage *image, const CNNSource *source, uint32_t channelStride) {
    return (ArithmeticOperand){CNNSize(image.width), CNNSize(image.height), CNNSize(CNNChannels(image, source)), channelStride, *source};
}

static NSUInteger maskLength(MPSImage *image, NSUInteger channels) {
    return MPSCheckedMultiply(sizeof(uint32_t), MPSCheckedMultiply(MPSCheckedMultiply(image.width, image.height),
        MPSCheckedMultiply(image.numberOfImages, channels)));
}

#define ARITHMETIC_CONFIG \
- (float)primaryScale { return _config.primary; } \
- (float)secondaryScale { return _config.secondary; } \
- (float)bias { return _config.bias; } \
- (float)minimumValue { return _config.minimum; } \
- (float)maximumValue { return _config.maximum; } \
- (void)setPrimaryScale:(float)value { _config.primary = value; } \
- (void)setSecondaryScale:(float)value { _config.secondary = value; } \
- (void)setBias:(float)value { _config.bias = value; } \
- (void)setMinimumValue:(float)value { _config.minimum = value; } \
- (void)setMaximumValue:(float)value { _config.maximum = value; } \
- (NSUInteger)secondaryStrideInFeatureChannels { return _config.secondChannels; } \
- (void)setSecondaryStrideInFeatureChannels:(NSUInteger)value { _config.secondChannels = stride(value); }

#define BROADCAST_STRIDE(index, setter, axis) \
- (void)set##setter##StrideInPixels##axis:(NSUInteger)value { [self mpsSourceAtIndex:index]->stride##axis = stride(value); }
#endif

@implementation MPSCNNArithmeticGradientState
@end

@implementation MPSCNNArithmetic {
#if __OBJC2__
    ArithmeticConfig _config;
#endif
}
#if __OBJC2__
ARITHMETIC_CONFIG
BROADCAST_STRIDE(0, Primary, X)
BROADCAST_STRIDE(0, Primary, Y)
BROADCAST_STRIDE(1, Secondary, X)
BROADCAST_STRIDE(1, Secondary, Y)
- (NSUInteger)primaryStrideInFeatureChannels { return _config.firstChannels; }
- (void)setPrimaryStrideInFeatureChannels:(NSUInteger)value { _config.firstChannels = stride(value); }

- (instancetype)mpsInitArithmeticWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) _config = defaults;
    return self;
}
CNN_CODER_CONFIG(_config, @"arithmetic")
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSCNNArithmetic *copy = [[[self class] allocWithZone:zone] mpsInitArithmeticWithDevice:device];
    if (copy) copy->_config = _config;
    return copy;
}

- (uint32_t)mpsOperation {
    [NSException raise:NSInvalidArgumentException format:@"%@ requires a concrete arithmetic operation", self.class];
    return 0;
}
- (void)mpsFillComparison:(CNNArithmeticPass *)p { }

- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)images {
    NSUInteger a = _config.firstChannels ? CNNChannels(images[0], [self mpsSourceAtIndex:0]) : 1;
    NSUInteger b = _config.secondChannels ? CNNChannels(images[1], [self mpsSourceAtIndex:1]) : 1;
    CNNRequire(!_config.firstChannels || !_config.secondChannels || a == b, @"Arithmetic channels must match or broadcast");
    return MAX(a, b);
}
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    MPSImage *a = images[0], *b = images[1];
    CNNSource *first = [self mpsSourceAtIndex:0], *second = [self mpsSourceAtIndex:1];
    first->offset = (MPSOffset){0, 0, 0};
    second->offset = (MPSOffset){0, 0, 0};
    NSUInteger width = first->strideX && second->strideX ? MIN(a.width, b.width) :
        MAX(first->strideX ? a.width : 1, second->strideX ? b.width : 1);
    NSUInteger height = first->strideY && second->strideY ? MIN(a.height, b.height) :
        MAX(first->strideY ? a.height : 1, second->strideY ? b.height : 1);
    MPSImageDescriptor *result = CNNImageShape(a, width, height,
        MPSCheckedAdd(self.destinationFeatureChannelOffset, [self mpsOutputChannels:images]),
        MIN(a.numberOfImages, b.numberOfImages));
    // QUIRK: the lowest format of the sources, as for the other forward kernels (see MPSCNNKernel.m).
    // Test: guest/mps_measured.m.
    result.channelFormat = MIN(a.featureChannelFormat, b.featureChannelFormat);
    return result;
}

- (MPSCNNArithmeticGradientState *)mpsMakeState:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images destination:(MPSImage *)dst {
    NSUInteger length = maskLength(dst, [self mpsOutputChannels:images]);
    if (cb) return [MPSCNNArithmeticGradientState temporaryStateWithCommandBuffer:cb bufferSize:length];
    return [[[MPSCNNArithmeticGradientState alloc] initWithResource:CNNSharedBuffer(self.device, length)] autorelease];
}
- (MPSState *)resultStateForPrimaryImage:(MPSImage *)a secondaryImage:(MPSImage *)b
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst {
    return [self mpsMakeState:nil images:@[a, b] destination:dst];
}
- (MPSState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb primaryImage:(MPSImage *)a secondaryImage:(MPSImage *)b
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)dst {
    return [self mpsMakeState:cb images:@[a, b] destination:dst];
}
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb primaryImage:(MPSImage *)a secondaryImage:(MPSImage *)b
    destinationState:(MPSCNNArithmeticGradientState *)state destinationImage:(MPSImage *)dst {
    CNNInvoke(self, cb, @[a, b], state, dst);
}
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb primaryImages:(MPSImageBatch *)a secondaryImages:(MPSImageBatch *)b
    destinationStates:(MPSCNNArithmeticGradientStateBatch *)states destinationImages:(MPSImageBatch *)destinations {
    CNNCheckBatch(a, destinations.count);
    CNNCheckBatch(b, destinations.count);
    CNNCheckBatch(destinations, destinations.count);
    CNNCheckBatch(states, destinations.count);
    CNNBeginBatch();
    @try {
        for (NSUInteger i = 0; i < destinations.count; ++i) {
            CNNSetBatchIndex(i);
            [self encodeToCommandBuffer:cb primaryImage:a[i] secondaryImage:b[i] destinationState:states[i] destinationImage:destinations[i]];
        }
    } @finally {
        CNNEndBatch();
    }
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNArithmeticPass p = {0};
    ArithmeticOperand a = operand(images[0], [self mpsSourceAtIndex:0], _config.firstChannels);
    ArithmeticOperand b = operand(images[1], [self mpsSourceAtIndex:1], _config.secondChannels);
    p.dst = CNNOutput(self, dst, [self mpsOutputChannels:images]);
    p.src = CNNImage(images[0], a.source, p.dst.count);
    p.other = CNNImage(images[1], b.source, p.dst.count);
    p.srcStride = a.channelsStride;
    p.otherStride = b.channelsStride;
    p.operation = self.mpsOperation;
    p.primaryScale = _config.primary;
    p.secondaryScale = _config.secondary;
    p.bias = _config.bias;
    p.minimum = _config.minimum;
    p.maximum = _config.maximum;
    CNNRequire(p.minimum <= p.maximum, @"Arithmetic clamp bounds are reversed");
    [self mpsFillComparison:&p];
    id<MTLBuffer> mask;
    if (state) {
        CNNRequire([state isKindOfClass:[MPSCNNArithmeticGradientState class]], @"Arithmetic requires an arithmetic gradient state");
        MPSCNNArithmeticGradientState *record = (id)state;
        mask = (id)[record resourceAtIndex:0 allocateMemory:YES];
        CNNRequire(mask.length >= maskLength(dst, p.dst.channels), @"Arithmetic mask buffer is too small");
        p.maskWidth = CNNSize(dst.width);
        p.maskHeight = CNNSize(dst.height);
        p.maskChannels = p.dst.channels;
        p.hasMask = YES;
        record.mpsFirst = a;
        record.mpsSecond = b;
        record.mpsOutput = p.dst;
        record.mpsShape = MTLSizeMake(dst.width, dst.height, dst.numberOfImages);
        record.mpsEncoded = YES;
    } else {
        mask = CNNSharedBuffer(self.device, sizeof(uint32_t));
    }
    CNNDispatch(self, cb, shader, @"cnnArithmetic", images, dst, &p, sizeof(p), @[mask], NULL, CNNGrid(p.dst));
}
#endif
@end

@implementation MPSCNNArithmeticGradient {
#if __OBJC2__
    ArithmeticConfig _config;
#endif
}
#if __OBJC2__
ARITHMETIC_CONFIG
BROADCAST_STRIDE(1, Secondary, X)
BROADCAST_STRIDE(1, Secondary, Y)
- (BOOL)isSecondarySourceFilter { return _config.secondaryFilter; }
- (instancetype)mpsInitArithmeticGradientWithDevice:(id<MTLDevice>)device secondary:(BOOL)secondary {
    if ((self = [super initWithDevice:device])) {
        _config = defaults;
        _config.secondaryFilter = secondary;
    }
    return self;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device isSecondarySourceFilter:(BOOL)secondary {
    return [self mpsInitArithmeticGradientWithDevice:device secondary:secondary];
}
CNN_CODER_CONFIG(_config, @"arithmeticGradient")
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSCNNArithmeticGradient *copy = [[[self class] allocWithZone:zone] mpsInitArithmeticGradientWithDevice:device secondary:self.isSecondarySourceFilter];
    if (copy) copy->_config = _config;
    return copy;
}
- (uint32_t)mpsOperation {
    [NSException raise:NSInvalidArgumentException format:@"%@ requires a concrete arithmetic gradient", self.class];
    return 0;
}
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    MPSCNNArithmeticGradientState *record = states.firstObject;
    if (![record isKindOfClass:[MPSCNNArithmeticGradientState class]] || !record.mpsEncoded) {
        return [super destinationImageDescriptorForSourceImages:images sourceStates:states];
    }
    ArithmeticOperand target = self.isSecondarySourceFilter ? record.mpsSecond : record.mpsFirst;
    return CNNImageShape(images[0], target.width, target.height, MPSCheckedAdd(self.destinationFeatureChannelOffset, target.channels),
        record.mpsShape.depth);
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNArithmeticPass p = {0};
    CNNSource a = *[self mpsSourceAtIndex:0], b = *[self mpsSourceAtIndex:1];
    NSUInteger channels = dst.featureChannels - MIN(dst.featureChannels, self.destinationFeatureChannelOffset);
    ArithmeticOperand target = {CNNSize(dst.width), CNNSize(dst.height), CNNSize(channels), 1, a};
    id<MTLBuffer> mask;
    if (state) {
        CNNRequire([state isKindOfClass:[MPSCNNArithmeticGradientState class]], @"Arithmetic gradient requires the forward arithmetic state");
        MPSCNNArithmeticGradientState *record = (id)state;
        CNNRequire(record.mpsEncoded, @"The arithmetic gradient state has no forward mask");
        target = self.isSecondarySourceFilter ? record.mpsSecond : record.mpsFirst;
        p.hasMask = YES;
        p.maskWidth = CNNSize(record.mpsShape.width);
        p.maskHeight = CNNSize(record.mpsShape.height);
        p.maskChannels = record.mpsOutput.channels;
        p.clipX = record.mpsOutput.x;
        p.clipY = record.mpsOutput.y;
        p.clipWidth = record.mpsOutput.width;
        p.clipHeight = record.mpsOutput.height;
        p.maskFirstImage = record.mpsOutput.image;
        p.maskImageCount = record.mpsOutput.count;
        p.targetFirstImage = CNNSize((NSUInteger)target.source.offset.z);
        a.offset.z = p.maskFirstImage;
        channels = target.channels;
        a.channelOffset = record.mpsOutput.channelStart - images[0].mpsFeatureChannelOffset;
        a.channelLimit = record.mpsOutput.channels;
        mask = (id)[record resourceAtIndex:0 allocateMemory:YES];
    } else {
        target.source.offset = (MPSOffset){0, 0, 0};
        target.source.strideX = dst.width != 1 || images[0].width == 1;
        target.source.strideY = dst.height != 1 || images[0].height == 1;
        target.channelsStride = channels != 1 || images[0].featureChannels == 1;
        mask = CNNSharedBuffer(self.device, sizeof(uint32_t));
    }
    p.dst = CNNOutput(self, dst, channels);
    NSUInteger imageCount = p.hasMask ? p.maskImageCount : p.dst.count;
    p.src = CNNImage(images[0], a, imageCount);
    p.other = CNNImage(images[1], b, imageCount);
    p.targetWidth = p.hasMask ? MIN(p.src.width, p.maskWidth) : p.src.width;
    p.targetHeight = p.hasMask ? MIN(p.src.height, p.maskHeight) : p.src.height;
    p.targetChannels = p.src.channels;
    p.targetStrideX = CNNSize(target.source.strideX);
    p.targetStrideY = CNNSize(target.source.strideY);
    p.targetStrideC = target.channelsStride;
    p.targetX = MPSImageShaderOffset(target.source.offset.x - (NSInteger)p.clipX);
    p.targetY = MPSImageShaderOffset(target.source.offset.y - (NSInteger)p.clipY);
    p.otherStride = _config.secondChannels;
    p.operation = self.mpsOperation;
    p.secondary = self.isSecondarySourceFilter;
    p.primaryScale = _config.primary;
    p.secondaryScale = _config.secondary;
    CNNDispatch(self, cb, shader, @"cnnArithmeticGradient", images, dst, &p, sizeof(p), @[mask], NULL, CNNGrid(p.dst));
}
#endif
@end

#if __OBJC2__
#define OPERATION(name) - (uint32_t)mpsOperation { return Arithmetic##name; }
#define FORWARD_OPERATION(name) \
OPERATION(name) \
- (instancetype)initWithDevice:(id<MTLDevice>)device { return [super mpsInitArithmeticWithDevice:device]; } \
CNN_INIT_DECODER
#define GRADIENT_OPERATION(name) \
OPERATION(name)
#else
#define OPERATION(name)
#define FORWARD_OPERATION(name)
#define GRADIENT_OPERATION(name)
#endif
@implementation MPSCNNAdd
FORWARD_OPERATION(Add)
@end
@implementation MPSCNNSubtract
FORWARD_OPERATION(Subtract)
@end
@implementation MPSCNNMultiply
FORWARD_OPERATION(Multiply)
@end
@implementation MPSCNNDivide
FORWARD_OPERATION(Divide)
@end
@implementation MPSCNNAddGradient
GRADIENT_OPERATION(Add)
@end
@implementation MPSCNNSubtractGradient
GRADIENT_OPERATION(Subtract)
@end
@implementation MPSCNNMultiplyGradient
GRADIENT_OPERATION(Multiply)
@end

@implementation MPSNNCompare {
#if __OBJC2__
    struct { uint32_t operation; float threshold; } _comparison;
#endif
}
OPERATION(Compare)
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device { return [super mpsInitArithmeticWithDevice:device]; }
// GUESS: Zero initialization selects exact equality.
- (MPSNNComparisonType)comparisonType { return _comparison.operation; }
- (void)setComparisonType:(MPSNNComparisonType)value {
    CNNRequire(value <= MPSNNComparisonTypeGreaterOrEqual, @"Unknown arithmetic comparison");
    _comparison.operation = (uint32_t)value;
}
- (float)threshold { return _comparison.threshold; }
- (void)setThreshold:(float)value { _comparison.threshold = value; }
- (void)mpsFillComparison:(CNNArithmeticPass *)p {
    p->compare = _comparison.operation;
    p->threshold = _comparison.threshold;
}
CNN_CODER_CONFIG(_comparison, @"comparison")
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSNNCompare *copy = [super mpsNewCopyWithZone:zone device:device];
    if (copy) copy->_comparison = _comparison;
    return copy;
}
#endif
@end
