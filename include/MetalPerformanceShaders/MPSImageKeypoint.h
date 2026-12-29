// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImageKeypoint_h
#define MPSImageKeypoint_h

#import <MetalPerformanceShaders/MPSKernel.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    NSUInteger maximumKeypoints;
    float minimumThresholdValue;
} MPSImageKeypointRangeInfo;

typedef struct {
    vector_ushort2 keypointCoordinate;
    float keypointColorValue;
} MPSImageKeypointData;

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageFindKeypoints : MPSKernel

@property (nonatomic, readonly) MPSImageKeypointRangeInfo keypointRangeInfo;

- (instancetype)initWithDevice:(id<MTLDevice>)device info:(const MPSImageKeypointRangeInfo *)info NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)source
                      regions:(const MTLRegion *)regions
              numberOfRegions:(NSUInteger)numberOfRegions
          keypointCountBuffer:(id<MTLBuffer>)keypointCountBuffer
    keypointCountBufferOffset:(NSUInteger)keypointCountBufferOffset
           keypointDataBuffer:(id<MTLBuffer>)keypointDataBuffer
     keypointDataBufferOffset:(NSUInteger)keypointDataBufferOffset;

@end

NS_ASSUME_NONNULL_END
#endif
