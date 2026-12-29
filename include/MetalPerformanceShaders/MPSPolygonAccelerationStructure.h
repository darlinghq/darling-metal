// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSPolygonAccelerationStructure_h
#define MPSPolygonAccelerationStructure_h

#import <MetalPerformanceShaders/MPSAccelerationStructure.h>
#import <MetalPerformanceShaders/MPSPolygonBuffer.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, MPSPolygonType) {
    MPSPolygonTypeTriangle,
    MPSPolygonTypeQuadrilateral,
};

API_DEPRECATED("Use Metal ray tracing API instead", macos(10.15, 14.0), ios(13.0, 17.0), tvos(13.0, 17.0))
@interface MPSPolygonAccelerationStructure : MPSAccelerationStructure
@property (nonatomic) MPSPolygonType polygonType;
@property (nonatomic) NSUInteger vertexStride;
@property (nonatomic) MPSDataType indexType;
@property (nonatomic, retain, nullable) id<MTLBuffer> vertexBuffer;
@property (nonatomic) NSUInteger vertexBufferOffset;
@property (nonatomic, retain, nullable) id<MTLBuffer> indexBuffer;
@property (nonatomic) NSUInteger indexBufferOffset;
@property (nonatomic, retain, nullable) id<MTLBuffer> maskBuffer;
@property (nonatomic) NSUInteger maskBufferOffset;
@property (nonatomic) NSUInteger polygonCount;
@property (nonatomic, retain, nullable) NSArray<MPSPolygonBuffer *> *polygonBuffers;
@end

NS_ASSUME_NONNULL_END
#endif
