// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _MPS_MPS_H_
#define _MPS_MPS_H_

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

// Darling has no image kernels. The classes below exist so that code that creates and encodes them links;
// every use is refused when it is attempted (see src/MPSKernel.m).

@interface MPSKernel : NSObject <NSCopying>

@end

@interface MPSUnaryImageKernel : MPSKernel

- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                sourceTexture: (id<MTLTexture>)sourceTexture
           destinationTexture: (id<MTLTexture>)destinationTexture;

@end

@interface MPSImageGaussianBlur : MPSUnaryImageKernel

@property (nonatomic, readonly) float sigma;

- (instancetype)initWithDevice: (id<MTLDevice>)device sigma: (float)sigma;

@end

// Whether a Metal device can run MPS. The matrix kernels here are ordinary compute kernels, so any
// device (not nil) that hands out command buffers can run them.
BOOL MPSSupportsMTLDevice(id<MTLDevice> device);

// The element type of a matrix: a type-class bit with the element width. Only MPSDataTypeFloat32
// matrices are multiplied; any other type is refused by name.
typedef NS_ENUM(uint32_t, MPSDataType) {
    MPSDataTypeInvalid = 0,
    MPSDataTypeFloat32 = 0x10000000 | 32,
    MPSDataTypeFloat16 = 0x10000000 | 16,
    MPSDataTypeInt32 = 0x20000000 | 32,
    MPSDataTypeInt16 = 0x20000000 | 16,
    MPSDataTypeInt8 = 0x20000000 | 8,
    MPSDataTypeUInt32 = 0x30000000 | 32,
    MPSDataTypeUInt16 = 0x30000000 | 16,
    MPSDataTypeUInt8 = 0x30000000 | 8,
};

// The shape and element type of a matrix: rows and columns, the distance in bytes from one row to
// the next, and the element type. This is a value object; it is only ever read back.
@interface MPSMatrixDescriptor : NSObject {
    NSUInteger _rows;
    NSUInteger _columns;
    NSUInteger _rowBytes;
    MPSDataType _dataType;
}

@property (nonatomic, readonly) NSUInteger rows;
@property (nonatomic, readonly) NSUInteger columns;
@property (nonatomic, readonly) NSUInteger rowBytes;
@property (nonatomic, readonly) MPSDataType dataType;

+ (instancetype)matrixDescriptorWithRows: (NSUInteger)rows
                                 columns: (NSUInteger)columns
                                rowBytes: (NSUInteger)rowBytes
                                dataType: (MPSDataType)dataType;

@end

// A matrix over a Metal buffer: the buffer it reads from or writes to, and its descriptor.
@interface MPSMatrix : NSObject {
    id<MTLBuffer> _data;
    MPSMatrixDescriptor *_matrixDescriptor;
    NSUInteger _rows;
    NSUInteger _columns;
    MPSDataType _dataType;
}

@property (nonatomic, readonly) id<MTLBuffer> data;
@property (nonatomic, readonly) MPSMatrixDescriptor *matrixDescriptor;
@property (nonatomic, readonly) NSUInteger rows;
@property (nonatomic, readonly) NSUInteger columns;
@property (nonatomic, readonly) MPSDataType dataType;

- (instancetype)initWithBuffer: (id<MTLBuffer>)buffer descriptor: (MPSMatrixDescriptor *)descriptor;

@end

// A matrix multiply, run as a Metal compute kernel: alpha * (left * right) + beta * result, with
// either source read transposed. The kernel is compiled by the device on the first encode and kept.
@interface MPSMatrixMultiplication : MPSKernel {
    BOOL _transposeLeft;
    BOOL _transposeRight;
    NSUInteger _resultRows;
    NSUInteger _resultColumns;
    NSUInteger _interiorColumns;
    double _alpha;
    double _beta;
    // the pipeline state of the kernel this object multiplies with, and the device it was built for;
    // both are made on the first encode and reused by every later one
    id<MTLComputePipelineState> _pipelineState;
    id<MTLDevice> _device;
    NSError* _pipelineError;
}

- (instancetype)initWithDevice: (id<MTLDevice>)device
                 transposeLeft: (BOOL)transposeLeft
                transposeRight: (BOOL)transposeRight
                    resultRows: (NSUInteger)resultRows
                 resultColumns: (NSUInteger)resultColumns
               interiorColumns: (NSUInteger)interiorColumns
                         alpha: (double)alpha
                          beta: (double)beta;

@property (nonatomic, readonly) BOOL transposeLeft;
@property (nonatomic, readonly) BOOL transposeRight;
@property (nonatomic, readonly) NSUInteger resultRows;
@property (nonatomic, readonly) NSUInteger resultColumns;
@property (nonatomic, readonly) NSUInteger interiorColumns;
@property (nonatomic, readonly) double alpha;
@property (nonatomic, readonly) double beta;

- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                  leftMatrix: (MPSMatrix *)leftMatrix
                 rightMatrix: (MPSMatrix *)rightMatrix
                resultMatrix: (MPSMatrix *)resultMatrix;

@end

#endif // _MPS_MPS_H_
