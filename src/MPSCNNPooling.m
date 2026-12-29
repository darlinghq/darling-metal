// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNInternal.h"
#import <Metal/stubs.h>

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-pooling.metal.inc"
;

typedef NS_ENUM(uint32_t, CNNPoolOperation) {
    CNNPoolMax,
    CNNPoolAverage,
    CNNPoolL2,
};

@interface MPSCNNPooling (MPSCNNPoolingOperation)
- (CNNPoolOperation)mpsPoolOperation;
@end
@interface MPSCNNPoolingGradient (MPSCNNPoolingOperation)
- (CNNPoolOperation)mpsPoolOperation;
@end

#define WINDOW_ARGUMENTS kernelWidth:(NSUInteger)width kernelHeight:(NSUInteger)height
#define STRIDE_ARGUMENTS strideInPixelsX:(NSUInteger)sx strideInPixelsY:(NSUInteger)sy
#define DILATION_ARGUMENTS dilationRateX:(NSUInteger)dx dilationRateY:(NSUInteger)dy
#define POOL_INIT(device, s, dx, dy) \
    if ((self = [super initWithDevice:device])) { \
        CNNSetWindow([self mpsSourceAtIndex:s], width, height, sx, sy, dx, dy); \
    } \
    return self
#define POOL_OPERATION(op) - (CNNPoolOperation)mpsPoolOperation { return op; }

static NSUInteger gradientExtent(NSUInteger length, NSInteger offset, NSUInteger requested) {
    int64_t first = MPSImageShaderOffset(offset);
    int64_t last = requested > (NSUInteger)INT32_MAX ? (int64_t)length : first + requested;
    return (NSUInteger)MAX(0, MIN((int64_t)length, last) - MAX(first, 0));
}

__attribute__((visibility("hidden")))
@interface MPSPoolingResultState : MPSNNGradientState
@property (nonatomic) NSUInteger padX;
@property (nonatomic) NSUInteger padY;
@end

@implementation MPSPoolingResultState
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray *)images sourceStates:(NSArray *)states
    forKernel:(MPSKernel *)kernel suggestedDescriptor:(MPSImageDescriptor *)descriptor {
    descriptor = [super destinationImageDescriptorForSourceImages:images sourceStates:states forKernel:kernel
                                              suggestedDescriptor:descriptor];
    if ([kernel isKindOfClass:[MPSCNNPoolingGradient class]]) {
        MPSCNNPoolingGradient *gradient = (MPSCNNPoolingGradient *)kernel;
        gradient.sourceSize = self.mpsForwardClip.size;
        if ([gradient isKindOfClass:[MPSCNNPoolingAverageGradient class]]) {
            MPSCNNPoolingAverageGradient *average = (MPSCNNPoolingAverageGradient *)gradient;
            average.zeroPadSizeX = self.padX;
            average.zeroPadSizeY = self.padY;
        }
    }
    return descriptor;
}
@end
#else
#define POOL_OPERATION(op)
#endif

@implementation MPSCNNPooling
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device WINDOW_ARGUMENTS {
    // QUIRK: the short initializer has unit stride. Undocumented; observed on macOS 27.3, arm64 (tier 2). Test:
    // mps_measured.
    return [self initWithDevice:device kernelWidth:width kernelHeight:height strideInPixelsX:1 strideInPixelsY:1];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device WINDOW_ARGUMENTS STRIDE_ARGUMENTS {
    POOL_INIT(device, 0, 1, 1);
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device kernelWidth:self.kernelWidth kernelHeight:self.kernelHeight
        strideInPixelsX:self.strideInPixelsX strideInPixelsY:self.strideInPixelsY];
}
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    MPSImageDescriptor *descriptor = [super destinationImageDescriptorForSourceImages:images sourceStates:states];
    if ([self isKindOfClass:[MPSCNNPoolingAverage class]] && (self.padding.paddingMethod & MPSNNPaddingMethodExcludeEdges)) {
        self.edgeMode = MPSImageEdgeModeClamp;
    }
    return descriptor;
}
- (CNNPoolOperation)mpsPoolOperation {
    [NSException raise:NSInvalidArgumentException format:@"%@ requires a concrete pooling operation", self.class];
    return CNNPoolMax;
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)sources state:(MPSState *)state destination:(MPSImage *)destination {
    MPSImage *image = sources[0];
    CNNPoolingPass p = {0};
    p.operation = [self mpsPoolOperation];
    p.dst = CNNOutput(self, destination, [self mpsOutputChannels:sources]);
    p.src = CNNImage(image, *[self mpsSourceAtIndex:0], p.dst.count);
    if (p.operation == CNNPoolAverage) {
        MPSCNNPoolingAverage *average = (MPSCNNPoolingAverage *)self;
        p.padX = CNNSize(average.zeroPadSizeX);
        p.padY = CNNSize(average.zeroPadSizeY);
    }
    CNNDispatch(self, cb, shader, @"cnnPool", sources, destination, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
- (MPSState *)mpsResultState:(id<MTLCommandBuffer>)cb source:(MPSImage *)source destination:(MPSImage *)destination {
    MPSPoolingResultState *state = (id)CNNResultState([MPSPoolingResultState class], cb, source, destination,
        self, nil);
    if ([self isKindOfClass:[MPSCNNPoolingAverage class]]) {
        MPSCNNPoolingAverage *average = (MPSCNNPoolingAverage *)self;
        state.padX = average.zeroPadSizeX;
        state.padY = average.zeroPadSizeY;
    }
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

@implementation MPSCNNPoolingGradient
#if __OBJC2__
@synthesize sourceSize = _sourceSize;
- (instancetype)initWithDevice:(id<MTLDevice>)device WINDOW_ARGUMENTS {
    // QUIRK: the short initializer has unit stride. Undocumented; observed on macOS 27.3, arm64 (tier 2). Test:
    // mps_measured.
    return [self initWithDevice:device kernelWidth:width kernelHeight:height strideInPixelsX:1 strideInPixelsY:1];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device WINDOW_ARGUMENTS STRIDE_ARGUMENTS {
    if ((self = [super initWithDevice:device])) {
        CNNSetWindow([self mpsSourceAtIndex:1], width, height, sx, sy, 1, 1);
        self.primaryStrideInPixelsX = sx;
        self.primaryStrideInPixelsY = sy;
        _sourceSize = MTLSizeMake(NSUIntegerMax, NSUIntegerMax, NSUIntegerMax);
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _sourceSize = MTLSizeMake([coder decodeInt64ForKey:@"sourceWidth"], [coder decodeInt64ForKey:@"sourceHeight"],
            [coder decodeInt64ForKey:@"sourceDepth"]);
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_sourceSize.width forKey:@"sourceWidth"];
    [coder encodeInt64:_sourceSize.height forKey:@"sourceHeight"];
    [coder encodeInt64:_sourceSize.depth forKey:@"sourceDepth"];
}
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device kernelWidth:self.secondaryKernelWidth
        kernelHeight:self.secondaryKernelHeight strideInPixelsX:self.secondaryStrideInPixelsX strideInPixelsY:self.secondaryStrideInPixelsY];
}
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSCNNPoolingGradient *copy = [super copyWithZone:zone device:device];
    copy.sourceSize = self.sourceSize;
    return copy;
}
- (CNNPoolOperation)mpsPoolOperation {
    [NSException raise:NSInvalidArgumentException format:@"%@ requires a concrete pooling gradient", self.class];
    return CNNPoolMax;
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)sources state:(MPSState *)state destination:(MPSImage *)destination {
    CNNSource primary = *[self mpsSourceAtIndex:0], secondary = *[self mpsSourceAtIndex:1];
    CNNPoolingPass p = {0};
    p.operation = [self mpsPoolOperation];
    p.dst = CNNOutput(self, destination, [self mpsOutputChannels:sources]);
    p.dst.count = (uint32_t)MIN(p.dst.count, self.sourceSize.depth);
    p.src = CNNImage(sources[0], primary, p.dst.count);
    p.original = CNNImage(sources[1], secondary, p.dst.count);
    p.inputWidth = CNNSize(gradientExtent(sources[0].width, primary.offset.x, self.sourceSize.width));
    p.inputHeight = CNNSize(gradientExtent(sources[0].height, primary.offset.y, self.sourceSize.height));
    // The first valid gradient can follow the requested origin.
    p.original.x -= MIN(p.src.x, 0) * (int)p.original.strideX;
    p.original.y -= MIN(p.src.y, 0) * (int)p.original.strideY;
    p.src.x = MAX(p.src.x, 0);
    p.src.y = MAX(p.src.y, 0);
    p.targetX = p.dst.x;
    p.targetY = p.dst.y;
    if (p.operation == CNNPoolAverage) {
        MPSCNNPoolingAverageGradient *average = (MPSCNNPoolingAverageGradient *)self;
        p.padX = CNNSize(average.zeroPadSizeX);
        p.padY = CNNSize(average.zeroPadSizeY);
    }
    CNNDispatch(self, cb, shader, @"cnnPoolGradient", sources, destination, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
#endif
@end

#if __OBJC2__
#define POOL_CONSTRUCTOR \
- (instancetype)initWithDevice:(id<MTLDevice>)device WINDOW_ARGUMENTS STRIDE_ARGUMENTS { \
    return [super initWithDevice:device kernelWidth:width kernelHeight:height strideInPixelsX:sx strideInPixelsY:sy]; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    return [super initWithCoder:coder device:device]; \
}

#define AVERAGE_PARAMETERS(kind) \
@synthesize zeroPadSizeX = _zeroPadSizeX, zeroPadSizeY = _zeroPadSizeY; \
- (instancetype)initWithDevice:(id<MTLDevice>)device WINDOW_ARGUMENTS STRIDE_ARGUMENTS { \
    return [super initWithDevice:device kernelWidth:width kernelHeight:height strideInPixelsX:sx strideInPixelsY:sy]; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        _zeroPadSizeX = [coder decodeInt64ForKey:@"zeroPadSizeX"]; \
        _zeroPadSizeY = [coder decodeInt64ForKey:@"zeroPadSizeY"]; \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [coder encodeInt64:_zeroPadSizeX forKey:@"zeroPadSizeX"]; \
    [coder encodeInt64:_zeroPadSizeY forKey:@"zeroPadSizeY"]; \
} \
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    kind *copy = [super copyWithZone:zone device:device]; \
    copy.zeroPadSizeX = self.zeroPadSizeX; \
    copy.zeroPadSizeY = self.zeroPadSizeY; \
    return copy; \
}
#else
#define POOL_CONSTRUCTOR
#define AVERAGE_PARAMETERS(kind)
#endif

@implementation MPSCNNPoolingAverage
POOL_OPERATION(CNNPoolAverage)
AVERAGE_PARAMETERS(MPSCNNPoolingAverage)
@end
@implementation MPSCNNPoolingAverageGradient
POOL_OPERATION(CNNPoolAverage)
AVERAGE_PARAMETERS(MPSCNNPoolingAverageGradient)
@end
@implementation MPSCNNPoolingMax
POOL_OPERATION(CNNPoolMax)
POOL_CONSTRUCTOR
@end
@implementation MPSCNNPoolingMaxGradient
POOL_OPERATION(CNNPoolMax)
POOL_CONSTRUCTOR
@end
@implementation MPSCNNPoolingL2Norm
POOL_OPERATION(CNNPoolL2)
POOL_CONSTRUCTOR
@end
@implementation MPSCNNPoolingL2NormGradient
POOL_OPERATION(CNNPoolL2)
POOL_CONSTRUCTOR
@end

@implementation MPSCNNDilatedPoolingMax
POOL_OPERATION(CNNPoolMax)
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device WINDOW_ARGUMENTS DILATION_ARGUMENTS STRIDE_ARGUMENTS {
    if ((self = [super initWithDevice:device kernelWidth:width kernelHeight:height strideInPixelsX:sx strideInPixelsY:sy])) {
        CNNSetWindow([self mpsSourceAtIndex:0], width, height, sx, sy, dx, dy);
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device kernelWidth:self.kernelWidth kernelHeight:self.kernelHeight
        dilationRateX:self.dilationRateX dilationRateY:self.dilationRateY strideInPixelsX:self.strideInPixelsX strideInPixelsY:self.strideInPixelsY];
}
#endif
@end

@implementation MPSCNNDilatedPoolingMaxGradient
POOL_OPERATION(CNNPoolMax)
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device WINDOW_ARGUMENTS DILATION_ARGUMENTS STRIDE_ARGUMENTS {
    if ((self = [super initWithDevice:device kernelWidth:width kernelHeight:height strideInPixelsX:sx strideInPixelsY:sy])) {
        CNNSetWindow([self mpsSourceAtIndex:1], width, height, sx, sy, dx, dy);
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device kernelWidth:self.secondaryKernelWidth
        kernelHeight:self.secondaryKernelHeight dilationRateX:self.secondaryDilationRateX dilationRateY:self.secondaryDilationRateY
        strideInPixelsX:self.secondaryStrideInPixelsX strideInPixelsY:self.secondaryStrideInPixelsY];
}
#endif
@end
