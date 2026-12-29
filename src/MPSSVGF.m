// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/stubs.h>
#import "MPSRayImageInternal.h"
#include <math.h>

#if __OBJC2__
static NSString *const SVGFShader = @
#include "mps/svgf.metal.inc"
;

#define SVGF_PROPERTIES(FLOAT, INTEGER) \
    FLOAT(depthWeight, 1.0f) \
    FLOAT(normalWeight, 128.0f) \
    FLOAT(luminanceWeight, 4.0f) \
    INTEGER(temporalWeighting, MPSTemporalWeightingAverage) \
    FLOAT(temporalReprojectionBlendFactor, 0.2f) \
    FLOAT(reprojectionThreshold, 0.01f) \
    INTEGER(minimumFramesForVarianceEstimation, 4) \
    INTEGER(varianceEstimationRadius, 3) \
    FLOAT(varianceEstimationSigma, 2.0f) \
    FLOAT(variancePrefilterSigma, 1.33f) \
    INTEGER(variancePrefilterRadius, 1) \
    FLOAT(bilateralFilterSigma, 1.2f) \
    INTEGER(bilateralFilterRadius, 2) \
    INTEGER(channelCount, 3) \
    INTEGER(channelCount2, 3)

@interface MPSSVGF (MPSReprojectionHistory)
- (void)mpsReproject:(id<MTLCommandBuffer>)commandBuffer
            textures:(const id<MTLTexture> *)textures
            channels:(NSUInteger)channels flags:(uint32_t)flags;
@end

static void RequireSet(BOOL valid, NSString *name) {
    if (!valid) {
        [NSException raise:NSInvalidArgumentException format:@"MPSSVGF requires a complete %@ texture set", name];
    }
}
#endif

@implementation MPSSVGF
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
#define DEFAULT(name, value) _##name = value;
        SVGF_PROPERTIES(DEFAULT, DEFAULT)
#undef DEFAULT
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
#define DECODE_FLOAT(name, value) _##name = [coder decodeFloatForKey:@#name];
#define DECODE_INTEGER(name, value) _##name = [coder decodeInt64ForKey:@#name];
        SVGF_PROPERTIES(DECODE_FLOAT, DECODE_INTEGER)
#undef DECODE_FLOAT
#undef DECODE_INTEGER
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    // Property names are keys in Darling's keyed format.
#define ENCODE_FLOAT(name, value) [coder encodeFloat:_##name forKey:@#name];
#define ENCODE_INTEGER(name, value) [coder encodeInt64:_##name forKey:@#name];
    SVGF_PROPERTIES(ENCODE_FLOAT, ENCODE_INTEGER)
#undef ENCODE_FLOAT
#undef ENCODE_INTEGER
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSSVGF *copy = [super copyWithZone:zone device:device];
#define COPY(name, value) copy.name = self.name;
    SVGF_PROPERTIES(COPY, COPY)
#undef COPY
    return copy;
}

- (MPSSVGFParameters)mpsParameters:(id<MTLTexture>)texture channels:(NSUInteger)channels
                             flags:(uint32_t)flags step:(NSUInteger)step {
    // GUESS: Reject invalid filter parameters before encoding.
    if (channels < 1 || channels > 3 || _temporalWeighting > MPSTemporalWeightingExponentialMovingAverage ||
        !(_depthWeight > 0 && _normalWeight >= 0 && _luminanceWeight >= 0 &&
          _reprojectionThreshold >= 0 && _temporalReprojectionBlendFactor >= 0 &&
          _temporalReprojectionBlendFactor <= 1 && _varianceEstimationSigma > 0 &&
          _variancePrefilterSigma > 0 && _bilateralFilterSigma > 0)) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPSSVGF filter parameters"];
    }
    NSUInteger radius = MAX(texture.width, texture.height);
    if (step > INT32_MAX || radius > INT32_MAX / 2) {
        [NSException raise:NSInvalidArgumentException format:@"MPSSVGF filter coordinates exceed shader limits"];
    }
    NSUInteger filter = MIN(_bilateralFilterRadius, radius / MAX(step, 1));
    return (MPSSVGFParameters){
        texture.width, texture.height, flags | (_temporalWeighting ? 2 : 0), channels,
        MIN(_minimumFramesForVarianceEstimation, UINT32_MAX),
        MIN(_varianceEstimationRadius, radius), MIN(_variancePrefilterRadius, radius), filter, step,
        _depthWeight, _normalWeight, _luminanceWeight, _temporalReprojectionBlendFactor,
        _reprojectionThreshold, _varianceEstimationSigma, _variancePrefilterSigma, _bilateralFilterSigma
    };
}

- (void)mpsReproject:(id<MTLCommandBuffer>)commandBuffer textures:(const id<MTLTexture> *)textures
            channels:(NSUInteger)channels flags:(uint32_t)flags {
    MPSSVGFParameters p = [self mpsParameters:textures[0] channels:channels flags:flags step:1];
    MPSRayCheckFloatTexture(textures[0], channels);
    MPSRayCheckFloatTexture(textures[1], channels);
    MPSRayCheckFloatTexture(textures[2], 2);
    MPSRayCheckFrameTexture(textures[3]);
    if (flags & 1) {
        MPSRayCheckFloatTexture(textures[4], 2);
        MPSRayCheckFloatTexture(textures[5], 4);
        MPSRayCheckFloatTexture(textures[6], 4);
    }
    MPSRayCheckFloatTexture(textures[7], channels);
    MPSRayCheckFloatTexture(textures[8], 2);
    MPSRayCheckFrameTexture(textures[9]);
    MPSRayImageDispatch(self, commandBuffer, SVGFShader, @"mpsSVGFReproject", textures, 7, 10, &p, sizeof(p));
}

- (void)encodeReprojectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                            sourceTexture:(id<MTLTexture>)source previousTexture:(id<MTLTexture>)previous
                       destinationTexture:(id<MTLTexture>)destination
          previousLuminanceMomentsTexture:(id<MTLTexture>)previousMoments
       destinationLuminanceMomentsTexture:(id<MTLTexture>)destinationMoments
                previousFrameCountTexture:(id<MTLTexture>)previousCount
             destinationFrameCountTexture:(id<MTLTexture>)destinationCount
                      motionVectorTexture:(id<MTLTexture>)motion
                       depthNormalTexture:(id<MTLTexture>)depthNormal
               previousDepthNormalTexture:(id<MTLTexture>)previousDepthNormal {
    [self encodeReprojectionToCommandBuffer:commandBuffer sourceTexture:source previousTexture:previous
        destinationTexture:destination previousLuminanceMomentsTexture:previousMoments
        destinationLuminanceMomentsTexture:destinationMoments sourceTexture2:nil previousTexture2:nil
        destinationTexture2:nil previousLuminanceMomentsTexture2:nil destinationLuminanceMomentsTexture2:nil
        previousFrameCountTexture:previousCount destinationFrameCountTexture:destinationCount
        motionVectorTexture:motion depthNormalTexture:depthNormal previousDepthNormalTexture:previousDepthNormal];
}

- (void)encodeReprojectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                            sourceTexture:(id<MTLTexture>)source previousTexture:(id<MTLTexture>)previous
                       destinationTexture:(id<MTLTexture>)destination
          previousLuminanceMomentsTexture:(id<MTLTexture>)previousMoments
       destinationLuminanceMomentsTexture:(id<MTLTexture>)destinationMoments
                           sourceTexture2:(id<MTLTexture>)source2 previousTexture2:(id<MTLTexture>)previous2
                      destinationTexture2:(id<MTLTexture>)destination2
         previousLuminanceMomentsTexture2:(id<MTLTexture>)previousMoments2
      destinationLuminanceMomentsTexture2:(id<MTLTexture>)destinationMoments2
                previousFrameCountTexture:(id<MTLTexture>)previousCount
             destinationFrameCountTexture:(id<MTLTexture>)destinationCount
                      motionVectorTexture:(id<MTLTexture>)motion
                       depthNormalTexture:(id<MTLTexture>)depthNormal
               previousDepthNormalTexture:(id<MTLTexture>)previousDepthNormal {
    RequireSet(!motion || (depthNormal && previousDepthNormal), @"motion and depth/normal");
    RequireSet(source2 ? (previous2 && destination2 && previousMoments2 && destinationMoments2)
                       : !(previous2 || destination2 || previousMoments2 || destinationMoments2), @"secondary reprojection");
    const id<MTLTexture> textures[] = {source, previous, previousMoments, previousCount, motion ?: source,
        depthNormal ?: source, previousDepthNormal ?: source, destination, destinationMoments, destinationCount};
    [self mpsReproject:commandBuffer textures:textures channels:_channelCount flags:motion ? 1 : 0];
    if (source2) {
        const id<MTLTexture> secondary[] = {source2, previous2, previousMoments2, previousCount, motion ?: source2,
            depthNormal ?: source2, previousDepthNormal ?: source2, destination2, destinationMoments2, destinationCount};
        [self mpsReproject:commandBuffer textures:secondary channels:_channelCount2 flags:motion ? 1 : 0];
    }
}

- (void)mpsVariance:(id<MTLCommandBuffer>)commandBuffer source:(id<MTLTexture>)source
            moments:(id<MTLTexture>)moments destination:(id<MTLTexture>)destination count:(id<MTLTexture>)count
           geometry:(id<MTLTexture>)geometry channels:(NSUInteger)channels {
    const id<MTLTexture> textures[] = {source, moments, count, geometry ?: source, destination};
    MPSSVGFParameters p = [self mpsParameters:source channels:channels flags:0 step:1];
    MPSRayCheckFloatTexture(source, channels);
    MPSRayCheckFloatTexture(moments, 2);
    MPSRayCheckFrameTexture(count);
    if (p.minimumFrames > 1) MPSRayCheckFloatTexture(geometry, 4);
    MPSRayCheckFloatTexture(destination, channels + 1);
    MPSRayImageDispatch(self, commandBuffer, SVGFShader, @"mpsSVGFVariance", textures, 4, 5, &p, sizeof(p));
}

- (void)encodeVarianceEstimationToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                  sourceTexture:(id<MTLTexture>)source luminanceMomentsTexture:(id<MTLTexture>)moments
                             destinationTexture:(id<MTLTexture>)destination frameCountTexture:(id<MTLTexture>)count
                             depthNormalTexture:(id<MTLTexture>)geometry {
    [self encodeVarianceEstimationToCommandBuffer:commandBuffer sourceTexture:source luminanceMomentsTexture:moments
        destinationTexture:destination sourceTexture2:nil luminanceMomentsTexture2:nil destinationTexture2:nil
        frameCountTexture:count depthNormalTexture:geometry];
}

- (void)encodeVarianceEstimationToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                  sourceTexture:(id<MTLTexture>)source luminanceMomentsTexture:(id<MTLTexture>)moments
                             destinationTexture:(id<MTLTexture>)destination sourceTexture2:(id<MTLTexture>)source2
                       luminanceMomentsTexture2:(id<MTLTexture>)moments2 destinationTexture2:(id<MTLTexture>)destination2
                              frameCountTexture:(id<MTLTexture>)count depthNormalTexture:(id<MTLTexture>)geometry {
    RequireSet(geometry || _minimumFramesForVarianceEstimation <= 1, @"depth/normal");
    RequireSet(source2 ? (moments2 && destination2) : !(moments2 || destination2), @"secondary variance");
    [self mpsVariance:commandBuffer source:source moments:moments destination:destination count:count
        geometry:geometry channels:_channelCount];
    if (source2) {
        [self mpsVariance:commandBuffer source:source2 moments:moments2 destination:destination2 count:count
            geometry:geometry channels:_channelCount2];
    }
}

- (void)mpsBilateral:(id<MTLCommandBuffer>)commandBuffer source:(id<MTLTexture>)source
          destination:(id<MTLTexture>)destination geometry:(id<MTLTexture>)geometry
                 step:(NSUInteger)step channels:(NSUInteger)channels {
    const id<MTLTexture> textures[] = {source, geometry, destination};
    MPSSVGFParameters p = [self mpsParameters:source channels:channels flags:0 step:step];
    MPSRayCheckFloatTexture(source, channels + 1);
    MPSRayCheckFloatTexture(geometry, 4);
    MPSRayCheckFloatTexture(destination, channels + 1);
    MPSRayImageDispatch(self, commandBuffer, SVGFShader, @"mpsSVGFBilateral", textures, 2, 3, &p, sizeof(p));
}

- (void)encodeBilateralFilterToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer stepDistance:(NSUInteger)step
                               sourceTexture:(id<MTLTexture>)source destinationTexture:(id<MTLTexture>)destination
                          depthNormalTexture:(id<MTLTexture>)geometry {
    [self encodeBilateralFilterToCommandBuffer:commandBuffer stepDistance:step sourceTexture:source
        destinationTexture:destination sourceTexture2:nil destinationTexture2:nil depthNormalTexture:geometry];
}

- (void)encodeBilateralFilterToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer stepDistance:(NSUInteger)step
                               sourceTexture:(id<MTLTexture>)source destinationTexture:(id<MTLTexture>)destination
                              sourceTexture2:(id<MTLTexture>)source2 destinationTexture2:(id<MTLTexture>)destination2
                          depthNormalTexture:(id<MTLTexture>)geometry {
    RequireSet(!!source2 == !!destination2, @"secondary bilateral");
    if (step == 0) {
        [NSException raise:NSInvalidArgumentException format:@"MPSSVGF stepDistance must be positive"];
    }
    [self mpsBilateral:commandBuffer source:source destination:destination geometry:geometry step:step channels:_channelCount];
    if (source2) {
        [self mpsBilateral:commandBuffer source:source2 destination:destination2 geometry:geometry step:step channels:_channelCount2];
    }
}
#undef SVGF_PROPERTIES
#else
MTL_UNSUPPORTED_CLASS
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device];
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}
#endif
@end

@implementation MPSSVGFDefaultTextureAllocator
#if __OBJC2__
{
    NSMutableArray *_available;
    NSUInteger _allocatedTextureCount;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super init])) {
        _device = [device retain];
        _available = [[NSMutableArray alloc] init];
    }
    return self;
}

- (id<MTLTexture>)textureWithPixelFormat:(MTLPixelFormat)format width:(NSUInteger)width height:(NSUInteger)height {
    @synchronized (self) {
        NSUInteger count = _available.count;
        for (NSUInteger i = 0; i < count; ++i) {
            id<MTLTexture> texture = [_available objectAtIndex:i];
            if (texture.pixelFormat == format && texture.width == width && texture.height == height) {
                [[texture retain] autorelease];
                [_available removeObjectAtIndex:i];
                return texture;
            }
        }
        MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
            width:width height:height mipmapped:NO];
        descriptor.storageMode = MTLStorageModePrivate;
        descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
        id<MTLTexture> texture = [_device newTextureWithDescriptor:descriptor];
        if (texture) {
            ++_allocatedTextureCount;
        }
        return [texture autorelease];
    }
}

- (NSUInteger)allocatedTextureCount {
    @synchronized (self) {
        return _allocatedTextureCount;
    }
}

- (void)returnTexture:(id<MTLTexture>)texture {
    if (texture.device != _device || texture.textureType != MTLTextureType2D) {
        [NSException raise:NSInvalidArgumentException format:@"MPSSVGF allocator requires a 2D texture on its device"];
    }
    @synchronized (self) {
        if ([_available indexOfObjectIdenticalTo:texture] == NSNotFound) {
            [_available addObject:texture];
        }
    }
}

- (void)reset {
    // GUESS: Reset drops cached textures and preserves the lifetime allocation count.
    @synchronized (self) {
        [_available removeAllObjects];
    }
}

- (void)dealloc {
    [_available release];
    [_device release];
    [super dealloc];
}
#endif
@end

#if __OBJC2__
typedef struct {
    id<MTLTexture> history[2], moments[2], frameCount[2], reprojection, variance, intermediate[2];
} SVGFHistory;
#endif

@implementation MPSSVGFDenoiser
#if __OBJC2__
{
    SVGFHistory _history[2];
    id<MTLCommandBuffer> _lastUse;
    NSUInteger _width, _height, _next, _channels[2];
    BOOL _valid, _secondValid;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSSVGF *svgf = [[[MPSSVGF alloc] initWithDevice:device] autorelease];
    MPSSVGFDefaultTextureAllocator *allocator = [[[MPSSVGFDefaultTextureAllocator alloc] initWithDevice:device] autorelease];
    return [self initWithSVGF:svgf textureAllocator:allocator];
}

- (instancetype)initWithSVGF:(MPSSVGF *)svgf textureAllocator:(id<MPSSVGFTextureAllocator>)allocator {
    if ((self = [super init])) {
        if (!svgf || !allocator) {
            [self release];
            return nil;
        }
        _svgf = [svgf retain];
        _textureAllocator = [(id)allocator retain];
        _bilateralFilterIterations = 5;
    }
    return self;
}

- (id<MTLTexture>)mpsTexture:(id<MTLTexture> *)slot format:(MTLPixelFormat)format {
    if (!*slot) {
        *slot = [[_textureAllocator textureWithPixelFormat:format width:_width height:_height] retain];
        if (!*slot) {
            [NSException raise:NSGenericException format:@"MPSSVGF texture allocator could not allocate format %lu", (unsigned long)format];
        }
    }
    return *slot;
}

- (void)clearTemporalHistory {
    _valid = NO;
    _secondValid = NO;
}

- (void)releaseTemporaryTextures {
    NSMutableArray *returned = [NSMutableArray array];
    for (NSUInteger i = 0; i < 2; ++i) {
        SVGFHistory *h = &_history[i];
        id<MTLTexture> *slots[] = {&h->history[0], &h->history[1], &h->moments[0], &h->moments[1],
            &h->reprojection, &h->variance, &h->intermediate[0], &h->intermediate[1], &h->frameCount[0], &h->frameCount[1]};
        for (NSUInteger j = 0; j < sizeof(slots) / sizeof(*slots); ++j) {
            if (*slots[j]) {
                [returned addObject:*slots[j]];
                [*slots[j] release];
                *slots[j] = nil;
            }
        }
    }
    id<MPSSVGFTextureAllocator> allocator = _textureAllocator;
    // Do not make textures reusable before their final scheduled use finishes.
    if (returned.count) {
        BOOL defer = NO;
        @synchronized (self) {
            if (_lastUse) {
                defer = YES;
                [_lastUse addCompletedHandler:^(id<MTLCommandBuffer> completed) {
                    for (id<MTLTexture> texture in returned) {
                        [allocator returnTexture:texture];
                    }
                }];
            }
        }
        if (!defer) {
            for (id<MTLTexture> texture in returned) {
                [allocator returnTexture:texture];
            }
        }
    }
    _width = _height = _next = 0;
    [self clearTemporalHistory];
}

- (id<MTLTexture>)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
                   motionVectorTexture:(id<MTLTexture>)motion depthNormalTexture:(id<MTLTexture>)geometry
            previousDepthNormalTexture:(id<MTLTexture>)previousGeometry {
    id<MTLTexture> result;
    [self encodeToCommandBuffer:commandBuffer sourceTexture:source destinationTexture:&result sourceTexture2:nil
        destinationTexture2:NULL motionVectorTexture:motion depthNormalTexture:geometry previousDepthNormalTexture:previousGeometry];
    return result;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
          destinationTexture:(id<MTLTexture> *)destination sourceTexture2:(id<MTLTexture>)source2
         destinationTexture2:(id<MTLTexture> *)destination2 motionVectorTexture:(id<MTLTexture>)motion
          depthNormalTexture:(id<MTLTexture>)geometry previousDepthNormalTexture:(id<MTLTexture>)previousGeometry {
    if (!destination || !source || !geometry || (source2 && !destination2) || !_bilateralFilterIterations ||
        (_width && (_width != source.width || _height != source.height))) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid denoiser configuration or texture size; release textures before resizing"];
    }
    MPSCommandBuffer *wrapper = [(id)commandBuffer isKindOfClass:[MPSCommandBuffer class]] ?
        (MPSCommandBuffer *)commandBuffer : nil;
    id<MTLCommandBuffer> physical = wrapper ? wrapper.commandBuffer : commandBuffer;
    @synchronized (self) {
        if (_lastUse && _lastUse.status >= MTLCommandBufferStatusCompleted) {
            [_lastUse release];
            _lastUse = nil;
        }
        if (_lastUse != physical) {
            [_lastUse release];
            _lastUse = [physical retain];
            [physical addCompletedHandler:^(id<MTLCommandBuffer> completed) {
                @synchronized (self) {
                    if (_lastUse == completed) {
                        [_lastUse release];
                        _lastUse = nil;
                    }
                }
            }];
        }
    }
    _width = source.width;
    _height = source.height;
    NSUInteger old = 1 - _next;
    // GUESS: Keep full-precision colour, variance and luminance moments.
    for (NSUInteger i = 0; i < (source2 ? 2 : 1); ++i) {
        SVGFHistory *h = &_history[i];
        id<MTLTexture> input = i ? source2 : source;
        NSUInteger channels = i ? _svgf.channelCount2 : _svgf.channelCount;
        // A newly enabled signal has no history even when the other signal does.
        BOOL history = (i ? _secondValid : _valid) && _channels[i] == channels && (!motion || previousGeometry);
        id<MTLTexture> oldCount = [self mpsTexture:&h->frameCount[old] format:MTLPixelFormatR32Uint];
        id<MTLTexture> newCount = [self mpsTexture:&h->frameCount[_next] format:MTLPixelFormatR32Uint];
        id<MTLTexture> previous = [self mpsTexture:&h->history[old] format:MTLPixelFormatRGBA32Float];
        id<MTLTexture> reprojected = [self mpsTexture:&h->reprojection format:MTLPixelFormatRGBA32Float];
        id<MTLTexture> oldMoments = [self mpsTexture:&h->moments[old] format:MTLPixelFormatRG32Float];
        id<MTLTexture> newMoments = [self mpsTexture:&h->moments[_next] format:MTLPixelFormatRG32Float];
        id<MTLTexture> variance = [self mpsTexture:&h->variance format:MTLPixelFormatRGBA32Float];
        id<MTLTexture> nextHistory = [self mpsTexture:&h->history[_next] format:MTLPixelFormatRGBA32Float];

        if (wrapper.predicate) {
            const id<MTLTexture> carry[] = {input, previous, oldMoments, oldCount, input, geometry, geometry,
                nextHistory, newMoments, newCount};
            [_svgf mpsReproject:physical textures:carry channels:channels flags:8 | (history ? 0 : 4)];
        }
        const id<MTLTexture> textures[] = {input, previous, oldMoments, oldCount, motion ?: input, geometry,
            previousGeometry ?: geometry, reprojected, newMoments, newCount};
        uint32_t flags = (motion && history ? 1 : 0) | (history ? 0 : 4);
        [_svgf mpsReproject:commandBuffer textures:textures channels:channels flags:flags];
        [_svgf mpsVariance:commandBuffer source:reprojected moments:newMoments destination:variance count:newCount
            geometry:geometry channels:channels];

        id<MTLTexture> current = variance;
        for (NSUInteger pass = 0; pass < _bilateralFilterIterations; ++pass) {
            // Once the step exceeds the image, the center is the only tap.
            NSUInteger step = (NSUInteger)1 << MIN(pass, 30);
            if (pass && step >= MAX(_width, _height)) break;
            id<MTLTexture> filtered = pass ? [self mpsTexture:&h->intermediate[(pass - 1) % 2]
                format:MTLPixelFormatRGBA32Float] : nextHistory;
            [_svgf mpsBilateral:commandBuffer source:current destination:filtered geometry:geometry step:step channels:channels];
            current = filtered;
        }
        // GUESS: Results remain owned by the denoiser and may be reused by its next encode.
        *(i ? destination2 : destination) = current;
        _channels[i] = channels;
    }
    _next = old;
    _valid = YES;
    _secondValid = source2 != nil;
}

- (void)dealloc {
    [self releaseTemporaryTextures];
    [_lastUse release];
    [_svgf release];
    [(id)_textureAllocator release];
    [super dealloc];
}
#else
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    return nil;
}
#endif
@end
