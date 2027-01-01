// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#import "MPSImageFilterInternal.h"
#import <CoreGraphics/CGColorConversionInfoPrivate.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#if __OBJC2__

#define MPS_CONVERSION_TABLE_SIZE 33u

typedef struct {
    float bgR, bgG, bgB;
    int32_t offsetX, offsetY;
    uint32_t width, height;
    uint32_t originX, originY;
    uint32_t srcAlpha, destAlpha;
    uint32_t edgeMode;
} MPSConversionParams;

// Shared with filter-profile-conversion.metal.inc.
enum {
    MPSConversionNoTextureCurve,
    MPSConversionLinearTexture,
    MPSConversionUndoTextureCurve,
    MPSConversionSRGBDestination
};

typedef struct {
    MPSConversionParams region;
    uint32_t count, srcGray, dstGray, srcEncoding, dstEncoding;
} MPSProfileConversionParams;

static NSString *const conversionShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-conversion.metal.inc"
;

static NSString *const profileConversionShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-conversion.metal.inc"
#include "mps/filter-profile-conversion.metal.inc"
;

static BOOL MPSImageConversionIsValidAlphaType(MPSAlphaType alphaType) {
    return alphaType == MPSAlphaTypeNonPremultiplied ||
           alphaType == MPSAlphaTypeAlphaIsOne ||
           alphaType == MPSAlphaTypePremultiplied;
}

static BOOL isSRGBFormat(MTLPixelFormat format) {
    return format == MTLPixelFormatR8Unorm_sRGB || format == MTLPixelFormatRG8Unorm_sRGB ||
           format == MTLPixelFormatRGBA8Unorm_sRGB || format == MTLPixelFormatBGRA8Unorm_sRGB;
}

static NSData *newConversionTable(CGColorConversionInfoRef info, const CGColorConversionLayout *layout) {
    const size_t size = MPS_CONVERSION_TABLE_SIZE;
    const size_t plane = size * size;
    NSMutableData *table = [[NSMutableData alloc] initWithLength:plane * size * 4 * sizeof(float)];
    if (!table)
        return nil;
    float *entries = [table mutableBytes];
    float in[MPS_CONVERSION_TABLE_SIZE * MPS_CONVERSION_TABLE_SIZE * 3];
    float out[MPS_CONVERSION_TABLE_SIZE * MPS_CONVERSION_TABLE_SIZE * 3];
    for (size_t z = 0; z < size; z++) {
        for (size_t i = 0; i < plane; i++) {
            size_t index = i * layout->sourceComponents;
            in[index] = (float)(i % size) / (size - 1);
            if (layout->sourceComponents == 3) {
                in[index + 1] = (float)(i / size) / (size - 1);
                in[index + 2] = (float)z / (size - 1);
            }
        }
        if (!_CGColorConversionInfoConvertColors(info, plane, in, out, NULL, NULL, 0)) {
            [table release];
            return nil;
        }
        for (size_t i = 0; i < plane; i++, entries += 4) {
            memcpy(entries, out + i * layout->destinationComponents, layout->destinationComponents * sizeof(float));
        }
    }
    return table;
}

@implementation MPSImageConversion {
    CGFloat _backgroundColor[3];
    NSUInteger _backgroundColorCount;
    CGColorConversionInfoRef _conversionInfo;
    NSData *_transform;
    uint32_t _stageCount;
    BOOL _sourceGray, _destinationGray;
    id<MTLComputePipelineState> _pipeline;
    id<MTLBuffer> _transformBuffer;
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
    if (!device || !MPSSupportsMTLDevice(device)) {
        [self release];
        return nil;
    }
    if ((self = [super initWithDevice:device])) {
        _sourceAlpha = srcAlpha;
        _destinationAlpha = destAlpha;
        if (conversionInfo && ![self prepareConversion:conversionInfo]) {
            [self release];
            return nil;
        }
        if (backgroundColor != NULL && destAlpha == MPSAlphaTypeAlphaIsOne && srcAlpha != MPSAlphaTypeAlphaIsOne) {
            // GUESS: the background components are encoded in the destination color space.
            _backgroundColorCount = _destinationGray ? 1 : 3;
            memcpy(_backgroundColor, backgroundColor, _backgroundColorCount * sizeof(CGFloat));
        }
    }
    return self;
}

- (BOOL)prepareConversion:(CGColorConversionInfoRef)info {
    CGColorConversionLayout layout;
    if (!_CGColorConversionInfoConvertColors(info, 0, NULL, NULL, &layout, NULL, 0) ||
        (layout.sourceComponents != 1 && layout.sourceComponents != 3) ||
        (layout.destinationComponents != 1 && layout.destinationComponents != 3))
        return NO;

    if (layout.matrixStages) {
        if (layout.matrixStages > UINT32_MAX || layout.matrixStages > NSUIntegerMax / sizeof(CGColorConversionStage))
            return NO;
        NSMutableData *transform = [[NSMutableData alloc] initWithLength:layout.matrixStages * sizeof(CGColorConversionStage)];
        if (!transform || !_CGColorConversionInfoConvertColors(info, 0, NULL, NULL, NULL,
                                                               [transform mutableBytes], layout.matrixStages)) {
            [transform release];
            return NO;
        }
        _transform = transform;
        _stageCount = (uint32_t)layout.matrixStages;
    } else {
        // A bounded table cannot stand in for an extended input domain.
        if (layout.sourceExtended)
            return NO;
        _transform = newConversionTable(info, &layout);
        if (!_transform)
            return NO;
    }
    _sourceGray = layout.sourceComponents == 1;
    _destinationGray = layout.destinationComponents == 1;
    _conversionInfo = (CGColorConversionInfoRef)CFRetain(info);
    return YES;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _sourceAlpha = [coder decodeIntegerForKey:@"sourceAlpha"];
        _destinationAlpha = [coder decodeIntegerForKey:@"destinationAlpha"];
        if (!MPSImageConversionIsValidAlphaType(_sourceAlpha) || !MPSImageConversionIsValidAlphaType(_destinationAlpha)) {
            [self release];
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS image conversion alpha types in archive"];
        }
        if ([coder containsValueForKey:@"colorTransform"]) {
            NSData *transform = [coder decodeObjectOfClass:[NSData class] forKey:@"colorTransform"];
            int64_t stages = [coder decodeInt64ForKey:@"colorTransformStages"];
            const size_t tableSize = MPS_CONVERSION_TABLE_SIZE;
            BOOL valid = stages >= 0 && stages <= UINT32_MAX && stages % 2 == 0;
            uint64_t length = stages == 0 ? tableSize * tableSize * tableSize * 4 * sizeof(float)
                                          : (uint64_t)stages * sizeof(CGColorConversionStage);
            if (!valid || length != [transform length]) {
                [self release];
                [coder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError userInfo:nil]];
                return nil;
            }
            _transform = [transform copy];
            _stageCount = (uint32_t)stages;
            _sourceGray = [coder decodeBoolForKey:@"colorTransformSourceGray"];
            _destinationGray = [coder decodeBoolForKey:@"colorTransformDestinationGray"];
        }
        if ([coder decodeBoolForKey:@"hasBackgroundColor"]) {
            _backgroundColorCount = _destinationGray ? 1 : 3;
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
    // The info is opaque and uncodable. Preserve its compiled transform with
    // the kernel so that decoding cannot change the matching or table samples.
    if (_transform) {
        [coder encodeObject:_transform forKey:@"colorTransform"];
        [coder encodeInt64:_stageCount forKey:@"colorTransformStages"];
        [coder encodeBool:_sourceGray forKey:@"colorTransformSourceGray"];
        [coder encodeBool:_destinationGray forKey:@"colorTransformDestinationGray"];
    }
    [coder encodeBool:_backgroundColorCount != 0 forKey:@"hasBackgroundColor"];
    if (_backgroundColorCount) {
        [coder encodeDouble:_backgroundColor[0] forKey:@"backgroundRed"];
        [coder encodeDouble:_backgroundColor[1] forKey:@"backgroundGreen"];
        [coder encodeDouble:_backgroundColor[2] forKey:@"backgroundBlue"];
    }
}

- (void)dealloc {
    if (_conversionInfo)
        CFRelease(_conversionInfo);
    [_transform release];
    [_transformBuffer release];
    [_pipeline release];
    [super dealloc];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageConversion *copy = [[[self class] allocWithZone:zone]
        initWithDevice:device ?: self.device
              srcAlpha:_sourceAlpha
             destAlpha:_destinationAlpha
       backgroundColor:NULL
        conversionInfo:NULL];
    if (copy) {
        memcpy(copy->_backgroundColor, _backgroundColor, sizeof(_backgroundColor));
        copy->_backgroundColorCount = _backgroundColorCount;
        if (_conversionInfo)
            copy->_conversionInfo = (CGColorConversionInfoRef)CFRetain(_conversionInfo);
        copy->_transform = [_transform retain];
        copy->_stageCount = _stageCount;
        copy->_sourceGray = _sourceGray;
        copy->_destinationGray = _destinationGray;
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
            if (_transform) {
                _pipeline = MPSImageNewPipeline(self.device, profileConversionShader,
                                               _stageCount ? @"convertImageMatrix" : @"convertImageTable");
            } else {
                _pipeline = MPSImageNewPipeline(self.device, conversionShader, @"convertImage");
            }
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
        .bgR = (_backgroundColorCount > 0) ? (float)_backgroundColor[0] : 0.0f,
        .bgG = (_backgroundColorCount > 1) ? (float)_backgroundColor[1] : 0.0f,
        .bgB = (_backgroundColorCount > 2) ? (float)_backgroundColor[2] : 0.0f,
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

    id<MTLTexture> textures[] = {sourceTexture, destinationTexture};
    if (!_transform) {
        MPSImageDispatch(commandBuffer, [self conversionPipeline], textures, 2, &params, sizeof(params), nil, width, height);
        return;
    }

    NSUInteger srcChannels = MPSFilterChannels(sourceTexture.pixelFormat);
    NSUInteger dstChannels = MPSFilterChannels(destinationTexture.pixelFormat);
    if ((!_sourceGray && srcChannels < 3) || (!_destinationGray && dstChannels < 3) ||
        sourceTexture.pixelFormat == MTLPixelFormatA8Unorm || destinationTexture.pixelFormat == MTLPixelFormatA8Unorm) {
        [NSException raise:NSInvalidArgumentException format:@"Texture channels do not match the color spaces"];
    }
    id<MTLComputePipelineState> pipeline = [self conversionPipeline];
    id<MTLBuffer> buffer;
    @synchronized (self) {
        if (!_transformBuffer) {
            _transformBuffer = [self.device newBufferWithBytes:[_transform bytes] length:[_transform length]
                                                       options:MTLResourceStorageModeShared];
        }
        buffer = _transformBuffer;
    }
    if (!buffer)
        [NSException raise:NSMallocException format:@"Couldn't allocate an MPS color transform buffer"];

    uint32_t srcEncoding = MPSConversionNoTextureCurve, dstEncoding = MPSConversionNoTextureCurve;
    const CGColorConversionStage *stages = [_transform bytes];
    // GUESS: sRGB storage supplies a matching endpoint curve. A different
    // encoded endpoint uses the stored codes, so undo the texture's curve.
    // Linear endpoints work on the values exposed by the texture unit.
    if (isSRGBFormat(sourceTexture.pixelFormat))
        srcEncoding = _stageCount && (stages[0].srgb || stages[0].curve[4] == 1)
            ? MPSConversionLinearTexture : MPSConversionUndoTextureCurve;
    if (isSRGBFormat(destinationTexture.pixelFormat)) {
        const CGColorConversionStage *last = _stageCount ? &stages[_stageCount - 1] : NULL;
        dstEncoding = last && last->srgb ? MPSConversionSRGBDestination :
            (last && last->curve[4] == 1 ? MPSConversionLinearTexture : MPSConversionUndoTextureCurve);
    }

    const MPSProfileConversionParams profile = {
        .region = params,
        .count = _stageCount ? _stageCount : MPS_CONVERSION_TABLE_SIZE,
        .srcGray = _sourceGray ? (uint32_t)srcChannels : 0,
        .dstGray = _destinationGray ? (uint32_t)dstChannels : 0,
        .srcEncoding = srcEncoding,
        .dstEncoding = dstEncoding,
    };
    MPSImageKeepAlive(commandBuffer, @[buffer]);
    MPSImageDispatch(commandBuffer, pipeline, textures, 2, &profile, sizeof(profile), buffer, width, height);
}

@end

#else

@implementation MPSImageConversion
MTL_UNSUPPORTED_CLASS
@dynamic sourceAlpha;
@dynamic destinationAlpha;
@end

#endif
