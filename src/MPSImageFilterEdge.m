// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageFilterInternal.h"
#import "MPSTemporaryResources.h"
#import <Metal/stubs.h>
#include <math.h>
#include <string.h>

#if __OBJC2__
static NSString *const edgeShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-edge.metal.inc"
;

static const float defaultColorTransform[3] = {0.299f, 0.587f, 0.114f};

typedef struct {
    MPSFilterRegion region;
    float red, green, blue;
    uint32_t gray;
    float low, high;
    uint32_t fast, imageWidth, imageHeight, channel, channels;
} MPSEdgePass;

static void encodeEdge(id<MTLCommandBuffer> commandBuffer, NSString *entry, const id<MTLTexture> *textures,
                       NSUInteger count, MPSEdgePass pass, id<MTLBuffer> labels) {
    MPSFilterDispatch(commandBuffer, edgeShader, entry, textures, count, &pass, sizeof(pass),
                      labels, pass.region.width, pass.region.height);
}

void MPSFilterEncodeLineGradient(id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source,
                                 id<MTLTexture> gradient, MTLOrigin sourceOrigin) {
    MPSEdgePass pass = {
        .region = {.width = (uint32_t)gradient.width, .height = (uint32_t)gradient.height,
            .offsetX = (int32_t)sourceOrigin.x, .offsetY = (int32_t)sourceOrigin.y, .edgeMode = MPSImageEdgeModeClamp, .kind = 2},
        .red = defaultColorTransform[0], .green = defaultColorTransform[1], .blue = defaultColorTransform[2],
        .gray = MPSFilterChannels(source.pixelFormat) > 1, .imageWidth = (uint32_t)gradient.width,
        .imageHeight = (uint32_t)gradient.height, .channels = 1,
    };
    const id<MTLTexture> textures[] = {source, gradient};
    encodeEdge(commandBuffer, @"mpsSobel", textures, 2, pass, nil);
}

static void encodeColorTransform(NSCoder *coder, const float transform[3]) {
    [coder encodeFloat:transform[0] forKey:@"red"];
    [coder encodeFloat:transform[1] forKey:@"green"];
    [coder encodeFloat:transform[2] forKey:@"blue"];
}

static void decodeColorTransform(NSCoder *coder, float transform[3]) {
    transform[0] = [coder decodeFloatForKey:@"red"];
    transform[1] = [coder decodeFloatForKey:@"green"];
    transform[2] = [coder decodeFloatForKey:@"blue"];
}

@implementation MPSImageSobel {
    float _transform[3];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device linearGrayColorTransform:defaultColorTransform];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device linearGrayColorTransform:(const float *)transform {
    if ((self = [super initWithDevice:device])) {
        memcpy(_transform, transform ?: defaultColorTransform, sizeof(_transform));
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        decodeColorTransform(coder, _transform);
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    encodeColorTransform(coder, _transform);
}

- (const float *)colorTransform {
    return _transform;
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device linearGrayColorTransform:_transform];
}

- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)size {
    return MPSFilterWindowSourceRegion(self, size, 3, 3);
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    MPSEdgePass pass = {.red = _transform[0], .green = _transform[1], .blue = _transform[2]};
    if (!MPSFilterRegionForTextures(self, commandBuffer, source, destination, &pass.region)) {
        return;
    }
    pass.gray = MPSFilterChannels(source.pixelFormat) > 1 && MPSFilterChannels(destination.pixelFormat) == 1;
    const id<MTLTexture> textures[] = {source, destination};
    encodeEdge(commandBuffer, @"mpsSobel", textures, 2, pass, nil);
}
@end

@interface MPSImageGaussianBlur (MPSRadius)
- (void)mpsSetRadius:(float)radius;
@end

@implementation MPSImageCanny {
    float _transform[3];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device linearToGrayScaleTransform:defaultColorTransform sigma:sqrtf(2.0f)];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device linearToGrayScaleTransform:(const float *)transform sigma:(float)sigma {
    if (!(sigma >= 0.0f) || !isfinite(sigma)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS Canny Gaussian sigma"];
    }
    if ((self = [super initWithDevice:device])) {
        memcpy(_transform, transform ?: defaultColorTransform, sizeof(_transform));
        _sigma = sigma;
        _lowThreshold = 0.2f;
        _highThreshold = 0.4f;
        // QUIRK: the accurate mode is the default. Observed on macOS 27.3, arm64 (tier 2). Test: mps_filters.
        _useFastMode = NO;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        decodeColorTransform(coder, _transform);
        _sigma = [coder decodeFloatForKey:@"sigma"];
        if (!(_sigma >= 0.0f) || !isfinite(_sigma)) {
            [self release];
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS Canny sigma in archive"];
        }
        _lowThreshold = [coder decodeFloatForKey:@"lowThreshold"];
        _highThreshold = [coder decodeFloatForKey:@"highThreshold"];
        _useFastMode = [coder decodeBoolForKey:@"useFastMode"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    encodeColorTransform(coder, _transform);
    [coder encodeFloat:_sigma forKey:@"sigma"];
    [coder encodeFloat:_lowThreshold forKey:@"lowThreshold"];
    [coder encodeFloat:_highThreshold forKey:@"highThreshold"];
    [coder encodeBool:_useFastMode forKey:@"useFastMode"];
}

- (const float *)colorTransform {
    return _transform;
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageCanny *copy = [[[self class] allocWithZone:zone] initWithDevice:device
                                           linearToGrayScaleTransform:_transform sigma:_sigma];
    copy.lowThreshold = _lowThreshold;
    copy.highThreshold = _highThreshold;
    copy.useFastMode = _useFastMode;
    return copy;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    if (!(_lowThreshold >= 0.0f && _highThreshold >= _lowThreshold) || !isfinite(_highThreshold)) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS Canny hysteresis thresholds"];
    }
    MPSEdgePass output = {
        .low = _lowThreshold, .high = _highThreshold, .fast = _useFastMode,
        .imageWidth = (uint32_t)source.width, .imageHeight = (uint32_t)source.height,
    };
    if (!MPSFilterRegionForTextures(self, commandBuffer, source, destination, &output.region)) {
        return;
    }

    NSUInteger sourceChannels = MPSFilterChannels(source.pixelFormat);
    output.channels = (uint32_t)MIN(sourceChannels, MPSFilterChannels(destination.pixelFormat));
    BOOL convertToGray = sourceChannels > 1 && output.channels == 1;
    NSUInteger pixels = MPSCheckedMultiply(source.width, source.height);
    NSUInteger words = MPSCheckedMultiply(pixels, 2 * output.channels);
    if (words > UINT32_MAX) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS Canny edge queue exceeds 32-bit indexing"];
    }
    id<MTLBuffer> labels = MPSFilterBuffer(commandBuffer, NULL, MPSCheckedMultiply(words, sizeof(uint32_t)));
    id<MTLTexture> gradient = [MPSImageNewIntermediate(self.device, source.width, source.height) autorelease];
    MPSImageKeepAlive(commandBuffer, @[gradient]);
    MPSEdgePass pass = output;
    pass.region = (MPSFilterRegion){.width = output.imageWidth, .height = output.imageHeight,
                                   .edgeMode = output.region.edgeMode, .kind = 1};
    pass.red = _transform[0];
    pass.green = _transform[1];
    pass.blue = _transform[2];
    pass.gray = convertToGray;

    id<MTLTexture> filtered = source;
    if (_sigma > 0.0f) {
        MPSImageGaussianBlur *blur = [[[MPSImageGaussianBlur alloc] initWithDevice:self.device sigma:_sigma] autorelease];
        // QUIRK: the blur reads zero outside the image whatever the edge mode, and its window reaches floor(3 sigma)
        // pixels. Undocumented; observed on macOS 27.3, arm64 (tier 2). Test: mps_filters.
        blur.edgeMode = MPSImageEdgeModeZero;
        [blur mpsSetRadius:MAX(1, floorf(3.0f * _sigma))];
        filtered = [MPSImageNewIntermediate(self.device, source.width, source.height) autorelease];
        MPSImageKeepAlive(commandBuffer, @[filtered]);
        [blur encodeToCommandBuffer:commandBuffer sourceTexture:source destinationTexture:filtered];
    }

    const id<MTLTexture> gradientTextures[] = {filtered, gradient};
    // GUESS: the documentation is silent on fast-mode rounding and reach.
    for (uint32_t channel = 0; channel < output.channels; channel++) {
        pass.channel = channel;
        encodeEdge(commandBuffer, @"mpsSobel", gradientTextures, 2, pass, nil);
        encodeEdge(commandBuffer, @"mpsCannySuppress", &gradient, 1, pass, labels);
    }
    if (!_useFastMode) {
        pass.region.width = output.channels;
        pass.region.height = 1;
        encodeEdge(commandBuffer, @"mpsCannyTrace", NULL, 0, pass, labels);
    }
    encodeEdge(commandBuffer, @"mpsCannyOutput", &destination, 1, output, labels);
}
@end

#else
@implementation MPSImageSobel
@dynamic colorTransform;
@end
@implementation MPSImageCanny
@dynamic colorTransform, sigma, lowThreshold, highThreshold, useFastMode;
@end
#endif
