// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#import "MPSImageInternal.h"
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#if __OBJC2__

typedef struct {
    float bgR, bgG, bgB;
    int32_t offsetX, offsetY;
    uint32_t width, height;
    uint32_t originX, originY;
    uint32_t srcAlpha, destAlpha;
    uint32_t edgeMode;
} MPSConversionParams;

static NSString *const conversionShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-conversion.metal.inc"
;

__attribute__((visibility("hidden")))
static BOOL MPSImageConversionIsValidAlphaType(MPSAlphaType alphaType) {
    return alphaType == MPSAlphaTypeNonPremultiplied ||
           alphaType == MPSAlphaTypeAlphaIsOne ||
           alphaType == MPSAlphaTypePremultiplied;
}

// Color-space conversion with opaque CGColorConversionInfo is unsupported.
@implementation MPSImageConversion {
    CGFloat *_backgroundColor;
    NSUInteger _backgroundColorCount;
    id<MTLComputePipelineState> _pipeline;
}

@synthesize sourceAlpha = _sourceAlpha;
@synthesize destinationAlpha = _destinationAlpha;

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device
                       srcAlpha:MPSAlphaTypeAlphaIsOne
                      destAlpha:MPSAlphaTypeAlphaIsOne
                backgroundColor:NULL
                 conversionInfo:NULL];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
                      srcAlpha:(MPSAlphaType)srcAlpha
                     destAlpha:(MPSAlphaType)destAlpha
               backgroundColor:(CGFloat *)backgroundColor
                conversionInfo:(CGColorConversionInfoRef)conversionInfo {
    if (!MPSImageConversionIsValidAlphaType(srcAlpha) ||
        !MPSImageConversionIsValidAlphaType(destAlpha)) {
        [self release];
        [NSException raise:NSInvalidArgumentException
                    format:@"Invalid MPSAlphaType (%lu -> %lu)",
                           (unsigned long)srcAlpha, (unsigned long)destAlpha];
        return nil;
    }
    if (conversionInfo) {
        [self release];
        [NSException raise:NSGenericException format:@"MPSImageConversion cannot use opaque CGColorConversionInfo"];
    }
    if (!device || !MPSSupportsMTLDevice(device)) {
        [self release];
        return nil;
    }
    if ((self = [super initWithDevice:device])) {
        _sourceAlpha = srcAlpha;
        _destinationAlpha = destAlpha;
        if (backgroundColor != NULL && destAlpha == MPSAlphaTypeAlphaIsOne && srcAlpha != MPSAlphaTypeAlphaIsOne) {
            const NSUInteger componentCount = 3;
            _backgroundColor = malloc(componentCount * sizeof(CGFloat));
            if (!_backgroundColor) {
                [self release];
                return nil;
            }
            memcpy(_backgroundColor, backgroundColor, componentCount * sizeof(CGFloat));
            _backgroundColorCount = componentCount;
        }
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _sourceAlpha = [coder decodeIntegerForKey:@"sourceAlpha"];
        _destinationAlpha = [coder decodeIntegerForKey:@"destinationAlpha"];
        if (!MPSImageConversionIsValidAlphaType(_sourceAlpha) || !MPSImageConversionIsValidAlphaType(_destinationAlpha)) {
            [self release];
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS image conversion alpha types in archive"];
        }
        if ([coder decodeBoolForKey:@"hasBackgroundColor"]) {
            _backgroundColorCount = 3;
            _backgroundColor = malloc(_backgroundColorCount * sizeof(CGFloat));
            if (!_backgroundColor) {
                [self release];
                [NSException raise:NSMallocException format:@"Couldn't restore the MPS image conversion background color"];
            }
            _backgroundColor[0] = [coder decodeDoubleForKey:@"backgroundRed"];
            _backgroundColor[1] = [coder decodeDoubleForKey:@"backgroundGreen"];
            _backgroundColor[2] = [coder decodeDoubleForKey:@"backgroundBlue"];
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInteger:_sourceAlpha forKey:@"sourceAlpha"];
    [coder encodeInteger:_destinationAlpha forKey:@"destinationAlpha"];
    [coder encodeBool:_backgroundColor != NULL forKey:@"hasBackgroundColor"];
    if (_backgroundColor) {
        [coder encodeDouble:_backgroundColor[0] forKey:@"backgroundRed"];
        [coder encodeDouble:_backgroundColor[1] forKey:@"backgroundGreen"];
        [coder encodeDouble:_backgroundColor[2] forKey:@"backgroundBlue"];
    }
}

- (void)dealloc {
    free(_backgroundColor);
    _backgroundColor = NULL;
    _backgroundColorCount = 0;
    [_pipeline release];
    _pipeline = nil;
    [super dealloc];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageConversion *copy = [[[self class] allocWithZone:zone]
        initWithDevice:device ?: self.device
              srcAlpha:_sourceAlpha
             destAlpha:_destinationAlpha
       backgroundColor:_backgroundColor
        conversionInfo:NULL];
    if (copy) {
        copy.clipRect = self.clipRect;
        copy.offset = self.offset;
        copy.edgeMode = self.edgeMode;
        copy.label = self.label;
        copy.options = self.options;
    }
    return copy;
}

- (id)copyWithZone:(NSZone *)zone {
    return [self copyWithZone:zone device:self.device];
}

- (id<MTLComputePipelineState>)conversionPipeline {
    @synchronized (self) {
        if (!_pipeline) {
            _pipeline = MPSImageNewPipeline(self.device, conversionShader, @"convertImage");
        }
        return _pipeline;
    }
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)sourceTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    if (!self.device || !commandBuffer || !sourceTexture || !destinationTexture ||
        commandBuffer.device != self.device ||
        sourceTexture.device != self.device ||
        destinationTexture.device != self.device ||
        sourceTexture == destinationTexture ||
        sourceTexture.textureType != MTLTextureType2D ||
        destinationTexture.textureType != MTLTextureType2D) {
        [NSException raise:NSInvalidArgumentException
                    format:@"MPS image conversion requires distinct 2D textures and a command buffer on the kernel device"];
    }
    const MTLRegion clip = self.clipRect;
    if (clip.origin.x >= destinationTexture.width || clip.origin.y >= destinationTexture.height ||
        clip.origin.z != 0 || !clip.size.depth) {
        return;
    }
    const NSUInteger width = MIN(clip.size.width, destinationTexture.width - clip.origin.x);
    const NSUInteger height = MIN(clip.size.height, destinationTexture.height - clip.origin.y);
    if (!width || !height) {
        return;
    }
    if (width > (NSUInteger)INT32_MAX || height > (NSUInteger)INT32_MAX ||
        sourceTexture.width > (NSUInteger)INT32_MAX || sourceTexture.height > (NSUInteger)INT32_MAX ||
        clip.origin.x > (NSUInteger)UINT32_MAX - width || clip.origin.y > (NSUInteger)UINT32_MAX - height) {
        [NSException raise:NSInvalidArgumentException
                    format:@"MPS image conversion texture or clip dimensions exceed 32-bit bounds"];
    }

    const MPSOffset offset = self.offset;
    MPSConversionParams params = {
        .bgR = (_backgroundColor && _backgroundColorCount > 0) ? (float)_backgroundColor[0] : 0.0f,
        .bgG = (_backgroundColor && _backgroundColorCount > 1) ? (float)_backgroundColor[1] : 0.0f,
        .bgB = (_backgroundColor && _backgroundColorCount > 2) ? (float)_backgroundColor[2] : 0.0f,
        .offsetX = MPSImageShaderOffset(offset.x),
        .offsetY = MPSImageShaderOffset(offset.y),
        .width = (uint32_t)width,
        .height = (uint32_t)height,
        .originX = (uint32_t)clip.origin.x,
        .originY = (uint32_t)clip.origin.y,
        .srcAlpha = (uint32_t)_sourceAlpha,
        .destAlpha = (uint32_t)_destinationAlpha,
        .edgeMode = (uint32_t)self.edgeMode,
    };

    id<MTLComputePipelineState> pipeline = [self conversionPipeline];
    id<MTLTexture> textures[] = {sourceTexture, destinationTexture};
    MPSImageDispatch(commandBuffer, pipeline, textures, 2, &params, sizeof(params), nil, width, height);
}

@end

#else

@implementation MPSImageConversion
MTL_UNSUPPORTED_CLASS
@dynamic sourceAlpha;
@dynamic destinationAlpha;
@end

#endif
