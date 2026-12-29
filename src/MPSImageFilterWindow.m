// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageFilterInternal.h"
#import <Metal/stubs.h>

#if __OBJC2__
typedef NS_ENUM(uint32_t, MPSFilterWindowKind) {
    MPSFilterConvolution,
    MPSFilterDilation,
    MPSFilterErosion,
    MPSFilterMedian,
};

static NSString *const windowShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-window.metal.inc"
;

static void encodeWindow(MPSUnaryImageKernel *kernel, id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source,
                         id<MTLTexture> destination, MPSFilterWindowKind kind, NSUInteger width,
                         NSUInteger height, const float *weights, float bias) {
    struct {
        MPSFilterRegion region;
        uint32_t width, height;
        float bias;
    } pass;
    if (!MPSFilterRegionForTextures(kernel, commandBuffer, source, destination, &pass.region)) {
        return;
    }
    if (kind == MPSFilterMedian && !MPSFilterIsEightBitColor(source.pixelFormat)) {
        [NSException raise:NSInvalidArgumentException format:@"MPSImageMedian requires at most eight bits per source channel"];
    }
    pass.region.kind = kind;
    pass.width = (uint32_t)width;
    pass.height = (uint32_t)height;
    pass.bias = bias;
    const id<MTLTexture> textures[] = {source, destination};
    id<MTLBuffer> buffer = weights ? MPSFilterBuffer(commandBuffer, weights, width * height * sizeof(float)) : nil;
    MPSFilterDispatch(commandBuffer, windowShader, kind == MPSFilterMedian ? @"mpsFilterMedian" : @"mpsFilterWindow",
                      textures, 2, &pass, sizeof(pass), buffer, pass.region.width, pass.region.height);
}

@implementation MPSImageConvolution {
    NSData *_weights;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)width
                  kernelHeight:(NSUInteger)height weights:(const float *)weights {
    if ((self = [super initWithDevice:device])) {
        @try {
            _weights = [MPSFilterWeights(width, height, weights) retain];
            _kernelWidth = width;
            _kernelHeight = height;
        } @catch (id exception) {
            [self release];
            @throw;
        }
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    // GUESS: the documentation is silent on device-only initialization; use the identity.
    const float weight = 1.0f;
    return [self initWithDevice:device kernelWidth:1 kernelHeight:1 weights:&weight];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        @try {
            _kernelWidth = [coder decodeInt64ForKey:@"kernelWidth"];
            _kernelHeight = [coder decodeInt64ForKey:@"kernelHeight"];
            _weights = [MPSFilterDecodeWeights(coder, _kernelWidth, _kernelHeight, YES) retain];
            _bias = [coder decodeFloatForKey:@"bias"];
        } @catch (id exception) {
            [self release];
            @throw;
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_kernelWidth forKey:@"kernelWidth"];
    [coder encodeInt64:_kernelHeight forKey:@"kernelHeight"];
    [coder encodeObject:_weights forKey:@"weights"];
    [coder encodeFloat:_bias forKey:@"bias"];
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageConvolution *copy = [[[self class] allocWithZone:zone] initWithDevice:device kernelWidth:_kernelWidth
                                                     kernelHeight:_kernelHeight weights:_weights.bytes];
    copy.bias = _bias;
    return copy;
}

- (void)dealloc {
    [_weights release];
    [super dealloc];
}

- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)size {
    return MPSFilterWindowSourceRegion(self, size, _kernelWidth, _kernelHeight);
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    encodeWindow(self, commandBuffer, source, destination, MPSFilterConvolution,
                 _kernelWidth, _kernelHeight, _weights.bytes, _bias);
}
@end

@implementation MPSImageLaplacian

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _bias = [coder decodeFloatForKey:@"bias"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeFloat:_bias forKey:@"bias"];
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageLaplacian *copy = [super newKernelWithZone:zone device:device];
    copy.bias = _bias;
    return copy;
}

- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)size {
    return MPSFilterWindowSourceRegion(self, size, 3, 3);
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    const float weights[] = {0, 1, 0, 1, -4, 1, 0, 1, 0};
    encodeWindow(self, commandBuffer, source, destination, MPSFilterConvolution, 3, 3, weights, _bias);
}
@end

@implementation MPSImageDilate {
    NSData *_weights;
}

- (void)setEdgeMode:(MPSImageEdgeMode)edgeMode {
    [super setEdgeMode:MPSImageEdgeModeClamp];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)width kernelHeight:(NSUInteger)height
                        values:(const float *)values {
    if ((self = [super initWithDevice:device])) {
        self.edgeMode = MPSImageEdgeModeClamp;
        @try {
            _weights = [MPSFilterWeights(width, height, values) retain];
            _kernelWidth = width;
            _kernelHeight = height;
        } @catch (id exception) {
            [self release];
            @throw;
        }
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:kernelWidth:kernelHeight:values:"];
    return nil;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        self.edgeMode = MPSImageEdgeModeClamp;
        @try {
            _kernelWidth = [coder decodeInt64ForKey:@"kernelWidth"];
            _kernelHeight = [coder decodeInt64ForKey:@"kernelHeight"];
            _weights = [MPSFilterDecodeWeights(coder, _kernelWidth, _kernelHeight, YES) retain];
        } @catch (id exception) {
            [self release];
            @throw;
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_kernelWidth forKey:@"kernelWidth"];
    [coder encodeInt64:_kernelHeight forKey:@"kernelHeight"];
    [coder encodeObject:_weights forKey:@"weights"];
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device kernelWidth:_kernelWidth kernelHeight:_kernelHeight
                                                   values:_weights.bytes];
}

- (void)dealloc {
    [_weights release];
    [super dealloc];
}

- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)size {
    return MPSFilterWindowSourceRegion(self, size, _kernelWidth, _kernelHeight);
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    MPSFilterWindowKind kind = [self isKindOfClass:[MPSImageErode class]] ? MPSFilterErosion : MPSFilterDilation;
    encodeWindow(self, commandBuffer, source, destination, kind, _kernelWidth, _kernelHeight, _weights.bytes, 0);
}
@end

@implementation MPSImageMedian

// QUIRK: the median takes odd diameters from 3 to 127. Evidence: black box on macOS 27.3,
// arm64 (tier 2). Test: guest/mps_measured.m.
+ (NSUInteger)minKernelDiameter {
    return 3;
}

+ (NSUInteger)maxKernelDiameter {
    return 127;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelDiameter:(NSUInteger)diameter {
    if (!(diameter & 1) || diameter < [[self class] minKernelDiameter] || diameter > [[self class] maxKernelDiameter]) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS median filter diameter"];
    }
    if ((self = [super initWithDevice:device])) {
        _kernelDiameter = diameter;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:kernelDiameter:"];
    return nil;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _kernelDiameter = [coder decodeInt64ForKey:@"kernelDiameter"];
        if (!(_kernelDiameter & 1) || _kernelDiameter < [[self class] minKernelDiameter] ||
            _kernelDiameter > [[self class] maxKernelDiameter]) {
            [self release];
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS median filter diameter in archive"];
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_kernelDiameter forKey:@"kernelDiameter"];
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device kernelDiameter:_kernelDiameter];
}

- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)size {
    return MPSFilterWindowSourceRegion(self, size, _kernelDiameter, _kernelDiameter);
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    encodeWindow(self, commandBuffer, source, destination, MPSFilterMedian, _kernelDiameter, _kernelDiameter, NULL, 0);
}
@end

#else
@implementation MPSImageConvolution
MTL_UNSUPPORTED_CLASS
@dynamic kernelWidth, kernelHeight, bias;
@end

@implementation MPSImageLaplacian
@dynamic bias;
@end

@implementation MPSImageDilate
MTL_UNSUPPORTED_CLASS
@dynamic kernelWidth, kernelHeight;
@end

@implementation MPSImageMedian
MTL_UNSUPPORTED_CLASS
@dynamic kernelDiameter;
+ (NSUInteger)minKernelDiameter { return 3; }
+ (NSUInteger)maxKernelDiameter { return 127; }
@end
#endif

@implementation MPSImageErode
@end

@implementation MPSImageAreaMin
@end
