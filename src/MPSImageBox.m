// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#include <stdint.h>
#import "MPSImageFilterInternal.h"

#if __OBJC2__

typedef NS_ENUM(uint32_t, MPSWindowKind) {
    MPSWindowBox,
    MPSWindowTent,
    MPSWindowMax,
    MPSWindowMin,
};

// Keep the members scalar so the Objective-C and MSL layouts agree.
typedef struct {
    int32_t size;
    uint32_t kind;
    int32_t sourceOffset;
    uint32_t width, height;
    uint32_t originX, originY;
    uint32_t vertical, edgeMode;
} MPSWindowPass;

// Box, tent and maximum are separable: a horizontal and a vertical pass. A tent of width 2r + 1 weighs
// the pixel at distance d from the centre by r + 1 - d.
static NSString *const windowShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-separable-window.metal.inc"
;

// Encodes the two passes of a window filter; the pipeline is created on the first use and kept by the kernel.
static void encodeWindow(MPSUnaryImageKernel *kernel, id<MTLComputePipelineState> *pipeline,
                         MPSWindowKind kind, NSUInteger kernelWidth, NSUInteger kernelHeight,
                         id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source, id<MTLTexture> destination) {
    const id<MTLTexture> textures[] = { source, destination };
    MPSImageCheckTextures(kernel, commandBuffer, textures, 1, 2);
    MTLRegion clip;
    if (!MPSImageClip(kernel.clipRect, destination, &clip)) {
        return;
    }
    @synchronized (kernel) {
        if (!*pipeline) {
            *pipeline = MPSImageNewPipeline(kernel.device, windowShader, @"filterWindow");
        }
    }
    MPSWindowPass horizontal = {
        .size = (int32_t)kernelWidth,
        .kind = kind,
        .sourceOffset = MPSImageShaderOffset(kernel.offset.x),
        .width = (uint32_t)clip.size.width,
        .height = (uint32_t)source.height,
        .edgeMode = (uint32_t)kernel.edgeMode,
    };
    MPSWindowPass vertical = horizontal;
    vertical.size = (int32_t)kernelHeight;
    vertical.sourceOffset = MPSImageShaderOffset(kernel.offset.y);
    vertical.height = (uint32_t)clip.size.height;
    vertical.originX = (uint32_t)clip.origin.x;
    vertical.originY = (uint32_t)clip.origin.y;
    vertical.vertical = 1;

    id<MTLTexture> intermediate = MPSImageNewIntermediate(kernel.device, clip.size.width, source.height);
    const id<MTLTexture> first[] = { source, intermediate };
    const id<MTLTexture> second[] = { intermediate, destination };
    @try {
        MPSImageKeepAlive(commandBuffer, @[intermediate]);
        MPSImageDispatch(commandBuffer, *pipeline, first, 2, &horizontal, sizeof(horizontal), nil,
                         horizontal.width, horizontal.height);
        MPSImageDispatch(commandBuffer, *pipeline, second, 2, &vertical, sizeof(vertical), nil,
                         vertical.width, vertical.height);
    } @finally {
        [intermediate release];
    }
}

// GUESS: the documentation is silent on invalid odd-size arguments; raise for those inputs.
static BOOL isWindowSize(NSUInteger size) {
    return (size & 1) && size < (1 << 16);
}

@implementation MPSImageBox {
    NSUInteger _kernelWidth;
    NSUInteger _kernelHeight;
    id<MTLComputePipelineState> _pipeline;
}

@synthesize kernelWidth = _kernelWidth;
@synthesize kernelHeight = _kernelHeight;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                   kernelWidth:(NSUInteger)kernelWidth
                  kernelHeight:(NSUInteger)kernelHeight {
    if (!isWindowSize(kernelWidth) || !isWindowSize(kernelHeight)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"The width and height of a box or tent kernel have to be odd"];
    }
    if ((self = [super initWithDevice:device])) {
        _kernelWidth = kernelWidth;
        _kernelHeight = kernelHeight;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:kernelWidth:kernelHeight:"];
    return nil;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _kernelWidth = [coder decodeInt64ForKey:@"kernelWidth"];
        _kernelHeight = [coder decodeInt64ForKey:@"kernelHeight"];
        if (!isWindowSize(_kernelWidth) || !isWindowSize(_kernelHeight)) {
            [self release];
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS window size in archive"];
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_kernelWidth forKey:@"kernelWidth"];
    [coder encodeInt64:_kernelHeight forKey:@"kernelHeight"];
}

- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)size {
    return MPSFilterWindowSourceRegion(self, size, _kernelWidth, _kernelHeight);
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device kernelWidth:_kernelWidth
                                                kernelHeight:_kernelHeight];
}

- (void)dealloc {
    [_pipeline release];
    [super dealloc];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)sourceTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    const MPSWindowKind kind = [self isKindOfClass:[MPSImageTent class]] ? MPSWindowTent : MPSWindowBox;
    encodeWindow(self, &_pipeline, kind, _kernelWidth, _kernelHeight, commandBuffer, sourceTexture, destinationTexture);
}

@end

@implementation MPSImageTent
@end

@implementation MPSImageAreaMax {
    NSUInteger _kernelWidth;
    NSUInteger _kernelHeight;
    id<MTLComputePipelineState> _pipeline;
}

@synthesize kernelWidth = _kernelWidth;
@synthesize kernelHeight = _kernelHeight;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                   kernelWidth:(NSUInteger)kernelWidth
                  kernelHeight:(NSUInteger)kernelHeight {
    if (!isWindowSize(kernelWidth) || !isWindowSize(kernelHeight)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"The width and height of an area maximum have to be odd"];
    }
    if ((self = [super initWithDevice:device])) {
        _kernelWidth = kernelWidth;
        _kernelHeight = kernelHeight;
        // The documentation says the edge mode of this filter is always clamp.
        self.edgeMode = MPSImageEdgeModeClamp;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:kernelWidth:kernelHeight:"];
    return nil;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        self.edgeMode = MPSImageEdgeModeClamp;
        _kernelWidth = [coder decodeInt64ForKey:@"kernelWidth"];
        _kernelHeight = [coder decodeInt64ForKey:@"kernelHeight"];
        if (!isWindowSize(_kernelWidth) || !isWindowSize(_kernelHeight)) {
            [self release];
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS window size in archive"];
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_kernelWidth forKey:@"kernelWidth"];
    [coder encodeInt64:_kernelHeight forKey:@"kernelHeight"];
}

- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)size {
    return MPSFilterWindowSourceRegion(self, size, _kernelWidth, _kernelHeight);
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device kernelWidth:_kernelWidth
                                                kernelHeight:_kernelHeight];
}

- (void)dealloc {
    [_pipeline release];
    [super dealloc];
}

- (void)setEdgeMode:(MPSImageEdgeMode)edgeMode {
    [super setEdgeMode:MPSImageEdgeModeClamp];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)sourceTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    MPSWindowKind kind = [self isKindOfClass:[MPSImageAreaMin class]] ? MPSWindowMin : MPSWindowMax;
    encodeWindow(self, &_pipeline, kind, _kernelWidth, _kernelHeight, commandBuffer,
                 sourceTexture, destinationTexture);
}

@end

#else

@implementation MPSImageBox
MTL_UNSUPPORTED_CLASS
@dynamic kernelWidth, kernelHeight;
@end

@implementation MPSImageTent
@end

@implementation MPSImageAreaMax
MTL_UNSUPPORTED_CLASS
@dynamic kernelWidth, kernelHeight;
@end

#endif
