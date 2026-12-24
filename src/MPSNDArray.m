// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MPSNDArray over a Metal buffer. The array's elements are packed in the buffer, dimension 0
// innermost, from the array's offset on. readBytes/writeBytes copy between that storage and caller
// memory laid out with the caller's strides; the buffer is read and written through its contents,
// so the array lives in CPU-visible (shared) memory.

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <string.h>

enum { kMaxDimensions = 16 };

// Bytes per element; element types narrower than a byte are counted as one byte, which is how the
// packed byte size below rounds them too.
static size_t elementSize(MPSDataType dataType)
{
    size_t bits = dataType & 0xffff;
    return bits < 8 ? 1 : bits / 8;
}

@implementation MPSNDArrayDescriptor

@synthesize dataType = _dataType;
@synthesize preferPackedRows = _preferPackedRows;

- (instancetype)init
{
    self = [super init];
    if (self == nil)
        return nil;
    _dataType = MPSDataTypeFloat32;
    _numberOfDimensions = 1;
    for (NSUInteger i = 0; i < kMaxDimensions; i++)
        _lengths[i] = 1;
    return self;
}

+ (instancetype)descriptorWithDataType:(MPSDataType)dataType
                        dimensionCount:(NSUInteger)numberOfDimensions
                        dimensionSizes:(NSUInteger *)dimensionSizes
{
    if (numberOfDimensions == 0 || numberOfDimensions > kMaxDimensions || dimensionSizes == NULL)
        return nil;
    MPSNDArrayDescriptor *descriptor = [[[self alloc] init] autorelease];
    descriptor->_dataType = dataType;
    [descriptor reshapeWithDimensionCount:numberOfDimensions dimensionSizes:dimensionSizes];
    return descriptor;
}

+ (instancetype)descriptorWithDataType:(MPSDataType)dataType
                                 shape:(MPSShape *)shape
{
    NSUInteger count = shape.count;
    if (count == 0 || count > kMaxDimensions)
        return nil;
    MPSNDArrayDescriptor *descriptor = [[[self alloc] init] autorelease];
    descriptor->_dataType = dataType;
    [descriptor reshapeWithShape:shape];
    return descriptor;
}

- (id)copyWithZone:(NSZone *)zone
{
    MPSNDArrayDescriptor *copy = [[[self class] allocWithZone:zone] init];
    copy->_dataType = _dataType;
    copy->_numberOfDimensions = _numberOfDimensions;
    copy->_preferPackedRows = _preferPackedRows;
    memcpy(copy->_lengths, _lengths, sizeof(_lengths));
    return copy;
}

- (NSUInteger)numberOfDimensions
{
    return _numberOfDimensions;
}

// Dimensions added at the top have length 1, and the ones dropped are forgotten.
- (void)setNumberOfDimensions:(NSUInteger)numberOfDimensions
{
    if (numberOfDimensions == 0 || numberOfDimensions > kMaxDimensions)
        return;
    for (NSUInteger i = _numberOfDimensions; i < numberOfDimensions; i++)
        _lengths[i] = 1;
    _numberOfDimensions = numberOfDimensions;
}

- (NSUInteger)lengthOfDimension:(NSUInteger)dimensionIndex
{
    // dimensions past the last one have length 1, as a tensor of lower rank broadcasts
    return dimensionIndex < _numberOfDimensions ? _lengths[dimensionIndex] : 1;
}

- (MPSShape *)getShape
{
    NSMutableArray<NSNumber *> *shape = [NSMutableArray arrayWithCapacity:_numberOfDimensions];
    for (NSUInteger i = _numberOfDimensions; i > 0; i--)
        [shape addObject:@(_lengths[i - 1])];
    return shape;
}

- (void)reshapeWithDimensionCount:(NSUInteger)numberOfDimensions
                   dimensionSizes:(NSUInteger *)dimensionSizes
{
    if (numberOfDimensions == 0 || numberOfDimensions > kMaxDimensions || dimensionSizes == NULL)
        return;
    for (NSUInteger i = 0; i < kMaxDimensions; i++)
        _lengths[i] = i < numberOfDimensions ? dimensionSizes[i] : 1;
    _numberOfDimensions = numberOfDimensions;
}

- (void)reshapeWithShape:(MPSShape *)shape
{
    NSUInteger count = shape.count;
    if (count == 0 || count > kMaxDimensions)
        return;
    NSUInteger sizes[kMaxDimensions];
    for (NSUInteger i = 0; i < count; i++)
        sizes[i] = [shape[count - 1 - i] unsignedIntegerValue];
    [self reshapeWithDimensionCount:count dimensionSizes:sizes];
}

@end

@implementation MPSNDArray

@synthesize label = _label;
@synthesize device = _device;

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer
                        offset:(NSUInteger)offset
                    descriptor:(MPSNDArrayDescriptor *)descriptor
{
    self = [super init];
    if (self == nil)
        return nil;
    if (buffer == nil || descriptor == nil) {
        [self release];
        return nil;
    }
    _descriptor = [descriptor copy];
    NSUInteger needed = 0;
    if (![self packedLength:&needed] || offset > buffer.length || buffer.length - offset < needed) {
        [self release];
        return nil;
    }
    _buffer = [buffer retain];
    _offset = offset;
    _userBuffer = YES;
    _device = [buffer.device retain];
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
                    descriptor:(MPSNDArrayDescriptor *)descriptor
{
    self = [super init];
    if (self == nil)
        return nil;
    if (device == nil || descriptor == nil) {
        [self release];
        return nil;
    }
    _descriptor = [descriptor copy];
    NSUInteger length = 0;
    if (![self packedLength:&length]) {
        [self release];
        return nil;
    }
    _device = [device retain];
    _buffer = [device newBufferWithLength:length ? length : 1 options:MTLResourceStorageModeShared];
    if (_buffer == nil) {
        [self release];
        return nil;
    }
    return self;
}

// A one-element float32 array holding the value.
- (instancetype)initWithDevice:(id<MTLDevice>)device
                        scalar:(double)value
{
    NSUInteger one = 1;
    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32
                                                                     dimensionCount:1
                                                                     dimensionSizes:&one];
    self = [self initWithDevice:device descriptor:descriptor];
    if (self != nil) {
        float f = (float)value;
        [self writeBytes:&f strideBytes:NULL];
    }
    return self;
}

- (void)dealloc
{
    [_device release];
    [_descriptor release];
    [_buffer release];
    [_label release];
    [super dealloc];
}

- (BOOL)packedLength:(NSUInteger *)outLength
{
    uint64_t count = 1;
    for (NSUInteger i = 0; i < _descriptor.numberOfDimensions; i++) {
        if (__builtin_mul_overflow(count, (uint64_t)[_descriptor lengthOfDimension:i], &count))
            return NO;
    }
    size_t bits = _descriptor.dataType & 0xffff;
    if (bits == 0)
        return NO;
    uint64_t bytes;
    if (bits < 8) {
        if (__builtin_mul_overflow(count, (uint64_t)bits, &bytes))
            return NO;
        bytes = (bytes + 7) / 8;
    } else if (__builtin_mul_overflow(count, (uint64_t)(bits / 8), &bytes)) {
        return NO;
    }
    if (bytes > NSUIntegerMax)
        return NO;
    *outLength = (NSUInteger)bytes;
    return YES;
}

- (MPSDataType)dataType
{
    return _descriptor.dataType;
}

- (size_t)dataTypeSize
{
    return elementSize(_descriptor.dataType);
}

- (NSUInteger)numberOfDimensions
{
    return _descriptor.numberOfDimensions;
}

- (MPSNDArray *)parent
{
    return nil;
}

- (NSUInteger)lengthOfDimension:(NSUInteger)dimensionIndex
{
    return [_descriptor lengthOfDimension:dimensionIndex];
}

- (MPSNDArrayDescriptor *)descriptor
{
    return [[_descriptor copy] autorelease];
}

- (NSUInteger)resourceSize
{
    return _buffer.length;
}

- (id<MTLBuffer>)userBuffer
{
    return _userBuffer ? _buffer : nil;
}

// Copies every element between the packed storage and caller memory. strides[d] is the distance in
// bytes between neighbours along dimension d of the caller's memory; with no strides the caller's
// memory is packed too.
- (void)copyWithCallerMemory:(uint8_t *)caller strides:(const NSInteger *)strides toCaller:(BOOL)toCaller
{
    uint8_t *storage = (uint8_t *)[_buffer contents];
    if (storage == NULL || caller == NULL)
        return;
    storage += _offset;

    NSUInteger rank = _descriptor.numberOfDimensions;
    size_t size = elementSize(_descriptor.dataType);
    NSUInteger lengths[kMaxDimensions];
    NSInteger callerStrides[kMaxDimensions];
    NSUInteger count = 1;
    NSInteger packed = (NSInteger)size;
    for (NSUInteger d = 0; d < rank; d++) {
        lengths[d] = [_descriptor lengthOfDimension:d];
        callerStrides[d] = strides != NULL ? strides[d] : packed;
        packed *= (NSInteger)lengths[d];
        count *= lengths[d];
    }
    if (count == 0)
        return;

    if (strides == NULL || (_descriptor.dataType & 0xffff) < 8) {
        NSUInteger length = 0;
        if ([self packedLength:&length]) {
            if (toCaller)
                memcpy(caller, storage, length);
            else
                memcpy(storage, caller, length);
        }
        return;
    }

    NSUInteger index[kMaxDimensions] = { 0 };
    for (NSUInteger n = 0; n < count; n++) {
        NSInteger offset = 0;
        for (NSUInteger d = 0; d < rank; d++)
            offset += (NSInteger)index[d] * callerStrides[d];
        if (toCaller)
            memcpy(caller + offset, storage + n * size, size);
        else
            memcpy(storage + n * size, caller + offset, size);
        for (NSUInteger d = 0; d < rank; d++) {
            if (++index[d] < lengths[d])
                break;
            index[d] = 0;
        }
    }
}

- (void)readBytes:(void *)buffer strideBytes:(NSInteger *)strideBytesPerDimension
{
    [self copyWithCallerMemory:(uint8_t *)buffer strides:strideBytesPerDimension toCaller:YES];
}

- (void)writeBytes:(void *)buffer strideBytes:(NSInteger *)strideBytesPerDimension
{
    [self copyWithCallerMemory:(uint8_t *)buffer strides:strideBytesPerDimension toCaller:NO];
}

// The storage is shared between the CPU and the GPU, so there is nothing to copy back.
- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
{
    (void)commandBuffer;
}

@end
