// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MPSNDArray: an array of up to 16 dimensions over a Metal buffer, and the descriptor that gives
// its element type and dimension lengths. Dimension 0 is the fastest varying one; a shape array
// (MPSShape) lists the dimensions the other way round, outermost first.

#ifndef MPSNDArray_h
#define MPSNDArray_h

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MPSCoreTypes.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSNDArray;
@class MPSNDArrayDescriptor;
@class MPSKernel;

@protocol MPSNDArrayAllocator <NSObject>
- (MPSNDArray *)arrayForCommandBuffer:(id<MTLCommandBuffer>)cmdBuf
                     arrayDescriptor:(MPSNDArrayDescriptor *)descriptor kernel:(MPSKernel *)kernel;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayDescriptor : NSObject <NSCopying> {
    MPSDataType _dataType;
    NSUInteger _numberOfDimensions;
    NSUInteger _lengths[16];
    BOOL _preferPackedRows;
    NSUInteger _starts[16];
    NSUInteger _sliceLengths[16];
    vector_uchar16 _order;
}

@property (nonatomic, readwrite) MPSDataType dataType;
@property (nonatomic, readwrite) NSUInteger numberOfDimensions;
@property (nonatomic, readwrite) BOOL preferPackedRows API_AVAILABLE(macos(15.0), ios(18.0), tvos(18.0), visionos(2.0));
- (instancetype)init NS_UNAVAILABLE;

+ (instancetype)descriptorWithDataType:(MPSDataType)dataType
                        dimensionCount:(NSUInteger)numberOfDimensions
                        dimensionSizes:(NSUInteger *)dimensionSizes;
+ (instancetype)descriptorWithDataType:(MPSDataType)dataType
                                 shape:(MPSShape *)shape;

+ (instancetype)descriptorWithDataType:(MPSDataType)dataType dimensionSizes:(NSUInteger)dimension0, ...;
- (NSUInteger)lengthOfDimension:(NSUInteger)dimensionIndex;
- (MPSDimensionSlice)sliceRangeForDimension:(NSUInteger)dimensionIndex;
- (void)sliceDimension:(NSUInteger)dimensionIndex withSubrange:(MPSDimensionSlice)subRange;
- (void)transposeDimension:(NSUInteger)dimensionIndex withDimension:(NSUInteger)dimensionIndex2;
- (void)permuteWithDimensionOrder:(NSUInteger *)dimensionOrder API_AVAILABLE(macos(15.0), ios(18.0), tvos(18.0), visionos(2.0));
- (vector_uchar16)dimensionOrder;
- (MPSShape *)getShape API_AVAILABLE(macos(15.0), ios(18.0), tvos(18.0), visionos(2.0));
- (void)reshapeWithDimensionCount:(NSUInteger)numberOfDimensions
                   dimensionSizes:(NSUInteger *)dimensionSizes;
- (void)reshapeWithShape:(MPSShape *)shape;

@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArray : NSObject {
    id<MTLDevice> _device;
    MPSNDArrayDescriptor *_descriptor;
    id<MTLBuffer> _buffer;
    NSUInteger _offset;
    BOOL _userBuffer;
    NSString *_label;
}

+ (id<MPSNDArrayAllocator>)defaultAllocator;
@property (atomic, copy, nullable) NSString *label;
@property (nonatomic, readonly) MPSDataType dataType;
@property (nonatomic, readonly) size_t dataTypeSize;
@property (nonatomic, readonly) NSUInteger numberOfDimensions;
@property (nonatomic, readonly, retain) id<MTLDevice> device;
@property (nonatomic, readonly, retain, nullable) MPSNDArray *parent;

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device
                    descriptor:(MPSNDArrayDescriptor *)descriptor NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device
                        scalar:(double)value;
- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer
                        offset:(NSUInteger)offset
                    descriptor:(MPSNDArrayDescriptor *)descriptor API_AVAILABLE(macos(15.0), ios(18.0), tvos(18.0), visionos(2.0));

- (NSUInteger)lengthOfDimension:(NSUInteger)dimensionIndex;
- (MPSNDArrayDescriptor *)descriptor;
- (NSUInteger)resourceSize;
- (nullable id<MTLBuffer>)userBuffer API_AVAILABLE(macos(15.0), ios(18.0), tvos(18.0), visionos(2.0));
- (nullable MPSNDArray *)arrayViewWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf
    descriptor:(MPSNDArrayDescriptor *)descriptor aliasing:(MPSAliasingStrategy)aliasing;
- (nullable MPSNDArray *)arrayViewWithDescriptor:(MPSNDArrayDescriptor *)descriptor
    API_AVAILABLE(macos(15.0), ios(18.0), tvos(18.0), visionos(2.0));
- (nullable MPSNDArray *)arrayViewWithShape:(nullable MPSShape *)shape strides:(MPSShape *)strides
    API_AVAILABLE(macos(15.0), ios(18.0), tvos(18.0), visionos(2.0));
- (nullable MPSNDArray *)arrayViewWithDimensionCount:(NSUInteger)numberOfDimensions dimensionSizes:(const NSUInteger *)dimensionSizes
                                           strides:(const NSUInteger *)strides
    API_AVAILABLE(macos(15.0), ios(18.0), tvos(18.0), visionos(2.0));
- (void)exportDataWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf toBuffer:(id<MTLBuffer>)buffer
               destinationDataType:(MPSDataType)dataType offset:(NSUInteger)offset rowStrides:(nullable NSInteger *)rowStrides;
- (void)importDataWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf fromBuffer:(id<MTLBuffer>)buffer
                    sourceDataType:(MPSDataType)dataType offset:(NSUInteger)offset rowStrides:(nullable NSInteger *)rowStrides;
- (void)exportDataWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf toImages:(MPSImageBatch *)images offset:(MPSImageCoordinate)offset;
- (void)importDataWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf fromImages:(MPSImageBatch *)images offset:(MPSImageCoordinate)offset;

- (void)readBytes:(void *)buffer strideBytes:(nullable NSInteger *)strideBytesPerDimension;
- (void)writeBytes:(void *)buffer strideBytes:(nullable NSInteger *)strideBytesPerDimension;
- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;

@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSTemporaryNDArray : MPSNDArray
+ (id<MPSNDArrayAllocator>)defaultAllocator;
+ (instancetype)temporaryNDArrayWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer descriptor:(MPSNDArrayDescriptor *)descriptor;
- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(MPSNDArrayDescriptor *)descriptor NS_UNAVAILABLE;
@property (nonatomic) NSUInteger readCount;
@end

NS_ASSUME_NONNULL_END

#endif // MPSNDArray_h
