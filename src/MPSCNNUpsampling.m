// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNInternal.h"
#import <Metal/stubs.h>

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-upsampling.metal.inc"
;

#define UPSAMPLING_ARGS integerScaleFactorX:(NSUInteger)x integerScaleFactorY:(NSUInteger)y
#define SCALE_STORAGE \
- (double)scaleFactorX { return _scaleX; } \
- (double)scaleFactorY { return _scaleY; } \
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device scaleX:(NSUInteger)x scaleY:(NSUInteger)y { \
    CNNRequire(x > 0 && y > 0, @"Upsampling scale must be positive"); \
    if ((self = [super initWithDevice:device])) { _scaleX = CNNSize(x); _scaleY = CNNSize(y); } \
    return self; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        _scaleX = CNNSize([coder decodeIntegerForKey:@"scaleX"]); \
        _scaleY = CNNSize([coder decodeIntegerForKey:@"scaleY"]); \
        CNNRequire(_scaleX && _scaleY, @"Upsampling scale must be positive"); \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [coder encodeInteger:_scaleX forKey:@"scaleX"]; \
    [coder encodeInteger:_scaleY forKey:@"scaleY"]; \
} \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    return [[[self class] allocWithZone:zone] mpsInitWithDevice:device scaleX:_scaleX scaleY:_scaleY]; \
}

__attribute__((visibility("hidden")))
@interface MPSUpsamplingResultState : MPSNNGradientState
@property (nonatomic) BOOL alignCorners;
@end
@implementation MPSUpsamplingResultState
@end
#endif

@implementation MPSCNNUpsampling {
#if __OBJC2__
    uint32_t _scaleX, _scaleY;
#endif
}
#if __OBJC2__
SCALE_STORAGE
- (BOOL)alignCorners { return NO; }
- (BOOL)isBackwards { return YES; }

- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    MPSImageDescriptor *desc = [super destinationImageDescriptorForSourceImages:images sourceStates:states];
    self.offset = (MPSOffset){0, 0, 0};
    // QUIRK: an upsampled result has the source dimensions times the scale. Evidence: black box on
    // macOS 27.3, arm64 (tier 2). Test: guest/mps_cnn1.m.
    desc.width = CNNSize(MPSCheckedMultiply(images[0].width, _scaleX));
    desc.height = CNNSize(MPSCheckedMultiply(images[0].height, _scaleY));
    return desc;
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)destination {
    CNNUpsamplingPass p = {0};
    p.dst = CNNOutput(self, destination, [self mpsOutputChannels:images]);
    p.src = CNNImage(images[0], *[self mpsSourceAtIndex:0], p.dst.count);
    p.scaleX = _scaleX;
    p.scaleY = _scaleY;
    p.inputWidth = p.src.width;
    p.inputHeight = p.src.height;
    p.outputWidth = CNNSize(MPSCheckedMultiply(p.src.width, _scaleX));
    p.outputHeight = CNNSize(MPSCheckedMultiply(p.src.height, _scaleY));
    p.linear = [self isKindOfClass:[MPSCNNUpsamplingBilinear class]];
    p.corners = self.alignCorners;
    CNNDispatch(self, cb, shader, @"cnnUpsampling", images, destination, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
- (MPSState *)mpsResultState:(id<MTLCommandBuffer>)cb source:(MPSImage *)source destination:(MPSImage *)destination {
    MPSUpsamplingResultState *state = (id)CNNResultState([MPSUpsamplingResultState class], cb,
        source, destination, self, nil);
    state.alignCorners = self.alignCorners;
    return state;
}
- (MPSState *)resultStateForSourceImage:(MPSImage *)source sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return [self mpsResultState:nil source:source destination:destination];
}
- (MPSState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return [self mpsResultState:cb source:source destination:destination];
}
#endif
@end

@implementation MPSCNNUpsamplingNearest
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device UPSAMPLING_ARGS {
    return [super mpsInitWithDevice:device scaleX:x scaleY:y];
}
#endif
@end

@implementation MPSCNNUpsamplingBilinear {
#if __OBJC2__
    BOOL _corners;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device UPSAMPLING_ARGS {
    return [self initWithDevice:device integerScaleFactorX:x integerScaleFactorY:y alignCorners:NO];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device UPSAMPLING_ARGS alignCorners:(BOOL)corners {
    if ((self = [super mpsInitWithDevice:device scaleX:x scaleY:y])) {
        _corners = corners;
    }
    return self;
}
- (BOOL)alignCorners { return _corners; }
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _corners = [coder decodeBoolForKey:@"alignCorners"];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeBool:_corners forKey:@"alignCorners"];
}
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device integerScaleFactorX:self.scaleFactorX
        integerScaleFactorY:self.scaleFactorY alignCorners:_corners];
}
#endif
@end

@implementation MPSCNNUpsamplingGradient {
#if __OBJC2__
    uint32_t _scaleX, _scaleY;
#endif
}
#if __OBJC2__
SCALE_STORAGE
- (BOOL)isBackwards { return NO; }
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)destination {
    CNNUpsamplingPass p = {0};
    p.dst = CNNOutput(self, destination, [self mpsOutputChannels:images]);
    p.src = CNNImage(images[0], *[self mpsSourceAtIndex:0], p.dst.count);
    p.scaleX = _scaleX;
    p.scaleY = _scaleY;
    p.inputWidth = CNNSize(images[1].width);
    p.inputHeight = CNNSize(images[1].height);
    p.outputWidth = MIN(p.src.width, CNNSize(MPSCheckedMultiply(p.inputWidth, _scaleX)));
    p.outputHeight = MIN(p.src.height, CNNSize(MPSCheckedMultiply(p.inputHeight, _scaleY)));
    p.linear = [self isKindOfClass:[MPSCNNUpsamplingBilinearGradient class]];
    // QUIRK: a gradient gives the same result with and without a forward state. Evidence: black box
    // on macOS 27.3, arm64 (tier 2). Test: mps-cnn1 "upsampling gradient".
    p.corners = [state isKindOfClass:[MPSUpsamplingResultState class]] && ((MPSUpsamplingResultState *)state).alignCorners;
    p.targetX = p.dst.x;
    p.targetY = p.dst.y;
    CNNDispatch(self, cb, shader, @"cnnUpsamplingGradient", @[images[0]], destination, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
#endif
@end

@implementation MPSCNNUpsamplingNearestGradient
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device UPSAMPLING_ARGS {
    return [super mpsInitWithDevice:device scaleX:x scaleY:y];
}
#endif
@end

@implementation MPSCNNUpsamplingBilinearGradient
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device UPSAMPLING_ARGS {
    return [super mpsInitWithDevice:device scaleX:x scaleY:y];
}
#endif
@end
