// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageFilterInternal.h"
#import "MPSTemporaryResources.h"
#import <Metal/stubs.h>
#include <math.h>

#if __OBJC2__
static NSString *const edShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-edlines.metal.inc"
;

typedef struct {
    uint32_t width, height, x, y;
    uint32_t detail, minimum, capacity, endpointWord;
    float gradientThreshold, lineError, mergeDistance;
} MPSLinePass;

static void encodeLines(id<MTLCommandBuffer> commandBuffer, id<MTLTexture> gradient,
                        id<MTLBuffer> work, id<MTLBuffer> endpoints, const MPSLinePass *pass) {
    id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(commandBuffer.device, edShader, @"mpsEDLines") autorelease];
    MTLSize one = MTLSizeMake(1, 1, 1);
    id<MTLBuffer> indirect = MPSPreparePredicateDispatch(commandBuffer, one, one);
    MPSImageKeepAlive(commandBuffer, @[pipeline, gradient, work, endpoints]);
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't encode the MPS EDLines trace"];
    }
    [encoder setComputePipelineState:pipeline];
    [encoder setTexture:gradient atIndex:0];
    [encoder setBytes:pass length:sizeof(*pass) atIndex:0];
    [encoder setBuffer:work offset:0 atIndex:1];
    [encoder setBuffer:endpoints offset:0 atIndex:2];
    MPSDispatchThreads(encoder, one, one, indirect);
    [encoder endEncoding];
}

@implementation MPSImageEDLines

- (instancetype)initWithDevice:(id<MTLDevice>)device gaussianSigma:(float)gaussianSigma
                  minLineLength:(unsigned short)minLineLength maxLines:(NSUInteger)maxLines
                    detailRatio:(unsigned short)detailRatio gradientThreshold:(float)gradientThreshold
              lineErrorThreshold:(float)lineErrorThreshold mergeLocalityThreshold:(float)mergeLocalityThreshold {
    if (!(gaussianSigma >= 0.0f) || !isfinite(gaussianSigma)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"Invalid EDLines Gaussian sigma"];
    }
    if ((self = [super initWithDevice:device])) {
        _clipRectSource = MPSRectNoClip;
        _gaussianSigma = gaussianSigma;
        _minLineLength = minLineLength;
        _maxLines = maxLines;
        _detailRatio = detailRatio;
        _gradientThreshold = gradientThreshold;
        _lineErrorThreshold = lineErrorThreshold;
        _mergeLocalityThreshold = mergeLocalityThreshold;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device gaussianSigma:2.0f minLineLength:32 maxLines:256 detailRatio:32
               gradientThreshold:0.2f lineErrorThreshold:0.05f mergeLocalityThreshold:0.0025f];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _clipRectSource = MPSFilterDecodeRegion(coder, @"clipRectSource");
        _gaussianSigma = [coder decodeFloatForKey:@"gaussianSigma"];
        _minLineLength = [coder decodeIntForKey:@"minLineLength"];
        _maxLines = [coder decodeInt64ForKey:@"maxLines"];
        _detailRatio = [coder decodeIntForKey:@"detailRatio"];
        _gradientThreshold = [coder decodeFloatForKey:@"gradientThreshold"];
        _lineErrorThreshold = [coder decodeFloatForKey:@"lineErrorThreshold"];
        _mergeLocalityThreshold = [coder decodeFloatForKey:@"mergeLocalityThreshold"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    MPSFilterEncodeRegion(coder, _clipRectSource, @"clipRectSource");
    [coder encodeFloat:_gaussianSigma forKey:@"gaussianSigma"];
    [coder encodeInt:_minLineLength forKey:@"minLineLength"];
    [coder encodeInt64:_maxLines forKey:@"maxLines"];
    [coder encodeInt:_detailRatio forKey:@"detailRatio"];
    [coder encodeFloat:_gradientThreshold forKey:@"gradientThreshold"];
    [coder encodeFloat:_lineErrorThreshold forKey:@"lineErrorThreshold"];
    [coder encodeFloat:_mergeLocalityThreshold forKey:@"mergeLocalityThreshold"];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageEDLines *copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device
                      gaussianSigma:_gaussianSigma minLineLength:_minLineLength maxLines:_maxLines
                        detailRatio:_detailRatio gradientThreshold:_gradientThreshold lineErrorThreshold:_lineErrorThreshold
             mergeLocalityThreshold:_mergeLocalityThreshold];
    copy.clipRectSource = _clipRectSource;
    copy.options = self.options;
    copy.label = self.label;
    return copy;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination endpointBuffer:(id<MTLBuffer>)endpointBuffer
                endpointOffset:(NSUInteger)endpointOffset {
    const id<MTLTexture> textures[] = {source, destination};
    MPSImageCheckTextures(self, commandBuffer, textures, 1, destination ? 2 : 1);
    if (!isfinite(_gaussianSigma) || _gaussianSigma < 0.0f || !_detailRatio ||
        !isfinite(_gradientThreshold) || _gradientThreshold < 0.0f ||
        !isfinite(_lineErrorThreshold) || _lineErrorThreshold < 0.0f ||
        !isfinite(_mergeLocalityThreshold) || _mergeLocalityThreshold < 0.0f ||
        source.width > UINT16_MAX + 1u || source.height > UINT16_MAX + 1u) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS EDLines image or tracing parameters"];
    }
    if (destination && (destination.width != source.width || destination.height != source.height)) {
        [NSException raise:NSInvalidArgumentException format:@"The EDLines edge map must match the source dimensions"];
    }
    NSUInteger length = MPSCheckedAdd(sizeof(uint32_t), MPSCheckedMultiply(_maxLines, 4 * sizeof(uint16_t)));
    NSUInteger endpointEnd = MPSCheckedAdd(endpointOffset, length);
    if (endpointBuffer.device != self.device || endpointOffset % 32 || endpointEnd > endpointBuffer.length ||
        endpointEnd / sizeof(uint32_t) > UINT32_MAX) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS EDLines endpoint buffer or offset"];
    }
    MTLRegion clip = MTLRegionMake2D(0, 0, 0, 0);
    BOOL hasPixels = MPSImageClip(_clipRectSource, source, &clip);
    NSUInteger pixels = MPSCheckedMultiply(clip.size.width, clip.size.height);
    if (pixels > INT32_MAX / 3) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS EDLines trace exceeds 32-bit indexing"];
    }
    // QUIRK: the count comes first, then each segment's end points as UInt16 x,y pairs. The documentation is ambiguous
    // about the placement; observed on macOS 27.3, arm64 (tier 2). Test: mps_filters.
    // GUESS: the documentation is silent on ordering. Keep the first validated segments in tracing order.
    MPSLinePass pass = {
        .width = (uint32_t)clip.size.width, .height = (uint32_t)clip.size.height,
        .x = (uint32_t)clip.origin.x, .y = (uint32_t)clip.origin.y,
        .detail = _detailRatio, .minimum = _minLineLength, .capacity = (uint32_t)_maxLines,
        .endpointWord = (uint32_t)(endpointOffset / sizeof(uint32_t)), .gradientThreshold = _gradientThreshold,
        .lineError = _lineErrorThreshold,
        .mergeDistance = _mergeLocalityThreshold * hypotf((float)source.width, (float)source.height),
    };
    id<MTLBuffer> work = MPSFilterBuffer(commandBuffer, NULL, MAX(1, 4 * pixels) * sizeof(uint32_t));
    id<MTLTexture> gradient = source;
    if (hasPixels) {
        NSUInteger width = clip.size.width, height = clip.size.height;
        gradient = [MPSImageNewIntermediate(self.device, width, height) autorelease];
        id<MTLTexture> filtered = source;
        MTLOrigin origin = clip.origin;
        if (_gaussianSigma > 0.0f) {
            filtered = [MPSImageNewIntermediate(self.device, width, height) autorelease];
            MPSImageGaussianBlur *blur = [[[MPSImageGaussianBlur alloc] initWithDevice:self.device sigma:_gaussianSigma] autorelease];
            blur.edgeMode = MPSImageEdgeModeClamp;
            blur.offset = (MPSOffset){(NSInteger)origin.x, (NSInteger)origin.y, 0};
            MPSImageKeepAlive(commandBuffer, @[filtered]);
            [blur encodeToCommandBuffer:commandBuffer sourceTexture:source destinationTexture:filtered];
            origin = MTLOriginMake(0, 0, 0);
        }
        MPSImageKeepAlive(commandBuffer, @[gradient]);
        MPSFilterEncodeLineGradient(commandBuffer, filtered, gradient, origin);
        MPSFilterDispatch(commandBuffer, edShader, @"mpsEDAnchors", &gradient, 1, &pass, sizeof(pass),
                          work, width, height);
    }
    encodeLines(commandBuffer, gradient, work, endpointBuffer, &pass);
    if (destination) {
        MPSImageKeepAlive(commandBuffer, @[destination]);
        MPSFilterDispatch(commandBuffer, edShader, @"mpsEDEdgeMap", &destination, 1, &pass, sizeof(pass),
                          work, destination.width, destination.height);
    }
}
@end
#else
@implementation MPSImageEDLines
MTL_UNSUPPORTED_CLASS
@dynamic clipRectSource, gaussianSigma, minLineLength, maxLines, detailRatio;
@dynamic gradientThreshold, lineErrorThreshold, mergeLocalityThreshold;
@end
#endif
