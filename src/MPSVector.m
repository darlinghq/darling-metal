// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSMatrixInternal.h"
#import "MPSTemporaryResources.h"

#if __OBJC2__

NSUInteger MPSVectorStorageLength(MPSVectorDescriptor *descriptor) {
    NSUInteger minimum = MPSPackedDataLength(descriptor.length, descriptor.dataType);
    NSUInteger elementBytes = MAX((descriptor.dataType & 0xffff) / 8, 1);
    if (!minimum || !descriptor.vectors || descriptor.vectorBytes < minimum || descriptor.vectorBytes % elementBytes) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS vector dimensions or stride"];
    }
    return MPSCheckedAdd(MPSCheckedMultiply(descriptor.vectors - 1, descriptor.vectorBytes), minimum);
}

@implementation MPSVectorDescriptor
+ (instancetype)vectorDescriptorWithLength:(NSUInteger)length dataType:(MPSDataType)dataType {
    return [self vectorDescriptorWithLength:length vectors:1 vectorBytes:[self vectorBytesForLength:length dataType:dataType]
                                   dataType:dataType];
}

+ (instancetype)vectorDescriptorWithLength:(NSUInteger)length vectors:(NSUInteger)vectors
                                vectorBytes:(NSUInteger)vectorBytes dataType:(MPSDataType)dataType {
    MPSVectorDescriptor *descriptor = [[[self alloc] init] autorelease];
    descriptor->_length = length;
    descriptor->_vectors = vectors;
    descriptor->_vectorBytes = vectorBytes;
    descriptor->_dataType = dataType;
    return descriptor;
}

+ (size_t)vectorBytesForLength:(NSUInteger)length dataType:(MPSDataType)dataType {
    return MPSRecommendedRowBytes(length, dataType);
}
@end

@interface MPSVector () {
    id<MTLBuffer> _data;
    id<MTLDevice> _allocationDevice;
    NSUInteger _allocationLength;
}
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device buffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset
                       descriptor:(MPSVectorDescriptor *)descriptor;
@end

@implementation MPSVector

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer descriptor:(MPSVectorDescriptor *)descriptor {
    return [self initWithBuffer:buffer offset:0 descriptor:descriptor];
}

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset descriptor:(MPSVectorDescriptor *)descriptor {
    return [self mpsInitWithDevice:buffer.device buffer:buffer offset:offset descriptor:descriptor];
}

- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device buffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset
                       descriptor:(MPSVectorDescriptor *)descriptor {
    NSUInteger size = MPSVectorStorageLength(descriptor);
    NSUInteger elementBytes = MAX((descriptor.dataType & 0xffff) / 8, 1);
    if (!device || (buffer && (offset > buffer.length || size > buffer.length - offset || offset % elementBytes))) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS vector buffer, offset or stride"];
    }
    if ((self = [super init])) {
        _data = [buffer retain];
        _allocationDevice = [device retain];
        _allocationLength = size;
        _offset = offset;
        _length = descriptor.length;
        _vectors = descriptor.vectors;
        _dataType = descriptor.dataType;
        _vectorBytes = descriptor.vectorBytes;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(MPSVectorDescriptor *)descriptor {
    return [self mpsInitWithDevice:device buffer:nil offset:0 descriptor:descriptor];
}

- (id<MTLDevice>)device {
    return _allocationDevice;
}

- (id<MTLBuffer>)data {
    @synchronized (self) {
        if (!_data) {
            _data = [_allocationDevice newBufferWithLength:_allocationLength options:MTLResourceStorageModeShared];
            if (!_data) {
                [NSException raise:NSGenericException format:@"Couldn't allocate an MPS vector buffer"];
            }
        }
        return _data;
    }
}

- (NSUInteger)resourceSize {
    @synchronized (self) {
        // QUIRK: the size of a wrapped buffer is that of the whole buffer. Undocumented; observed on macOS 27.3,
        // arm64 (tier 2). Test: mps_measured.
        return _data ? _data.allocatedSize : _allocationLength;
    }
}

- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    [self mpsCheckCommandBuffer:commandBuffer];
    @synchronized (self) {
        MPSSynchronizeResource(_data, commandBuffer);
    }
}

- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    if (commandBuffer.device != self.device) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS vector and command buffer must use the same device"];
    }
}

- (void)mpsConsumeRead {
}

- (void)mpsRelinquishBackingBuffer {
    [_data release];
    _data = nil;
}

- (void)dealloc {
    [_data release];
    [_allocationDevice release];
    [super dealloc];
}
@end

static void prefetchBuffers(id<MTLCommandBuffer> commandBuffer, NSArray *descriptors, NSUInteger (*length)(id)) {
    NSMutableArray *leases = [NSMutableArray arrayWithCapacity:descriptors.count];
    @try {
        for (id descriptor in descriptors) {
            [leases addObject:MPSAcquireTemporaryBuffer(commandBuffer, length(descriptor))];
        }
    } @catch (NSException *exception) {
        if (![exception.name isEqualToString:NSGenericException]) {
            @throw;
        }
    } @finally {
        for (MPSTemporaryResource *lease in leases) {
            lease.readCount = 0;
        }
    }
}

static NSUInteger matrixLength(id descriptor) {
    return MPSMatrixStorageLength(descriptor);
}

static NSUInteger vectorLength(id descriptor) {
    return MPSVectorStorageLength(descriptor);
}

@interface MPSTemporaryMatrix () {
    MPSTemporaryResource *_lease;
}
- (instancetype)initWithLease:(MPSTemporaryResource *)lease descriptor:(MPSMatrixDescriptor *)descriptor;
@end

@implementation MPSTemporaryMatrix
+ (instancetype)temporaryMatrixWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                matrixDescriptor:(MPSMatrixDescriptor *)descriptor {
    MPSTemporaryResource *lease = MPSAcquireTemporaryBuffer(commandBuffer, MPSMatrixStorageLength(descriptor));
    MPSTemporaryMatrix *matrix = [[[self alloc] initWithLease:lease descriptor:descriptor] autorelease];
    MPSKeepUntilCompleted(commandBuffer, matrix);
    return matrix;
}

+ (void)prefetchStorageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                   matrixDescriptorList:(NSArray<MPSMatrixDescriptor *> *)descriptorList {
    prefetchBuffers(commandBuffer, descriptorList, matrixLength);
}

- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(MPSMatrixDescriptor *)descriptor {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"An MPSTemporaryMatrix requires a command buffer"];
    return nil;
}

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset descriptor:(MPSMatrixDescriptor *)descriptor {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"An MPSTemporaryMatrix requires a command buffer"];
    return nil;
}

- (instancetype)initWithLease:(MPSTemporaryResource *)lease descriptor:(MPSMatrixDescriptor *)descriptor {
    if ((self = [super initWithBuffer:(id<MTLBuffer>)lease.resource offset:0 descriptor:descriptor])) {
        _lease = [lease retain];
        [self mpsRelinquishBackingBuffer];
    }
    return self;
}

- (id<MTLBuffer>)data {
    return (id<MTLBuffer>)_lease.resource;
}

- (NSUInteger)resourceSize {
    return _lease.resource.allocatedSize;
}

- (NSUInteger)readCount {
    return _lease.readCount;
}

- (void)setReadCount:(NSUInteger)readCount {
    _lease.readCount = readCount;
}

- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    [_lease checkCommandBuffer:commandBuffer];
}

- (void)mpsConsumeRead {
    self.readCount = MPSAdjustReadCount(self.readCount, -1);
}

- (void)dealloc {
    [_lease release];
    [super dealloc];
}
@end

@interface MPSTemporaryVector () {
    MPSTemporaryResource *_lease;
}
- (instancetype)initWithLease:(MPSTemporaryResource *)lease descriptor:(MPSVectorDescriptor *)descriptor;
@end

@implementation MPSTemporaryVector
+ (instancetype)temporaryVectorWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                       descriptor:(MPSVectorDescriptor *)descriptor {
    MPSTemporaryResource *lease = MPSAcquireTemporaryBuffer(commandBuffer, MPSVectorStorageLength(descriptor));
    MPSTemporaryVector *vector = [[[self alloc] initWithLease:lease descriptor:descriptor] autorelease];
    MPSKeepUntilCompleted(commandBuffer, vector);
    return vector;
}

+ (void)prefetchStorageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                         descriptorList:(NSArray<MPSVectorDescriptor *> *)descriptorList {
    prefetchBuffers(commandBuffer, descriptorList, vectorLength);
}

- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(MPSVectorDescriptor *)descriptor {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"An MPSTemporaryVector requires a command buffer"];
    return nil;
}

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset descriptor:(MPSVectorDescriptor *)descriptor {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"An MPSTemporaryVector requires a command buffer"];
    return nil;
}

- (instancetype)initWithLease:(MPSTemporaryResource *)lease descriptor:(MPSVectorDescriptor *)descriptor {
    if ((self = [super initWithBuffer:(id<MTLBuffer>)lease.resource offset:0 descriptor:descriptor])) {
        _lease = [lease retain];
        [self mpsRelinquishBackingBuffer];
    }
    return self;
}

- (id<MTLBuffer>)data {
    return (id<MTLBuffer>)_lease.resource;
}

- (NSUInteger)resourceSize {
    return _lease.resource.allocatedSize;
}

- (NSUInteger)readCount {
    return _lease.readCount;
}

- (void)setReadCount:(NSUInteger)readCount {
    _lease.readCount = readCount;
}

- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    [_lease checkCommandBuffer:commandBuffer];
}

- (void)mpsConsumeRead {
    self.readCount = MPSAdjustReadCount(self.readCount, -1);
}

- (void)dealloc {
    [_lease release];
    [super dealloc];
}
@end

#else
#import <Metal/stubs.h>
@implementation MPSVectorDescriptor
MTL_UNSUPPORTED_CLASS
@end
@implementation MPSVector
MTL_UNSUPPORTED_CLASS
@end
@implementation MPSTemporaryMatrix
MTL_UNSUPPORTED_CLASS
@end
@implementation MPSTemporaryVector
MTL_UNSUPPORTED_CLASS
@end
#endif
