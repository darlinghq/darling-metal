// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSAccelerationStructure_h
#define MPSAccelerationStructure_h

#import <MetalPerformanceShaders/MPSAccelerationStructureGroup.h>
#import <MetalPerformanceShaders/MPSKernel.h>
#import <MetalPerformanceShaders/MPSRayIntersectorTypes.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSAccelerationStructure;
typedef void (^MPSAccelerationStructureCompletionHandler)(MPSAccelerationStructure * _Nullable);

typedef NS_OPTIONS(NSUInteger, MPSAccelerationStructureUsage) {
    MPSAccelerationStructureUsageNone = 0,
    MPSAccelerationStructureUsageRefit = 1 << 0,
    MPSAccelerationStructureUsageFrequentRebuild = 1 << 1,
    MPSAccelerationStructureUsagePreferGPUBuild = 1 << 2,
    MPSAccelerationStructureUsagePreferCPUBuild = 1 << 3,
};

typedef NS_ENUM(NSUInteger, MPSAccelerationStructureStatus) {
    MPSAccelerationStructureStatusUnbuilt,
    MPSAccelerationStructureStatusBuilt,
};

API_DEPRECATED("Use Metal ray tracing API instead", macos(10.14, 14.0), ios(12.0, 17.0), tvos(12.0, 17.0))
@interface MPSAccelerationStructure : MPSKernel
@property (nonatomic, readonly) MPSAccelerationStructureGroup *group;
@property (nonatomic, readonly) MPSAxisAlignedBoundingBox boundingBox;
@property (nonatomic, readonly) MPSAccelerationStructureStatus status;
@property (nonatomic) MPSAccelerationStructureUsage usage;

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithGroup:(MPSAccelerationStructureGroup *)group NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder group:(MPSAccelerationStructureGroup *)group NS_DESIGNATED_INITIALIZER;
- (void)rebuild;
- (void)rebuildWithCompletionHandler:(MPSAccelerationStructureCompletionHandler)completionHandler;
- (void)encodeRefitToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer NS_SWIFT_NAME(encodeRefit(commandBuffer:));
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (instancetype)copyWithZone:(nullable NSZone *)zone group:(MPSAccelerationStructureGroup *)group;
- (void)encodeWithCoder:(NSCoder *)coder;
@end

NS_ASSUME_NONNULL_END
#endif
