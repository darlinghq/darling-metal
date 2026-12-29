// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import "MPSMatrixInternal.h"
#import "MPSTemporaryResources.h"
#if __OBJC2__

NSUInteger MPSPackedDataLength(NSUInteger count, MPSDataType dataType) {
    NSUInteger bits = dataType & 0xffff;
    if (!bits) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS element data type"];
    }
    if (bits < 8) {
        NSUInteger tail = MPSCheckedMultiply(count % 8, bits);
        return MPSCheckedAdd(MPSCheckedMultiply(count / 8, bits), (tail + 7) / 8);
    }
    return MPSCheckedMultiply(count, bits / 8);
}

NSUInteger MPSAlignedDataLength(NSUInteger count, MPSDataType dataType) {
    // GUESS: The documentation is silent on recommended alignment. Round to 16 bytes for vector loads.
    return MPSCheckedAdd(MPSPackedDataLength(count, dataType), 15) & ~(NSUInteger)15;
}

NSUInteger MPSRecommendedRowBytes(NSUInteger count, MPSDataType dataType) {
    // QUIRK: one element is not padded; longer rows are rounded up to 16 bytes, rows of bytes to 4. Undocumented;
    // observed on macOS 27.3, arm64 (tier 2). Test: mps_matrix_kernels.
    NSUInteger packed = MPSPackedDataLength(count, dataType), element = MPSPackedDataLength(1, dataType);
    if (count == 1) return packed;
    NSUInteger alignment = element == 1 ? 4 : 16;
    return MPSCheckedAdd(packed, alignment - 1) & ~(alignment - 1);
}

NSUInteger MPSMatrixStorageLength(MPSMatrixDescriptor *descriptor) {
    NSUInteger rows = descriptor.rows;
    NSUInteger rowBytes = descriptor.rowBytes;
    NSUInteger matrices = descriptor.matrices;
    NSUInteger matrixBytes = descriptor.matrixBytes;
    NSUInteger minimumRow = MPSPackedDataLength(descriptor.columns, descriptor.dataType);
    NSUInteger elementBytes = MAX((descriptor.dataType & 0xffff) / 8, 1);
    if (!rows || !minimumRow || !matrices || rowBytes < minimumRow || rowBytes % elementBytes) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS matrix dimensions or row stride"];
    }
    NSUInteger used = MPSCheckedAdd(MPSCheckedMultiply(rows - 1, rowBytes), minimumRow);
    if (matrixBytes < MPSCheckedMultiply(rows, rowBytes) || matrixBytes % rowBytes) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS matrix batch stride overlaps its rows"];
    }
    return MPSCheckedAdd(MPSCheckedMultiply(matrices - 1, matrixBytes), used);
}

#endif

@implementation MPSMatrixDescriptor

@synthesize rows = _rows;
@synthesize columns = _columns;
@synthesize rowBytes = _rowBytes;
@synthesize dataType = _dataType;
@synthesize matrices = _matrices;

+ (instancetype)matrixDescriptorWithRows:(NSUInteger)rows columns:(NSUInteger)columns rowBytes:(NSUInteger)rowBytes
                                dataType:(MPSDataType)dataType {
    return [self matrixDescriptorWithRows:rows columns:columns matrices:1 rowBytes:rowBytes matrixBytes:0 dataType:dataType];
}

+ (instancetype)matrixDescriptorWithDimensions:(NSUInteger)rows columns:(NSUInteger)columns rowBytes:(NSUInteger)rowBytes
                                      dataType:(MPSDataType)dataType {
    return [self matrixDescriptorWithRows:rows columns:columns rowBytes:rowBytes dataType:dataType];
}

+ (instancetype)matrixDescriptorWithRows:(NSUInteger)rows columns:(NSUInteger)columns matrices:(NSUInteger)matrices
                                rowBytes:(NSUInteger)rowBytes matrixBytes:(NSUInteger)matrixBytes dataType:(MPSDataType)dataType {
    MPSMatrixDescriptor *descriptor = [[[self alloc] init] autorelease];
    descriptor->_rows = rows;
    descriptor->_columns = columns;
    descriptor->_matrices = matrices;
    descriptor->_rowBytes = rowBytes;
    descriptor->_matrixBytes = matrixBytes;
    descriptor->_dataType = dataType;
    return descriptor;
}

- (NSUInteger)matrixBytes {
    if (_matrixBytes) {
        return _matrixBytes;
    }
    NSUInteger stride;
    if (__builtin_mul_overflow(_rows, _rowBytes, &stride)) {
        [NSException raise:NSInvalidArgumentException format:@"MPS matrix stride overflows NSUInteger"];
    }
    return stride;
}

+ (size_t)rowBytesForColumns:(NSUInteger)columns dataType:(MPSDataType)dataType {
#if __OBJC2__
    return MPSRecommendedRowBytes(columns, dataType);
#else
    [NSException raise:NSGenericException format:@"MPS matrix storage requires a 64-bit Metal device"];
    return 0;
#endif
}

+ (size_t)rowBytesFromColumns:(NSUInteger)columns dataType:(MPSDataType)dataType {
    return [self rowBytesForColumns:columns dataType:dataType];
}
@end

#if __OBJC2__
@interface MPSMatrix () {
    id<MTLDevice> _allocationDevice;
    NSUInteger _allocationLength;
}
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device buffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset
                       descriptor:(MPSMatrixDescriptor *)descriptor;
@end
#endif

@implementation MPSMatrix

#if !__OBJC2__
@synthesize data = _data;
#endif
@synthesize matrixDescriptor = _matrixDescriptor;
@synthesize rows = _rows;
@synthesize columns = _columns;
@synthesize dataType = _dataType;
@synthesize offset = _offset;

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer descriptor:(MPSMatrixDescriptor *)descriptor {
    return [self initWithBuffer:buffer offset:0 descriptor:descriptor];
}

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset descriptor:(MPSMatrixDescriptor *)descriptor {
#if __OBJC2__
    return [self mpsInitWithDevice:buffer.device buffer:buffer offset:offset descriptor:descriptor];
#else
    [self release];
    [NSException raise:NSGenericException format:@"MPS matrix storage requires a 64-bit Metal device"];
    return nil;
#endif
}

#if __OBJC2__
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device buffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset
                       descriptor:(MPSMatrixDescriptor *)descriptor {
    NSUInteger length = MPSMatrixStorageLength(descriptor);
    NSUInteger elementBytes = MAX((descriptor.dataType & 0xffff) / 8, 1);
    if (!device || (buffer && (offset > buffer.length || length > buffer.length - offset || offset % elementBytes))) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS matrix buffer, offset or strides"];
    }
    if ((self = [super init])) {
        _data = [buffer retain];
        _allocationDevice = [device retain];
        _allocationLength = length;
        _offset = offset;
        _matrixDescriptor = [[MPSMatrixDescriptor matrixDescriptorWithRows:descriptor.rows columns:descriptor.columns
            matrices:descriptor.matrices rowBytes:descriptor.rowBytes matrixBytes:descriptor.matrixBytes dataType:descriptor.dataType] retain];
        _rows = descriptor.rows;
        _columns = descriptor.columns;
        _dataType = descriptor.dataType;
    }
    return self;
}

- (id<MTLBuffer>)data {
    @synchronized (self) {
        if (!_data) {
            _data = [_allocationDevice newBufferWithLength:_allocationLength options:MTLResourceStorageModeShared];
            if (!_data) {
                [NSException raise:NSGenericException format:@"Couldn't allocate an MPS matrix buffer"];
            }
        }
        return _data;
    }
}
#endif

- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(MPSMatrixDescriptor *)descriptor {
#if __OBJC2__
    return [self mpsInitWithDevice:device buffer:nil offset:0 descriptor:descriptor];
#else
    [self release];
    [NSException raise:NSGenericException format:@"MPS matrix storage requires a 64-bit Metal device"];
    return nil;
#endif
}

- (id<MTLDevice>)device {
#if __OBJC2__
    return _allocationDevice;
#else
    return self.data.device;
#endif
}

- (NSUInteger)rowBytes {
    return _matrixDescriptor.rowBytes;
}

- (NSUInteger)matrices {
    return _matrixDescriptor.matrices;
}

- (NSUInteger)matrixBytes {
    return _matrixDescriptor.matrixBytes;
}

- (NSUInteger)resourceSize {
#if __OBJC2__
    @synchronized (self) {
        // QUIRK: the size of a wrapped buffer is that of the whole buffer. Undocumented; observed on macOS 27.3,
        // arm64 (tier 2). Test: mps_measured.
        return _data ? _data.allocatedSize : _allocationLength;
    }
#else
    return self.data.allocatedSize;
#endif
}

- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
#if __OBJC2__
    [self mpsCheckCommandBuffer:commandBuffer];
    @synchronized (self) {
        MPSSynchronizeResource(_data, commandBuffer);
    }
#endif
}

#if __OBJC2__
- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    if (commandBuffer.device != self.device) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS matrix and command buffer must use the same device"];
    }
}

- (void)mpsConsumeRead {
}

- (void)mpsRelinquishBackingBuffer {
    [_data release];
    _data = nil;
}
#endif

- (void)dealloc {
    [_data release];
    [_matrixDescriptor release];
#if __OBJC2__
    [_allocationDevice release];
#endif
    [super dealloc];
}
@end
