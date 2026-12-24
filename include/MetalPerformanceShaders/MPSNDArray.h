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

NS_ASSUME_NONNULL_BEGIN

@interface MPSNDArrayDescriptor : NSObject <NSCopying> {
    MPSDataType _dataType;
    NSUInteger _numberOfDimensions;
    NSUInteger _lengths[16];
    BOOL _preferPackedRows;
}

@property (nonatomic, readwrite) MPSDataType dataType;
@property (nonatomic, readwrite) NSUInteger numberOfDimensions;
@property (nonatomic, readwrite) BOOL preferPackedRows;

+ (instancetype)descriptorWithDataType:(MPSDataType)dataType
                        dimensionCount:(NSUInteger)numberOfDimensions
                        dimensionSizes:(NSUInteger *)dimensionSizes;
+ (instancetype)descriptorWithDataType:(MPSDataType)dataType
                                 shape:(MPSShape *)shape;

- (NSUInteger)lengthOfDimension:(NSUInteger)dimensionIndex;
- (MPSShape *)getShape;
- (void)reshapeWithDimensionCount:(NSUInteger)numberOfDimensions
                   dimensionSizes:(NSUInteger *)dimensionSizes;
- (void)reshapeWithShape:(MPSShape *)shape;

@end

@interface MPSNDArray : NSObject {
    id<MTLDevice> _device;
    MPSNDArrayDescriptor *_descriptor;
    id<MTLBuffer> _buffer;
    NSUInteger _offset;
    BOOL _userBuffer;
    NSString *_label;
}

@property (atomic, copy, nullable) NSString *label;
@property (nonatomic, readonly) MPSDataType dataType;
@property (nonatomic, readonly) size_t dataTypeSize;
@property (nonatomic, readonly) NSUInteger numberOfDimensions;
@property (nonatomic, readonly, retain) id<MTLDevice> device;
@property (nonatomic, readonly, retain, nullable) MPSNDArray *parent;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                    descriptor:(MPSNDArrayDescriptor *)descriptor;
- (instancetype)initWithDevice:(id<MTLDevice>)device
                        scalar:(double)value;
- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer
                        offset:(NSUInteger)offset
                    descriptor:(MPSNDArrayDescriptor *)descriptor;

- (NSUInteger)lengthOfDimension:(NSUInteger)dimensionIndex;
- (MPSNDArrayDescriptor *)descriptor;
- (NSUInteger)resourceSize;
- (nullable id<MTLBuffer>)userBuffer;

- (void)readBytes:(void *)buffer strideBytes:(nullable NSInteger *)strideBytesPerDimension;
- (void)writeBytes:(void *)buffer strideBytes:(nullable NSInteger *)strideBytesPerDimension;
- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;

@end

NS_ASSUME_NONNULL_END

#endif // MPSNDArray_h
