// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSRayIntersector_h
#define MPSRayIntersector_h

#import <MetalPerformanceShaders/MPSAccelerationStructure.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, MPSIntersectionType) {
    MPSIntersectionTypeNearest,
    MPSIntersectionTypeAny,
};

typedef NS_ENUM(NSUInteger, MPSTriangleIntersectionTestType) {
    MPSTriangleIntersectionTestTypeDefault,
    MPSTriangleIntersectionTestTypeWatertight,
};

typedef NS_ENUM(NSUInteger, MPSBoundingBoxIntersectionTestType) {
    MPSBoundingBoxIntersectionTestTypeDefault,
    MPSBoundingBoxIntersectionTestTypeAxisAligned,
    MPSBoundingBoxIntersectionTestTypeFast,
};

typedef NS_OPTIONS(NSUInteger, MPSRayMaskOptions) {
    MPSRayMaskOptionNone = 0,
    MPSRayMaskOptionPrimitive = 1 << 0,
    MPSRayMaskOptionInstance = 1 << 1,
};

typedef NS_ENUM(NSUInteger, MPSRayDataType) {
    MPSRayDataTypeOriginDirection,
    MPSRayDataTypeOriginMinDistanceDirectionMaxDistance,
    MPSRayDataTypeOriginMaskDirectionMaxDistance,
    MPSRayDataTypePackedOriginDirection,
};

typedef NS_ENUM(NSUInteger, MPSIntersectionDataType) {
    MPSIntersectionDataTypeDistance,
    MPSIntersectionDataTypeDistancePrimitiveIndex,
    MPSIntersectionDataTypeDistancePrimitiveIndexCoordinates,
    MPSIntersectionDataTypeDistancePrimitiveIndexInstanceIndex,
    MPSIntersectionDataTypeDistancePrimitiveIndexInstanceIndexCoordinates,
    MPSIntersectionDataTypeDistancePrimitiveIndexBufferIndex,
    MPSIntersectionDataTypeDistancePrimitiveIndexBufferIndexCoordinates,
    MPSIntersectionDataTypeDistancePrimitiveIndexBufferIndexInstanceIndex,
    MPSIntersectionDataTypeDistancePrimitiveIndexBufferIndexInstanceIndexCoordinates,
};

typedef NS_ENUM(NSUInteger, MPSRayMaskOperator) {
    MPSRayMaskOperatorAnd,
    MPSRayMaskOperatorNotAnd,
    MPSRayMaskOperatorOr,
    MPSRayMaskOperatorNotOr,
    MPSRayMaskOperatorXor,
    MPSRayMaskOperatorNotXor,
    MPSRayMaskOperatorLessThan,
    MPSRayMaskOperatorLessThanOrEqualTo,
    MPSRayMaskOperatorGreaterThan,
    MPSRayMaskOperatorGreaterThanOrEqualTo,
    MPSRayMaskOperatorEqual,
    MPSRayMaskOperatorNotEqual,
};

#define MPS_RAY_DEPRECATED API_DEPRECATED("Use Metal ray tracing API instead", macos(10.15, 14.0), ios(13.0, 17.0), tvos(13.0, 17.0)) __attribute__((availability(maccatalyst,introduced=13.0,deprecated=17.0)))

API_DEPRECATED("Use Metal ray tracing API instead", macos(10.14, 14.0), ios(12.0, 17.0), tvos(12.0, 17.0))
@interface MPSRayIntersector : MPSKernel
@property (nonatomic) MTLCullMode cullMode;
@property (nonatomic) MTLWinding frontFacingWinding;
@property (nonatomic) MPSTriangleIntersectionTestType triangleIntersectionTestType;
@property (nonatomic) MPSBoundingBoxIntersectionTestType boundingBoxIntersectionTestType;
@property (nonatomic) MPSRayMaskOptions rayMaskOptions;
@property (nonatomic) MPSRayMaskOperator rayMaskOperator MPS_RAY_DEPRECATED;
@property (nonatomic) NSUInteger rayStride;
@property (nonatomic) NSUInteger intersectionStride;
@property (nonatomic) MPSRayDataType rayDataType;
@property (nonatomic) MPSIntersectionDataType intersectionDataType;
@property (nonatomic) MPSDataType rayIndexDataType MPS_RAY_DEPRECATED;
@property (nonatomic) unsigned int rayMask MPS_RAY_DEPRECATED;

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (NSUInteger)recommendedMinimumRayBatchSizeForRayCount:(NSUInteger)rayCount NS_SWIFT_NAME(recommendedMinimumRayBatchSize(rayCount:));
- (void)encodeWithCoder:(NSCoder *)coder;
- (void)encodeIntersectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                         intersectionType:(MPSIntersectionType)intersectionType
                                rayBuffer:(id<MTLBuffer>)rayBuffer
                          rayBufferOffset:(NSUInteger)rayBufferOffset
                       intersectionBuffer:(id<MTLBuffer>)intersectionBuffer
                 intersectionBufferOffset:(NSUInteger)intersectionBufferOffset
                                 rayCount:(NSUInteger)rayCount
                    accelerationStructure:(MPSAccelerationStructure *)accelerationStructure
    NS_SWIFT_NAME(encodeIntersection(commandBuffer:intersectionType:rayBuffer:rayBufferOffset:intersectionBuffer:intersectionBufferOffset:rayCount:accelerationStructure:));
- (void)encodeIntersectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                         intersectionType:(MPSIntersectionType)intersectionType
                                rayBuffer:(id<MTLBuffer>)rayBuffer
                          rayBufferOffset:(NSUInteger)rayBufferOffset
                       intersectionBuffer:(id<MTLBuffer>)intersectionBuffer
                 intersectionBufferOffset:(NSUInteger)intersectionBufferOffset
                           rayCountBuffer:(id<MTLBuffer>)rayCountBuffer
                     rayCountBufferOffset:(NSUInteger)rayCountBufferOffset
                    accelerationStructure:(MPSAccelerationStructure *)accelerationStructure
    NS_SWIFT_NAME(encodeIntersection(commandBuffer:intersectionType:rayBuffer:rayBufferOffset:intersectionBuffer:intersectionBufferOffset:rayCountBuffer:rayCountBufferOffset:accelerationStructure:));
- (void)encodeIntersectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                         intersectionType:(MPSIntersectionType)intersectionType
                                rayBuffer:(id<MTLBuffer>)rayBuffer
                          rayBufferOffset:(NSUInteger)rayBufferOffset
                           rayIndexBuffer:(id<MTLBuffer>)rayIndexBuffer
                     rayIndexBufferOffset:(NSUInteger)rayIndexBufferOffset
                       intersectionBuffer:(id<MTLBuffer>)intersectionBuffer
                 intersectionBufferOffset:(NSUInteger)intersectionBufferOffset
                            rayIndexCount:(NSUInteger)rayIndexCount
                    accelerationStructure:(MPSAccelerationStructure *)accelerationStructure
    NS_SWIFT_NAME(encodeIntersection(commandBuffer:intersectionType:rayBuffer:rayBufferOffset:rayIndexBuffer:rayIndexBufferOffset:intersectionBuffer:intersectionBufferOffset:rayIndexCount:accelerationStructure:)) MPS_RAY_DEPRECATED;
- (void)encodeIntersectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                         intersectionType:(MPSIntersectionType)intersectionType
                                rayBuffer:(id<MTLBuffer>)rayBuffer
                          rayBufferOffset:(NSUInteger)rayBufferOffset
                           rayIndexBuffer:(id<MTLBuffer>)rayIndexBuffer
                     rayIndexBufferOffset:(NSUInteger)rayIndexBufferOffset
                       intersectionBuffer:(id<MTLBuffer>)intersectionBuffer
                 intersectionBufferOffset:(NSUInteger)intersectionBufferOffset
                      rayIndexCountBuffer:(id<MTLBuffer>)rayIndexCountBuffer
                rayIndexCountBufferOffset:(NSUInteger)rayIndexCountBufferOffset
                    accelerationStructure:(MPSAccelerationStructure *)accelerationStructure
    NS_SWIFT_NAME(encodeIntersection(commandBuffer:intersectionType:rayBuffer:rayBufferOffset:rayIndexBuffer:rayIndexBufferOffset:intersectionBuffer:intersectionBufferOffset:rayIndexCountBuffer:rayIndexCountBufferOffset:accelerationStructure:)) MPS_RAY_DEPRECATED;
- (void)encodeIntersectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                         intersectionType:(MPSIntersectionType)intersectionType
                               rayTexture:(id<MTLTexture>)rayTexture
                      intersectionTexture:(id<MTLTexture>)intersectionTexture
                    accelerationStructure:(MPSAccelerationStructure *)accelerationStructure
    NS_SWIFT_NAME(encodeIntersection(commandBuffer:intersectionType:rayTexture:intersectionTexture:accelerationStructure:)) MPS_RAY_DEPRECATED;
@end

#undef MPS_RAY_DEPRECATED
NS_ASSUME_NONNULL_END
#endif
