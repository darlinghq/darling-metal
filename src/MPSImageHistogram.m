// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageFilterInternal.h"
#import <Metal/stubs.h>
#import "MPSTemporaryResources.h"
#include <math.h>

#if __OBJC2__
static NSString *const histogramShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-histogram.metal.inc"
;

typedef struct {
    vector_float4 low, high, threshold;
    uint32_t bins, channels, first, second;
    uint32_t x, y, width, height;
    uint32_t normalized, alphaOnly;
} MPSHistogramPass;

static void checkInfo(const MPSImageHistogramInfo *info) {
    if (!info || !info->numberOfHistogramEntries || info->numberOfHistogramEntries > UINT32_MAX / 4 ||
        (info->numberOfHistogramEntries & (info->numberOfHistogramEntries - 1))) {
        [NSException raise:NSGenericException format:@"MPSImageHistogram requires a valid histogram entry count"];
    }
    for (NSUInteger i = 0; i < 4; i++) {
        if (!isfinite(info->minPixelValue[i]) || !isfinite(info->maxPixelValue[i]) ||
            info->minPixelValue[i] > info->maxPixelValue[i]) {
            [NSException raise:NSInvalidArgumentException format:@"Invalid MPS histogram pixel range"];
        }
    }
}

static NSUInteger histogramChannels(MPSImageHistogramInfo info, MTLPixelFormat format) {
    if (!info.numberOfHistogramEntries) {
        [NSException raise:NSGenericException format:@"MPSImageHistogram requires initialization before use"];
    }
    NSUInteger channels = MPSFilterChannels(format);
    return channels == 4 && !info.histogramForAlpha ? 3 : channels;
}

static MPSHistogramPass histogramPass(MPSImageHistogramInfo info, MTLPixelFormat format) {
    return (MPSHistogramPass) {
        .low = info.minPixelValue, .high = info.maxPixelValue,
        .threshold = {-INFINITY, -INFINITY, -INFINITY, -INFINITY},
        .bins = (uint32_t)info.numberOfHistogramEntries,
        .channels = (uint32_t)histogramChannels(info, format),
        .alphaOnly = format == MTLPixelFormatA8Unorm,
    };
}

static void checkHistogramBuffer(id<MTLCommandBuffer> commandBuffer, id<MTLBuffer> buffer, NSUInteger offset,
                                 MPSHistogramPass pass) {
    NSUInteger bytes = (NSUInteger)pass.bins * pass.channels * sizeof(uint32_t);
    if (!buffer || buffer.device != commandBuffer.device || offset % sizeof(uint32_t) ||
        offset > buffer.length || bytes > buffer.length - offset ||
        offset / sizeof(uint32_t) > UINT32_MAX - pass.bins * pass.channels) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS histogram buffer or offset"];
    }
}

static void countHistogram(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source,
                           id<MTLTexture> range, id<MTLBuffer> buffer, NSUInteger offset,
                           MPSImageHistogramInfo info, MTLRegion sourceClip, BOOL clear, vector_float4 threshold) {
    if (!kernel.device || !source || !commandBuffer) {
        [NSException raise:NSGenericException format:@"MPSImageHistogram requires a device, source and command buffer"];
    }
    const id<MTLTexture> checked[] = {source, range};
    MPSImageCheckTextures(kernel, commandBuffer, checked, 1, range ? 2 : 1);
    // QUIRK: the minimum and the maximum are two pixels side by side. Undocumented; observed on macOS 27.3, arm64
    // (tier 2). Test: mps_measured.
    if (range && (range.width < 2 || !range.height)) {
        [NSException raise:NSInvalidArgumentException format:@"The min/max texture must contain two pixels"];
    }
    MPSHistogramPass pass = histogramPass(info, source.pixelFormat);
    checkHistogramBuffer(commandBuffer, buffer, offset, pass);
    if (offset % 32) {
        [NSException raise:NSInvalidArgumentException format:@"MPS histogram output offsets must be 32-byte aligned"];
    }
    pass.first = (uint32_t)(offset / sizeof(uint32_t));
    pass.normalized = range != nil;
    pass.threshold = threshold;
    MPSImageKeepAlive(commandBuffer, @[buffer]);
    if (clear) {
        MPSFilterDispatch(commandBuffer, histogramShader, @"mpsHistogramClear", NULL, 0, &pass, sizeof(pass),
                          buffer, pass.bins, pass.channels);
    }
    MTLRegion clip;
    BOOL hasPixels = MPSImageClip(sourceClip, source, &clip);
    if (hasPixels) {
        pass.x = (uint32_t)clip.origin.x;
        pass.y = (uint32_t)clip.origin.y;
        pass.width = (uint32_t)clip.size.width;
        pass.height = (uint32_t)clip.size.height;
    }
    id<MTLTexture> limits = source;
    if (range) {
        NSUInteger tiles = (pass.width + 63) / 64;
        NSUInteger pairs = MPSCheckedMultiply(tiles, pass.height);
        id<MTLBuffer> partial = MPSFilterBuffer(commandBuffer, NULL,
            MPSCheckedMultiply(MAX(pairs, 1), 2 * sizeof(vector_float4)));
        if (hasPixels) {
            MPSFilterDispatch(commandBuffer, histogramShader, @"mpsHistogramRangeTiles", &source, 1, &pass, sizeof(pass),
                              partial, tiles, pass.height);
        }
        limits = [MPSImageNewIntermediate(kernel.device, 2, 1) autorelease];
        MPSImageKeepAlive(commandBuffer, @[limits, range]);
        const id<MTLTexture> outputs[] = {range, limits};
        MPSFilterDispatch(commandBuffer, histogramShader, @"mpsHistogramRange", outputs, 2, &pass, sizeof(pass),
                          partial, 1, 1);
    }
    if (hasPixels) {
        const id<MTLTexture> inputs[] = {source, limits};
        MPSFilterDispatch(commandBuffer, histogramShader, @"mpsHistogramCount", inputs, 2, &pass, sizeof(pass),
                          buffer, pass.width, pass.height);
    }
}

static void encodeVector(NSCoder *coder, vector_float4 value, NSString *key) {
    for (NSUInteger i = 0; i < 4; i++) {
        [coder encodeFloat:value[i] forKey:[NSString stringWithFormat:@"%@.%lu", key, (unsigned long)i]];
    }
}

static vector_float4 decodeVector(NSCoder *coder, NSString *key) {
    vector_float4 value;
    for (NSUInteger i = 0; i < 4; i++) {
        value[i] = [coder decodeFloatForKey:[NSString stringWithFormat:@"%@.%lu", key, (unsigned long)i]];
    }
    return value;
}

static void encodeInfo(NSCoder *coder, MPSImageHistogramInfo info) {
    [coder encodeInt64:info.numberOfHistogramEntries forKey:@"histogramEntries"];
    [coder encodeBool:info.histogramForAlpha forKey:@"histogramAlpha"];
    encodeVector(coder, info.minPixelValue, @"minPixelValue");
    encodeVector(coder, info.maxPixelValue, @"maxPixelValue");
}

static MPSImageHistogramInfo decodeInfo(NSCoder *coder) {
    MPSImageHistogramInfo info = {
        .numberOfHistogramEntries = [coder decodeInt64ForKey:@"histogramEntries"],
        .histogramForAlpha = [coder decodeBoolForKey:@"histogramAlpha"],
        .minPixelValue = decodeVector(coder, @"minPixelValue"),
        .maxPixelValue = decodeVector(coder, @"maxPixelValue"),
    };
    checkInfo(&info);
    return info;
}

#define HISTOGRAM_INIT(extra) \
- (instancetype)initWithDevice:(id<MTLDevice>)device histogramInfo:(const MPSImageHistogramInfo *)info { \
    @try { \
        if (!device) [NSException raise:NSGenericException format:@"MPSImageHistogram requires a Metal device"]; \
        checkInfo(info); \
    } @catch (id exception) { \
        [self release]; \
        @throw; \
    } \
    if ((self = [super initWithDevice:device])) { \
        _histogramInfo = *info; \
        extra; \
    } \
    return self; \
}

#define HISTOGRAM_CODING(decode, encode) \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        @try { \
            _histogramInfo = decodeInfo(coder); \
            decode; \
        } @catch (id exception) { \
            [self release]; \
            @throw; \
        } \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    encodeInfo(coder, _histogramInfo); \
    encode; \
}

#define DECODE_COUNT \
    _clipRectSource = MPSFilterDecodeRegion(coder, @"clipRectSource"); \
    _zeroHistogram = [coder decodeBoolForKey:@"zeroHistogram"]
#define ENCODE_COUNT \
    MPSFilterEncodeRegion(coder, _clipRectSource, @"clipRectSource"); \
    [coder encodeBool:_zeroHistogram forKey:@"zeroHistogram"]

static const vector_float4 noMinimum = {-INFINITY, -INFINITY, -INFINITY, -INFINITY};

#define HISTOGRAM_COUNT_COPY(extra) \
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    typeof(self) copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device histogramInfo:&_histogramInfo]; \
    copy.clipRectSource = _clipRectSource; \
    copy.zeroHistogram = _zeroHistogram; \
    copy.options = self.options; \
    copy.label = self.label; \
    extra; \
    return copy; \
} \
- (size_t)histogramSizeForSourceFormat:(MTLPixelFormat)format { \
    return histogramChannels(_histogramInfo, format) * _histogramInfo.numberOfHistogramEntries * sizeof(uint32_t); \
}

@implementation MPSImageHistogram
HISTOGRAM_INIT(_clipRectSource = MPSRectNoClip; _zeroHistogram = YES)
HISTOGRAM_CODING(DECODE_COUNT; _minPixelThresholdValue = decodeVector(coder, @"minPixelThreshold"),
                 ENCODE_COUNT; encodeVector(coder, _minPixelThresholdValue, @"minPixelThreshold"))
HISTOGRAM_COUNT_COPY(copy.minPixelThresholdValue = _minPixelThresholdValue)

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
                    histogram:(id<MTLBuffer>)histogram histogramOffset:(NSUInteger)offset {
    countHistogram(self, commandBuffer, source, nil, histogram, offset, _histogramInfo,
                   _clipRectSource, _zeroHistogram, _minPixelThresholdValue);
}
@end

@implementation MPSImageNormalizedHistogram
HISTOGRAM_INIT(_clipRectSource = MPSRectNoClip; _zeroHistogram = YES)
HISTOGRAM_CODING(DECODE_COUNT, ENCODE_COUNT)
HISTOGRAM_COUNT_COPY()

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
                minmaxTexture:(id<MTLTexture>)minmaxTexture histogram:(id<MTLBuffer>)histogram
               histogramOffset:(NSUInteger)offset {
    if (!minmaxTexture) {
        [NSException raise:NSInvalidArgumentException format:@"A normalized MPS histogram requires a min/max texture"];
    }
    countHistogram(self, commandBuffer, source, minmaxTexture, histogram, offset, _histogramInfo,
                   _clipRectSource, _zeroHistogram, noMinimum);
}
@end

static id<MTLBuffer> encodeTable(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source,
                                 MPSImageHistogramInfo info, id<MTLBuffer> sourceHistogram, NSUInteger sourceOffset,
                                 id<MTLBuffer> desiredHistogram, NSUInteger desiredOffset) {
    MPSImageCheckTextures(kernel, commandBuffer, &source, 1, 1);
    MPSHistogramPass pass = histogramPass(info, source.pixelFormat);
    checkHistogramBuffer(commandBuffer, sourceHistogram, sourceOffset, pass);
    if (desiredHistogram) {
        checkHistogramBuffer(commandBuffer, desiredHistogram, desiredOffset, pass);
    }
    pass.first = (uint32_t)(sourceOffset / sizeof(uint32_t));
    pass.second = (uint32_t)(desiredOffset / sizeof(uint32_t));
    pass.normalized = desiredHistogram != nil;
    id<MTLBuffer> table = MPSFilterBuffer(commandBuffer, NULL, (NSUInteger)pass.bins * pass.channels * sizeof(float));
    id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(kernel.device, histogramShader, @"mpsHistogramCDF") autorelease];
    MTLSize grid = MTLSizeMake(pass.bins, pass.channels, 1);
    MTLSize group = MTLSizeMake(MAX(pipeline.threadExecutionWidth, 1), 1, 1);
    id<MTLBuffer> indirect = MPSPreparePredicateDispatch(commandBuffer, grid, group);
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't encode the MPS histogram transform"];
    }
    MPSImageKeepAlive(commandBuffer, @[sourceHistogram, desiredHistogram ?: sourceHistogram, pipeline]);
    [encoder setComputePipelineState:pipeline];
    [encoder setBytes:&pass length:sizeof(pass) atIndex:0];
    [encoder setBuffer:sourceHistogram offset:0 atIndex:1];
    [encoder setBuffer:desiredHistogram ?: sourceHistogram offset:0 atIndex:2];
    [encoder setBuffer:table offset:0 atIndex:3];
    MPSDispatchThreads(encoder, grid, group, indirect);
    [encoder endEncoding];
    return table;
}

static void applyTable(MPSUnaryImageKernel *kernel, MPSImageHistogramInfo info, id<MTLCommandBuffer> commandBuffer,
                       id<MTLTexture> source, id<MTLTexture> destination, id<MTLBuffer> table) {
    struct {
        vector_float4 low, high;
        MPSFilterRegion region;
        uint32_t bins, channels, alphaOnly;
    } pass = {.low = info.minPixelValue, .high = info.maxPixelValue};
    if (!MPSFilterRegionForTextures(kernel, commandBuffer, source, destination, &pass.region)) {
        return;
    }
    MPSHistogramPass infoPass = histogramPass(info, source.pixelFormat);
    pass.bins = infoPass.bins;
    pass.channels = infoPass.channels;
    pass.alphaOnly = infoPass.alphaOnly;
    if (!table || table.length != (NSUInteger)pass.bins * pass.channels * sizeof(float)) {
        [NSException raise:NSInvalidArgumentException format:@"Encode the MPS histogram transform for this format before using it"];
    }
    const id<MTLTexture> textures[] = {source, destination};
    MPSImageKeepAlive(commandBuffer, @[table]);
    MPSFilterDispatch(commandBuffer, histogramShader, @"mpsHistogramApply", textures, 2, &pass, sizeof(pass),
                      table, pass.region.width, pass.region.height);
}

#define HISTOGRAM_TRANSFORM \
- (void)dealloc { \
    [_table release]; \
    [super dealloc]; \
} \
- (void)mpsSetHistogramTable:(id<MTLBuffer>)table { \
    @synchronized (self) { \
        id<MTLBuffer> previous = _table; \
        _table = [table retain]; \
        [previous release]; \
    } \
} \
- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    typeof(self) copy = [[[self class] allocWithZone:zone] initWithDevice:device histogramInfo:&_histogramInfo]; \
    return copy; \
} \
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source \
           destinationTexture:(id<MTLTexture>)destination { \
    id<MTLBuffer> table; \
    @synchronized (self) { \
        table = [[_table retain] autorelease]; \
    } \
    applyTable(self, _histogramInfo, commandBuffer, source, destination, table); \
}

@implementation MPSImageHistogramEqualization {
    id<MTLBuffer> _table;
}
HISTOGRAM_INIT()
HISTOGRAM_CODING(, )
HISTOGRAM_TRANSFORM

- (void)encodeTransformToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
                              histogram:(id<MTLBuffer>)histogram histogramOffset:(NSUInteger)offset {
    [self mpsSetHistogramTable:encodeTable(self, commandBuffer, source, _histogramInfo, histogram, offset, nil, 0)];
}
@end

@implementation MPSImageHistogramSpecification {
    id<MTLBuffer> _table;
}
HISTOGRAM_INIT()
HISTOGRAM_CODING(, )
HISTOGRAM_TRANSFORM

- (void)encodeTransformToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
                        sourceHistogram:(id<MTLBuffer>)histogram sourceHistogramOffset:(NSUInteger)offset
                       desiredHistogram:(id<MTLBuffer>)desired desiredHistogramOffset:(NSUInteger)desiredOffset {
    if (!desired) {
        [NSException raise:NSInvalidArgumentException format:@"MPS histogram specification requires a desired histogram"];
    }
    [self mpsSetHistogramTable:encodeTable(self, commandBuffer, source, _histogramInfo, histogram, offset, desired, desiredOffset)];
}
@end

#else
@implementation MPSImageHistogram
MTL_UNSUPPORTED_CLASS
@dynamic clipRectSource, zeroHistogram, minPixelThresholdValue, histogramInfo;
// 32-bit programs get the selectors, which raise
- (instancetype)initWithDevice:(id<MTLDevice>)device histogramInfo:(const MPSImageHistogramInfo *)histogramInfo {
    [self release];
    [NSException raise:NSGenericException format:@"MPSImageHistogram requires a 64-bit Metal device"];
    return nil;
}
- (size_t)histogramSizeForSourceFormat:(MTLPixelFormat)sourceFormat {
    [NSException raise:NSGenericException format:@"MPSImageHistogram requires a 64-bit Metal device"];
    return 0;
}
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
                    histogram:(id<MTLBuffer>)histogram histogramOffset:(NSUInteger)histogramOffset {
    [NSException raise:NSGenericException format:@"MPSImageHistogram requires a 64-bit Metal device"];
}
@end
@implementation MPSImageNormalizedHistogram
MTL_UNSUPPORTED_CLASS
@dynamic clipRectSource, zeroHistogram, histogramInfo;
@end
@implementation MPSImageHistogramEqualization
@dynamic histogramInfo;
@end
@implementation MPSImageHistogramSpecification
@dynamic histogramInfo;
@end
#endif
