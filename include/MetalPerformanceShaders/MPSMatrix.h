// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrix_h
#define MPSMatrix_h

#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MPSCoreTypes.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(10.0), tvos(10.0))
@interface MPSMatrixDescriptor : NSObject {
    NSUInteger _rows;
    NSUInteger _columns;
    NSUInteger _rowBytes;
    MPSDataType _dataType;
    NSUInteger _matrices;
    NSUInteger _matrixBytes;
}

@property (nonatomic) NSUInteger rows;
@property (nonatomic) NSUInteger columns;
@property (nonatomic) NSUInteger rowBytes;
@property (nonatomic) MPSDataType dataType;
@property (nonatomic, readonly) NSUInteger matrices API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
@property (nonatomic, readonly) NSUInteger matrixBytes API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

+ (instancetype)matrixDescriptorWithRows:(NSUInteger)rows columns:(NSUInteger)columns
                                rowBytes:(NSUInteger)rowBytes dataType:(MPSDataType)dataType
    API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
+ (instancetype)matrixDescriptorWithRows:(NSUInteger)rows columns:(NSUInteger)columns matrices:(NSUInteger)matrices
                                rowBytes:(NSUInteger)rowBytes matrixBytes:(NSUInteger)matrixBytes dataType:(MPSDataType)dataType
    API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
+ (instancetype)matrixDescriptorWithDimensions:(NSUInteger)rows columns:(NSUInteger)columns
                                      rowBytes:(NSUInteger)rowBytes dataType:(MPSDataType)dataType
    API_DEPRECATED("Use matrixDescriptorWithRows:columns:rowBytes:dataType:", ios(10.0, 11.0), tvos(10.0, 11.0));
+ (size_t)rowBytesForColumns:(NSUInteger)columns dataType:(MPSDataType)dataType
    API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
+ (size_t)rowBytesFromColumns:(NSUInteger)columns dataType:(MPSDataType)dataType
    API_DEPRECATED("Use rowBytesForColumns:dataType:", ios(10.0, 11.0), tvos(10.0, 11.0));
@end

API_AVAILABLE(macos(10.13), ios(10.0), tvos(10.0))
@interface MPSMatrix : NSObject {
    id<MTLBuffer> _data;
    MPSMatrixDescriptor *_matrixDescriptor;
    NSUInteger _rows;
    NSUInteger _columns;
    MPSDataType _dataType;
    NSUInteger _offset;
}

@property (nonatomic, readonly, retain) id<MTLDevice> device;
@property (nonatomic, readonly) id<MTLBuffer> data;
@property (nonatomic, readonly) NSUInteger rows;
@property (nonatomic, readonly) NSUInteger columns;
@property (nonatomic, readonly) MPSDataType dataType;
@property (nonatomic, readonly) NSUInteger rowBytes;
@property (nonatomic, readonly) NSUInteger matrices API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
@property (nonatomic, readonly) NSUInteger matrixBytes API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
@property (nonatomic, readonly) NSUInteger offset API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer descriptor:(MPSMatrixDescriptor *)descriptor;
- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset descriptor:(MPSMatrixDescriptor *)descriptor
    API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(MPSMatrixDescriptor *)descriptor;
- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (NSUInteger)resourceSize API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));

#ifdef DARLING
@property (nonatomic, readonly) MPSMatrixDescriptor *matrixDescriptor;
#endif
@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSVectorDescriptor : NSObject {
#if !__OBJC2__
    NSUInteger _length, _vectors, _vectorBytes;
    MPSDataType _dataType;
#endif
}
@property (nonatomic) NSUInteger length;
@property (nonatomic, readonly) NSUInteger vectors;
@property (nonatomic) MPSDataType dataType;
@property (nonatomic, readonly) NSUInteger vectorBytes;
+ (instancetype)vectorDescriptorWithLength:(NSUInteger)length dataType:(MPSDataType)dataType;
+ (instancetype)vectorDescriptorWithLength:(NSUInteger)length vectors:(NSUInteger)vectors
                                vectorBytes:(NSUInteger)vectorBytes dataType:(MPSDataType)dataType;
+ (size_t)vectorBytesForLength:(NSUInteger)length dataType:(MPSDataType)dataType;
@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSVector : NSObject {
#if !__OBJC2__
    void *_private;
#endif
}
@property (nonatomic, readonly, retain) id<MTLDevice> device;
@property (nonatomic, readonly) NSUInteger length;
@property (nonatomic, readonly) NSUInteger vectors;
@property (nonatomic, readonly) MPSDataType dataType;
@property (nonatomic, readonly) NSUInteger vectorBytes;
@property (nonatomic, readonly) NSUInteger offset API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));
@property (nonatomic, readonly) id<MTLBuffer> data;

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer descriptor:(MPSVectorDescriptor *)descriptor;
- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset descriptor:(MPSVectorDescriptor *)descriptor
    API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(MPSVectorDescriptor *)descriptor
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (NSUInteger)resourceSize API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSTemporaryMatrix : MPSMatrix
+ (instancetype)temporaryMatrixWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                matrixDescriptor:(MPSMatrixDescriptor *)descriptor;
+ (void)prefetchStorageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                   matrixDescriptorList:(NSArray<MPSMatrixDescriptor *> *)descriptorList;
- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer descriptor:(MPSMatrixDescriptor *)descriptor NS_UNAVAILABLE;
@property (nonatomic) NSUInteger readCount;
@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSTemporaryVector : MPSVector
+ (instancetype)temporaryVectorWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                       descriptor:(MPSVectorDescriptor *)descriptor;
+ (void)prefetchStorageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                         descriptorList:(NSArray<MPSVectorDescriptor *> *)descriptorList;
- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer descriptor:(MPSVectorDescriptor *)descriptor NS_UNAVAILABLE;
@property (nonatomic) NSUInteger readCount;
@end

NS_ASSUME_NONNULL_END
#endif
