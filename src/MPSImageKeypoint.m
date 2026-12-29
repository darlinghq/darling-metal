// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageFilterInternal.h"
#import "MPSTemporaryResources.h"
#import <Metal/stubs.h>
#include <math.h>

#if __OBJC2__
static NSString *const keypointShader = @"#include <metal_stdlib>\nusing namespace metal;\n"
#include "mps/filter-keypoint.metal.inc"
;

typedef struct {
    uint32_t x, y, width, height;
} MPSKeypointRegion;

static BOOL validKeypointInfo(const MPSImageKeypointRangeInfo *info) {
    return info && info->maximumKeypoints <= UINT32_MAX / 2 && info->minimumThresholdValue >= 0.0f && info->minimumThresholdValue <= 1.0f;
}

@implementation MPSImageFindKeypoints

- (instancetype)initWithDevice:(id<MTLDevice>)device info:(const MPSImageKeypointRangeInfo *)info {
    if (!validKeypointInfo(info)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS keypoint range"];
    }
    if ((self = [super initWithDevice:device])) {
        _keypointRangeInfo = *info;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:info:"];
    return nil;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _keypointRangeInfo.maximumKeypoints = [coder decodeInt64ForKey:@"maximumKeypoints"];
        _keypointRangeInfo.minimumThresholdValue = [coder decodeFloatForKey:@"minimumThresholdValue"];
        if (!validKeypointInfo(&_keypointRangeInfo)) {
            [self release];
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS keypoint range in archive"];
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_keypointRangeInfo.maximumKeypoints forKey:@"maximumKeypoints"];
    [coder encodeFloat:_keypointRangeInfo.minimumThresholdValue forKey:@"minimumThresholdValue"];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageFindKeypoints *copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device info:&_keypointRangeInfo];
    copy.options = self.options;
    copy.label = self.label;
    return copy;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
                      regions:(const MTLRegion *)regions numberOfRegions:(NSUInteger)count
          keypointCountBuffer:(id<MTLBuffer>)counts keypointCountBufferOffset:(NSUInteger)countOffset
           keypointDataBuffer:(id<MTLBuffer>)data keypointDataBufferOffset:(NSUInteger)dataOffset {
    MPSImageCheckTextures(self, commandBuffer, &source, 1, 1);
    if (source.pixelFormat != MTLPixelFormatR8Unorm) {
        [NSException raise:NSInvalidArgumentException format:@"MPSImageFindKeypoints requires R8Unorm"];
    }
    if (!count) {
        return;
    }
    NSUInteger countBytes = MPSCheckedMultiply(count, sizeof(uint32_t));
    NSUInteger dataBytes = MPSCheckedMultiply(MPSCheckedMultiply(count, _keypointRangeInfo.maximumKeypoints),
                                              sizeof(MPSImageKeypointData));
    NSUInteger countEnd = MPSCheckedAdd(countOffset, countBytes), dataEnd = MPSCheckedAdd(dataOffset, dataBytes);
    if (!regions || counts.device != self.device || data.device != self.device ||
        countOffset % 32 || dataOffset % 32 || countEnd > counts.length || dataEnd > data.length ||
        countEnd / 4 > UINT32_MAX || dataEnd / 4 > UINT32_MAX ||
        (counts == data && dataOffset < countEnd && countOffset < dataEnd) ||
        source.width > UINT16_MAX || source.height > UINT16_MAX) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS keypoint regions or output buffers"];
    }

    NSMutableData *regionBytes = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(MPSKeypointRegion))];
    MPSKeypointRegion *packed = regionBytes.mutableBytes;
    for (NSUInteger i = 0; i < count; i++) {
        MTLRegion clip;
        if (MPSImageClip(regions[i], source, &clip)) {
            packed[i] = (MPSKeypointRegion){clip.origin.x, clip.origin.y, clip.size.width, clip.size.height};
        }
    }
    id<MTLBuffer> regionBuffer = MPSFilterBuffer(commandBuffer, packed, regionBytes.length);
    struct {
        uint32_t regions, capacity, countOffset, dataOffset;
        float minimum;
    } pass = {(uint32_t)count, (uint32_t)_keypointRangeInfo.maximumKeypoints, (uint32_t)(countOffset / 4),
              (uint32_t)(dataOffset / 4), _keypointRangeInfo.minimumThresholdValue};

    // QUIRK: keypoints come in scan order, the first ones up to the maximum, with the colour value in the range 0 to 255.
    // Undocumented; observed on macOS 27.3, arm64 (tier 2). Test: mps_filters.
    id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(self.device, keypointShader, @"mpsFindKeypoints") autorelease];
    MTLSize grid = MTLSizeMake(count, 1, 1), group = MTLSizeMake(MAX(pipeline.threadExecutionWidth, 1), 1, 1);
    id<MTLBuffer> indirect = MPSPreparePredicateDispatch(commandBuffer, grid, group);
    MPSImageKeepAlive(commandBuffer, @[source, counts, data, pipeline]);
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't encode the MPS keypoint search"];
    }
    [encoder setComputePipelineState:pipeline];
    [encoder setTexture:source atIndex:0];
    [encoder setBytes:&pass length:sizeof(pass) atIndex:0];
    [encoder setBuffer:regionBuffer offset:0 atIndex:1];
    [encoder setBuffer:counts offset:0 atIndex:2];
    [encoder setBuffer:data offset:0 atIndex:3];
    MPSDispatchThreads(encoder, grid, group, indirect);
    [encoder endEncoding];
}
@end

#else
@implementation MPSImageFindKeypoints
MTL_UNSUPPORTED_CLASS
@dynamic keypointRangeInfo;
@end
#endif
