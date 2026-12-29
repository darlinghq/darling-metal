// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageFilterInternal.h"
#import <Metal/stubs.h>
#import "MPSTemporaryResources.h"
#include <float.h>
#include <math.h>

#if __OBJC2__
static NSString *const reduceShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-reduce.metal.inc"
;

static void encodeReduction(MPSUnaryImageKernel *kernel, id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source,
                            id<MTLTexture> destination, MTLRegion sourceClip, uint32_t kind) {
    struct {
        MPSFilterRegion region;
        int32_t x, y;
        uint32_t width, height;
    } pass;
    MTLRegion clip;
    if (!MPSFilterRegionForTextures(kernel, commandBuffer, source, destination, &pass.region) ||
        !MPSImageClip(sourceClip, source, &clip)) {
        return;
    }
    if (kind == 10 && pass.region.width < 2) {
        [NSException raise:NSInvalidArgumentException format:@"MPSImageStatisticsMinAndMax needs two destination pixels"];
    }
    pass.region.kind = kind;
    pass.x = (int32_t)clip.origin.x;
    pass.y = (int32_t)clip.origin.y;
    pass.width = (uint32_t)clip.size.width;
    pass.height = (uint32_t)clip.size.height;
    const id<MTLTexture> textures[] = {source, destination};
    MPSFilterDispatch(commandBuffer, reduceShader, @"mpsFilterReduce", textures, 2, &pass, sizeof(pass),
                      nil, pass.region.width, pass.region.height);
}

typedef struct {
    MPSFilterRegion region;
    float limit;
    uint32_t sourceWidth, sourceHeight, channels;
} MPSDistancePass;

// The lower envelope of the row-distance parabolas gives exact Euclidean distance in linear work.
static void encodeDistanceEnvelope(id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source,
                                    id<MTLTexture> destination, const MPSDistancePass *pass) {
    NSUInteger words = MPSCheckedMultiply(pass->region.width, pass->sourceHeight);
    NSUInteger sites = MPSCheckedMultiply(words, pass->channels);
    if (sites > UINT32_MAX) {
        [NSException raise:NSInvalidArgumentException format:@"MPS distance envelope exceeds 32-bit indexing"];
    }
    id<MTLBuffer> rows = MPSFilterBuffer(commandBuffer, NULL, MPSCheckedMultiply(words, 4 * sizeof(float)));
    id<MTLBuffer> envelope = MPSFilterBuffer(commandBuffer, NULL, MPSCheckedMultiply(sites, 2 * sizeof(uint32_t)));
    MPSFilterDispatch(commandBuffer, reduceShader, @"mpsDistanceRows", &source, 1, pass, sizeof(*pass),
                      rows, pass->sourceHeight, 1);
    id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(commandBuffer.device, reduceShader, @"mpsDistanceColumns") autorelease];
    MTLSize grid = MTLSizeMake(pass->region.width, 1, 1);
    MTLSize group = MTLSizeMake(MAX(pipeline.threadExecutionWidth, 1), 1, 1);
    id<MTLBuffer> indirect = MPSPreparePredicateDispatch(commandBuffer, grid, group);
    MPSImageKeepAlive(commandBuffer, @[pipeline, destination]);
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't encode the MPS distance envelope"];
    }
    [encoder setComputePipelineState:pipeline];
    [encoder setTexture:destination atIndex:0];
    [encoder setBytes:pass length:sizeof(*pass) atIndex:0];
    [encoder setBuffer:rows offset:0 atIndex:1];
    [encoder setBuffer:envelope offset:0 atIndex:2];
    MPSDispatchThreads(encoder, grid, group, indirect);
    [encoder endEncoding];
}

// Both integral and distance calculations preserve float intermediates across the two axes.
static void encodeScan(MPSUnaryImageKernel *kernel, id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source,
                       id<MTLTexture> destination, NSString *entry, BOOL squared, float distanceLimit) {
    typedef struct {
        MPSFilterRegion region;
        float limit;
        uint32_t vertical;
    } ScanPass;
    ScanPass vertical = {.limit = distanceLimit, .vertical = 1};
    if (!MPSFilterRegionForTextures(kernel, commandBuffer, source, destination, &vertical.region)) {
        return;
    }
    MPSFilterPixelType sourceType = MPSFilterTexturePixelType(source.pixelFormat);
    MPSFilterPixelType destinationType = MPSFilterTexturePixelType(destination.pixelFormat);
    if (destinationType != MPSFilterPixelFloat && (distanceLimit >= 0.0f || destinationType != sourceType)) {
        [NSException raise:NSInvalidArgumentException format:@"Incompatible MPS integral or distance pixel formats"];
    }
    if (distanceLimit >= 0.0f && sourceType != MPSFilterPixelFloat) {
        [NSException raise:NSInvalidArgumentException format:@"MPS distance transform requires a float or normalized source"];
    }
    if (distanceLimit >= 0.0f && vertical.region.offsetX >= 0 && vertical.region.offsetY >= 0 &&
        (NSUInteger)vertical.region.offsetX + vertical.region.width <= source.width &&
        (NSUInteger)vertical.region.offsetY + vertical.region.height <= source.height) {
        MPSDistancePass pass = {
            .region = vertical.region, .limit = distanceLimit, .sourceWidth = (uint32_t)source.width,
            .sourceHeight = (uint32_t)source.height, .channels = (uint32_t)MPSFilterChannels(destination.pixelFormat),
        };
        encodeDistanceEnvelope(commandBuffer, source, destination, &pass);
        return;
    }
    ScanPass horizontal = {
        .region = vertical.region,
        .limit = distanceLimit,
    };
    horizontal.region.kind = squared;
    horizontal.region.originX = horizontal.region.originY = 0;
    if (distanceLimit >= 0.0f) {
        horizontal.region.height = (uint32_t)source.height;
        horizontal.region.offsetY = 0;
    } else {
        horizontal.region.offsetY = vertical.region.offsetY;
        vertical.region.offsetY = 0;
    }
    vertical.region.offsetX = 0;

    NSString *firstEntry = entry, *secondEntry = entry;
    id<MTLTexture> intermediate;
    if (destinationType == MPSFilterPixelFloat) {
        if (sourceType == MPSFilterPixelSigned) firstEntry = @"mpsIntegralSignedToFloat";
        if (sourceType == MPSFilterPixelUnsigned) firstEntry = @"mpsIntegralUnsignedToFloat";
        intermediate = [MPSImageNewIntermediate(kernel.device, horizontal.region.width,
                                                horizontal.region.height) autorelease];
    } else {
        BOOL signedType = destinationType == MPSFilterPixelSigned;
        firstEntry = secondEntry = signedType ? @"mpsIntegralSigned" : @"mpsIntegralUnsigned";
        MTLPixelFormat format = signedType ? MTLPixelFormatRGBA32Sint : MTLPixelFormatRGBA32Uint;
        MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
            width:horizontal.region.width height:horizontal.region.height mipmapped:NO];
        descriptor.storageMode = MTLStorageModePrivate;
        descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
        intermediate = [[kernel.device newTextureWithDescriptor:descriptor] autorelease];
        if (!intermediate) {
            [NSException raise:NSGenericException format:@"Couldn't allocate a 32-bit integer summed-area texture"];
        }
    }
    MPSImageKeepAlive(commandBuffer, @[intermediate]);
    const id<MTLTexture> first[] = {source, intermediate}, second[] = {intermediate, destination};
    MPSFilterDispatch(commandBuffer, reduceShader, firstEntry, first, 2, &horizontal, sizeof(horizontal), nil,
                      distanceLimit >= 0.0f ? horizontal.region.width : 1, horizontal.region.height);
    MPSFilterDispatch(commandBuffer, reduceShader, secondEntry, second, 2, &vertical, sizeof(vertical), nil,
                      vertical.region.width, distanceLimit >= 0.0f ? vertical.region.height : 1);
}

#define SOURCE_CLIP_CODING \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        _clipRectSource = MPSFilterDecodeRegion(coder, @"clipRectSource"); \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    MPSFilterEncodeRegion(coder, _clipRectSource, @"clipRectSource"); \
} \
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    typeof(self) copy = [super copyWithZone:zone device:device]; \
    copy.clipRectSource = _clipRectSource; \
    return copy; \
}

#define REDUCE_INIT(initializer) \
- (instancetype)initWithDevice:(id<MTLDevice>)device { \
    if ((self = initializer)) { \
        self.clipRectSource = MPSRectNoClip; \
    } \
    return self; \
}

#define REDUCE_ENCODE(kind) \
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source \
           destinationTexture:(id<MTLTexture>)destination { \
    encodeReduction(self, commandBuffer, source, destination, self.clipRectSource, kind); \
}

@implementation MPSImageReduceUnary
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device];
}
SOURCE_CLIP_CODING
@end

@implementation MPSImageReduceColumnMax
REDUCE_INIT([super mpsInitWithDevice:device])
REDUCE_ENCODE(0)
@end

@implementation MPSImageReduceColumnMean
REDUCE_INIT([super mpsInitWithDevice:device])
REDUCE_ENCODE(1)
@end

@implementation MPSImageReduceColumnMin
REDUCE_INIT([super mpsInitWithDevice:device])
REDUCE_ENCODE(2)
@end

@implementation MPSImageReduceColumnSum
REDUCE_INIT([super mpsInitWithDevice:device])
REDUCE_ENCODE(3)
@end

@implementation MPSImageReduceRowMax
REDUCE_INIT([super mpsInitWithDevice:device])
REDUCE_ENCODE(4)
@end

@implementation MPSImageReduceRowMean
REDUCE_INIT([super mpsInitWithDevice:device])
REDUCE_ENCODE(5)
@end

@implementation MPSImageReduceRowMin
REDUCE_INIT([super mpsInitWithDevice:device])
REDUCE_ENCODE(6)
@end

@implementation MPSImageReduceRowSum
REDUCE_INIT([super mpsInitWithDevice:device])
REDUCE_ENCODE(7)
@end

@implementation MPSImageStatisticsMean
REDUCE_INIT([super initWithDevice:device])
SOURCE_CLIP_CODING
REDUCE_ENCODE(8)
@end

@implementation MPSImageStatisticsMeanAndVariance
REDUCE_INIT([super initWithDevice:device])
SOURCE_CLIP_CODING
REDUCE_ENCODE(9)
@end

@implementation MPSImageStatisticsMinAndMax
REDUCE_INIT([super initWithDevice:device])
SOURCE_CLIP_CODING
REDUCE_ENCODE(10)
@end

@implementation MPSImageIntegral
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    encodeScan(self, commandBuffer, source, destination, @"mpsFilterIntegral", NO, -1.0f);
}
@end

@implementation MPSImageIntegralOfSquares
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    encodeScan(self, commandBuffer, source, destination, @"mpsFilterIntegral", YES, -1.0f);
}
@end

@implementation MPSImageEuclideanDistanceTransform
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _searchLimitRadius = FLT_MAX;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        self.searchLimitRadius = [coder decodeFloatForKey:@"searchLimitRadius"];
    }
    return self;
}

- (void)setSearchLimitRadius:(float)radius {
    if (!(radius >= 0.0f) || !isfinite(radius)) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS distance transform radius"];
    }
    _searchLimitRadius = radius;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeFloat:_searchLimitRadius forKey:@"searchLimitRadius"];
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageEuclideanDistanceTransform *copy = [super newKernelWithZone:zone device:device];
    copy.searchLimitRadius = _searchLimitRadius;
    return copy;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    encodeScan(self, commandBuffer, source, destination, @"mpsFilterDistance", NO, _searchLimitRadius);
}
@end

#else
@implementation MPSImageReduceUnary
@dynamic clipRectSource;
MTL_UNSUPPORTED_CLASS
@end
@implementation MPSImageReduceColumnMax
@end
@implementation MPSImageReduceColumnMean
@end
@implementation MPSImageReduceColumnMin
@end
@implementation MPSImageReduceColumnSum
@end
@implementation MPSImageReduceRowMax
@end
@implementation MPSImageReduceRowMean
@end
@implementation MPSImageReduceRowMin
@end
@implementation MPSImageReduceRowSum
@end
@implementation MPSImageStatisticsMean
@dynamic clipRectSource;
@end
@implementation MPSImageStatisticsMeanAndVariance
@dynamic clipRectSource;
@end
@implementation MPSImageStatisticsMinAndMax
@dynamic clipRectSource;
@end
@implementation MPSImageIntegral
@end
@implementation MPSImageIntegralOfSquares
@end
@implementation MPSImageEuclideanDistanceTransform
@dynamic searchLimitRadius;
@end
#endif
