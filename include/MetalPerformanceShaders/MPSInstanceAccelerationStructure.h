// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSInstanceAccelerationStructure_h
#define MPSInstanceAccelerationStructure_h

#import <MetalPerformanceShaders/MPSAccelerationStructure.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSPolygonAccelerationStructure;
typedef NS_ENUM(NSUInteger, MPSTransformType) {
    MPSTransformTypeFloat4x4,
    MPSTransformTypeIdentity,
};

API_DEPRECATED("Use Metal ray tracing API instead", macos(10.14, 14.0), ios(12.0, 17.0), tvos(12.0, 17.0))
@interface MPSInstanceAccelerationStructure : MPSAccelerationStructure
@property (nonatomic, retain, nullable) NSArray<MPSPolygonAccelerationStructure *> *accelerationStructures;
@property (nonatomic, retain, nullable) id<MTLBuffer> instanceBuffer;
@property (nonatomic) NSUInteger instanceBufferOffset;
@property (nonatomic, retain, nullable) id<MTLBuffer> transformBuffer;
@property (nonatomic) NSUInteger transformBufferOffset;
@property (nonatomic) MPSTransformType transformType;
@property (nonatomic, retain, nullable) id<MTLBuffer> maskBuffer;
@property (nonatomic) NSUInteger maskBufferOffset;
@property (nonatomic) NSUInteger instanceCount;
@end

NS_ASSUME_NONNULL_END
#endif
