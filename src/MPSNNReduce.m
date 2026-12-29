// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNImageOperations.h"

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-output.metal.inc"
#include "mps/cnn-reduce.metal.inc"
;

enum { ReduceRow, ReduceColumn, ReduceChannels };
enum { ReduceSum, ReduceMean, ReduceMin, ReduceMax, ReduceArgumentMin, ReduceArgumentMax };
enum { ReduceDot, ReduceWeightedMean, ReduceNonzeroMean, ReduceCorrelation };

@interface MPSNNReduceUnary ()
- (instancetype)mpsInitReductionWithDevice:(id<MTLDevice>)device;
- (uint32_t)mpsAxis;
- (uint32_t)mpsOperation;
- (float)mpsReductionWeight;
@end
@interface MPSNNReduceBinary ()
- (instancetype)mpsInitReductionWithDevice:(id<MTLDevice>)device;
- (uint32_t)mpsOperation;
- (void)mpsFillReductionPass:(CNNReducePass *)pass;
@end

static void setSource(CNNReducePass *p, MTLRegion region, MPSImage *image, CNNSource geometry, BOOL other) {
    geometry.offset = (MPSOffset){0, 0, region.origin.z};
    CNNImageInfo info = CNNImage(image, geometry, p->dst.count);
    if (other) {
        p->other = info;
        p->otherWidth = CNNSize(region.size.width);
        p->otherHeight = CNNSize(region.size.height);
        p->otherX = CNNSize(region.origin.x);
        p->otherY = CNNSize(region.origin.y);
    } else {
        p->src = info;
        p->width = CNNSize(region.size.width);
        p->height = CNNSize(region.size.height);
        p->srcX = CNNSize(region.origin.x);
        p->srcY = CNNSize(region.origin.y);
    }
}
#endif

@implementation MPSNNReduceUnary
#if __OBJC2__
@synthesize clipRectSource = _clipRectSource;
@dynamic offset;

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self mpsInitReductionWithDevice:device];
}
- (instancetype)mpsInitReductionWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) _clipRectSource = MPSRectNoClip;
    return self;
}
CNN_CODER_CONFIG(_clipRectSource, @"clipRectSource")
CNN_COPY_CONFIG(MPSNNReduceUnary, _clipRectSource)

- (uint32_t)mpsAxis { return ReduceChannels; }
- (uint32_t)mpsOperation {
    [NSException raise:NSInvalidArgumentException format:@"%@ requires a concrete reduction", self.class];
    return 0;
}
- (float)mpsReductionWeight { return 1.0f; }

- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)sources {
    return self.mpsAxis == ReduceChannels ? 1 : [super mpsOutputChannels:sources];
}

- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    MPSImage *src = images[0];
    MTLRegion r = CNNIntersectImage(self.clipRectSource, src);
    return CNNImageShape(src, self.mpsAxis == ReduceRow ? 1 : r.size.width, self.mpsAxis == ReduceColumn ? 1 : r.size.height,
        MPSCheckedAdd(self.destinationFeatureChannelOffset, [self mpsOutputChannels:images]), r.size.depth);
}

- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNReducePass p = {0};
    MTLRegion r = CNNIntersectImage(self.clipRectSource, images[0]);
    if (!r.size.width || !r.size.height || !r.size.depth) return;
    p.dst = CNNOutput(self, dst, [self mpsOutputChannels:images]);
    p.dst.width = MIN(p.dst.width, self.mpsAxis == ReduceRow ? 1 : r.size.width);
    p.dst.height = MIN(p.dst.height, self.mpsAxis == ReduceColumn ? 1 : r.size.height);
    p.dst.count = MIN(p.dst.count, r.size.depth);
    setSource(&p, r, images[0], *[self mpsSourceAtIndex:0], NO);
    p.axis = self.mpsAxis;
    p.operation = self.mpsOperation;
    p.weight = self.mpsReductionWeight;
    CNNDispatch(self, cb, shader, @"cnnReduce", images, dst, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
#endif
@end

#if __OBJC2__
#define REDUCTION(axis, operation) \
- (instancetype)initWithDevice:(id<MTLDevice>)device { return [super mpsInitReductionWithDevice:device]; } \
CNN_INIT_DECODER \
- (uint32_t)mpsAxis { return Reduce##axis; } \
- (uint32_t)mpsOperation { return Reduce##operation; }
#else
#define REDUCTION(axis, operation)
#endif

@implementation MPSNNReduceRowSum
REDUCTION(Row, Sum)
@end
@implementation MPSNNReduceRowMean
REDUCTION(Row, Mean)
@end
@implementation MPSNNReduceRowMin
REDUCTION(Row, Min)
@end
@implementation MPSNNReduceRowMax
REDUCTION(Row, Max)
@end
@implementation MPSNNReduceColumnSum
REDUCTION(Column, Sum)
@end
@implementation MPSNNReduceColumnMean
REDUCTION(Column, Mean)
@end
@implementation MPSNNReduceColumnMin
REDUCTION(Column, Min)
@end
@implementation MPSNNReduceColumnMax
REDUCTION(Column, Max)
@end
@implementation MPSNNReduceFeatureChannelsMean
REDUCTION(Channels, Mean)
@end
@implementation MPSNNReduceFeatureChannelsMin
REDUCTION(Channels, Min)
@end
@implementation MPSNNReduceFeatureChannelsMax
REDUCTION(Channels, Max)
@end
@implementation MPSNNReduceFeatureChannelsArgumentMin
REDUCTION(Channels, ArgumentMin)
@end
@implementation MPSNNReduceFeatureChannelsArgumentMax
REDUCTION(Channels, ArgumentMax)
@end
@implementation MPSNNReduceFeatureChannelsSum
#if __OBJC2__
- (uint32_t)mpsAxis { return ReduceChannels; }
- (uint32_t)mpsOperation { return ReduceSum; }
@synthesize weight = _weight;
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super mpsInitReductionWithDevice:device])) _weight = 1.0f;
    return self;
}
- (float)mpsReductionWeight { return _weight; }
CNN_CODER_CONFIG(_weight, @"weight")
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSNNReduceFeatureChannelsSum *copy = [super mpsNewCopyWithZone:zone device:device];
    copy.weight = _weight;
    return copy;
}
#endif
@end

@implementation MPSNNReduceBinary
#if __OBJC2__
@synthesize primarySourceClipRect = _primarySourceClipRect, secondarySourceClipRect = _secondarySourceClipRect;
@dynamic primaryOffset, secondaryOffset;

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self mpsInitReductionWithDevice:device];
}
- (instancetype)mpsInitReductionWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _primarySourceClipRect = MPSRectNoClip;
        _secondarySourceClipRect = MPSRectNoClip;
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        NSData *primary = [coder decodeObjectOfClass:[NSData class] forKey:@"primarySourceClipRect"];
        NSData *secondary = [coder decodeObjectOfClass:[NSData class] forKey:@"secondarySourceClipRect"];
        CNNRequire(primary.length == sizeof(MTLRegion) && secondary.length == sizeof(MTLRegion), @"Invalid reduction clip archive");
        [primary getBytes:&_primarySourceClipRect length:sizeof(MTLRegion)];
        [secondary getBytes:&_secondarySourceClipRect length:sizeof(MTLRegion)];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeObject:[NSData dataWithBytes:&_primarySourceClipRect length:sizeof(MTLRegion)] forKey:@"primarySourceClipRect"];
    [coder encodeObject:[NSData dataWithBytes:&_secondarySourceClipRect length:sizeof(MTLRegion)] forKey:@"secondarySourceClipRect"];
}
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSNNReduceBinary *copy = [super mpsNewCopyWithZone:zone device:device];
    copy.primarySourceClipRect = _primarySourceClipRect;
    copy.secondarySourceClipRect = _secondarySourceClipRect;
    return copy;
}
- (uint32_t)mpsOperation {
    [NSException raise:NSInvalidArgumentException format:@"%@ requires a concrete reduction", self.class];
    return 0;
}
- (void)mpsFillReductionPass:(CNNReducePass *)pass { }
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)sources { return 1; }

- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    MTLRegion a = CNNIntersectImage(self.primarySourceClipRect, images[0]);
    MTLRegion b = CNNIntersectImage(self.secondarySourceClipRect, images[1]);
    return CNNImageShape(images[0], MIN(a.size.width, b.size.width), MIN(a.size.height, b.size.height),
        MPSCheckedAdd(self.destinationFeatureChannelOffset, [self mpsOutputChannels:images]), MIN(a.size.depth, b.size.depth));
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNReducePass p = {0};
    MTLRegion a = CNNIntersectImage(self.primarySourceClipRect, images[0]);
    MTLRegion b = CNNIntersectImage(self.secondarySourceClipRect, images[1]);
    if (!a.size.width || !a.size.height || !b.size.width || !b.size.height || !a.size.depth || !b.size.depth) return;
    p.dst = CNNOutput(self, dst, [self mpsOutputChannels:images]);
    p.dst.count = MIN(p.dst.count, MIN(a.size.depth, b.size.depth));
    setSource(&p, a, images[0], *[self mpsSourceAtIndex:0], NO);
    setSource(&p, b, images[1], *[self mpsSourceAtIndex:1], YES);
    CNNRequire(p.src.channels && p.src.channels == p.other.channels, @"Binary reduction needs matching source channels");
    p.operation = self.mpsOperation;
    [self mpsFillReductionPass:&p];
    CNNDispatch(self, cb, shader, @"cnnReduceBinary", images, dst, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
#endif
@end

@implementation MPSNNReduceFeatureChannelsAndWeightsMean
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device { return [super mpsInitReductionWithDevice:device]; }
CNN_INIT_DECODER
- (uint32_t)mpsOperation { return ReduceWeightedMean; }
#endif
@end

@implementation MPSNNReduceFeatureChannelsAndWeightsSum
#if __OBJC2__
@synthesize doWeightedSumByNonZeroWeights = _doWeightedSumByNonZeroWeights;
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device doWeightedSumByNonZeroWeights:false];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device doWeightedSumByNonZeroWeights:(bool)value {
    if ((self = [super mpsInitReductionWithDevice:device])) _doWeightedSumByNonZeroWeights = value;
    return self;
}
- (uint32_t)mpsOperation { return _doWeightedSumByNonZeroWeights ? ReduceNonzeroMean : ReduceDot; }
CNN_CODER_CONFIG(_doWeightedSumByNonZeroWeights, @"nonzeroWeights")
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSNNReduceFeatureChannelsAndWeightsSum *copy = [super mpsNewCopyWithZone:zone device:device];
    if (copy) copy->_doWeightedSumByNonZeroWeights = _doWeightedSumByNonZeroWeights;
    return copy;
}
#endif
@end

@implementation MPSNNLocalCorrelation {
#if __OBJC2__
    struct { uint32_t x, y, strideX, strideY; } _window;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device windowInX:0 windowInY:0 strideInX:1 strideInY:1];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device windowInX:(NSUInteger)x windowInY:(NSUInteger)y
    strideInX:(NSUInteger)strideX strideInY:(NSUInteger)strideY {
    if ((self = [super mpsInitReductionWithDevice:device])) {
        self.windowInX = x;
        self.windowInY = y;
        self.strideInX = strideX;
        self.strideInY = strideY;
    }
    return self;
}
- (NSUInteger)windowInX { return _window.x; }
- (NSUInteger)windowInY { return _window.y; }
- (NSUInteger)strideInX { return _window.strideX; }
- (NSUInteger)strideInY { return _window.strideY; }
- (void)setWindowInX:(NSUInteger)x { _window.x = CNNSize(x); }
- (void)setWindowInY:(NSUInteger)y { _window.y = CNNSize(y); }
- (void)setStrideInX:(NSUInteger)x { CNNRequire(x > 0, @"Correlation stride must be positive"); _window.strideX = CNNSize(x); }
- (void)setStrideInY:(NSUInteger)y { CNNRequire(y > 0, @"Correlation stride must be positive"); _window.strideY = CNNSize(y); }
- (uint32_t)mpsOperation { return ReduceCorrelation; }
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)sources {
    return CNNSize(MPSCheckedMultiply(2UL * _window.x + 1, 2UL * _window.y + 1));
}
- (void)mpsFillReductionPass:(CNNReducePass *)p {
    CNNSize(MPSCheckedMultiply(_window.x, _window.strideX));
    CNNSize(MPSCheckedMultiply(_window.y, _window.strideY));
    p->windowX = _window.x;
    p->windowY = _window.y;
    p->strideX = _window.strideX;
    p->strideY = _window.strideY;
}
CNN_CODER_CONFIG(_window, @"correlationWindow")
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSNNLocalCorrelation *copy = [super mpsNewCopyWithZone:zone device:device];
    if (copy) copy->_window = _window;
    return copy;
}
#endif
@end
