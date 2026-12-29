// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import "MPSNDArrayInternal.h"
#import "MPSNDArrayKernelInternal.h"
#import "MPSTemporaryResources.h"
#include <stdarg.h>
#include <string.h>

enum { kMaxDimensions = MPSNDArrayMaxDimensions };

// without ivars here: the fragile 32-bit runtime takes them in the public @interface only
@interface MPSNDArrayDescriptor ()
- (instancetype)initWithType:(MPSDataType)type rank:(NSUInteger)rank lengths:(const NSUInteger *)lengths;
- (MPSNDArrayLayout)mpsStorageLayoutWithPackedRows:(BOOL)packed;
- (MPSNDArrayLayout)mpsViewOfLayout:(MPSNDArrayLayout)layout;
@end

static NSUInteger elementBits(MPSDataType type) {
    NSUInteger bits = type & 0xffff;
    if (!bits || bits > 64 || (bits & (bits - 1))) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPSNDArray element data type"];
    }
    return bits;
}

static NSUInteger bytesForBits(NSUInteger bits) {
    return bits / 8 + (bits % 8 != 0);
}

static NSUInteger elementCount(MPSNDArrayLayout layout) {
    NSUInteger count = 1;
    for (NSUInteger dimension = 0; dimension < layout.rank; dimension++) {
        count = MPSCheckedMultiply(count, layout.lengths[dimension]);
    }
    return count;
}

static NSUInteger endBit(MPSNDArrayLayout layout, NSUInteger bits) {
    if (!elementCount(layout)) {
        return layout.bitOffset;
    }
    NSUInteger last = layout.bitOffset;
    for (NSUInteger dimension = 0; dimension < layout.rank; dimension++) {
        last = MPSCheckedAdd(last, MPSCheckedMultiply(layout.strides[dimension], layout.lengths[dimension] - 1));
    }
    return MPSCheckedAdd(last, bits);
}

BOOL MPSNDArrayPackKernelLayout(MPSNDArrayKernelLayout *output, MPSNDArrayLayout layout,
                                NSUInteger width, NSUInteger bufferLength) {
    NSUInteger alignment = MIN(width, 8);
    if (!alignment || layout.bitOffset % alignment || bytesForBits(endBit(layout, width)) > bufferLength) {
        return NO;
    }
    output->rank = (uint32_t)layout.rank;
    output->offset = layout.bitOffset;
    for (NSUInteger d = 0; d < layout.rank; d++) {
        if (layout.lengths[d] > INT32_MAX || layout.strides[d] % alignment) {
            return NO;
        }
        output->lengths[d] = (uint32_t)layout.lengths[d];
        output->strides[d] = layout.strides[d];
    }
    return YES;
}

static BOOL isPacked(MPSNDArrayLayout layout, NSUInteger bits) {
    for (NSUInteger dimension = 0; dimension < layout.rank; dimension++) {
        if (layout.lengths[dimension] > 1 && layout.strides[dimension] != bits) {
            return NO;
        }
        bits = MPSCheckedMultiply(bits, layout.lengths[dimension]);
    }
    return YES;
}

@implementation MPSNDArrayDescriptor

@synthesize dataType = _dataType;
@synthesize preferPackedRows = _preferPackedRows;

- (instancetype)initWithType:(MPSDataType)type rank:(NSUInteger)rank lengths:(const NSUInteger *)lengths {
    if ((self = [super init])) {
        _dataType = type;
        [self reshapeWithDimensionCount:rank dimensionSizes:(NSUInteger *)lengths];
    }
    return self;
}

+ (instancetype)descriptorWithDataType:(MPSDataType)type dimensionCount:(NSUInteger)rank dimensionSizes:(NSUInteger *)sizes {
    return [[[self alloc] initWithType:type rank:rank lengths:sizes] autorelease];
}

+ (instancetype)descriptorWithDataType:(MPSDataType)type shape:(MPSShape *)shape {
    if (shape.count > kMaxDimensions) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray supports at most %u dimensions", kMaxDimensions];
    }
    NSUInteger sizes[kMaxDimensions];
    for (NSUInteger index = 0; index < shape.count; index++) {
        sizes[index] = [shape[shape.count - 1 - index] unsignedIntegerValue];
    }
    return [self descriptorWithDataType:type dimensionCount:shape.count dimensionSizes:sizes];
}

+ (instancetype)descriptorWithDataType:(MPSDataType)type dimensionSizes:(NSUInteger)dimension0, ... {
    NSUInteger sizes[kMaxDimensions];
    NSUInteger rank = 0;
    va_list args;
    va_start(args, dimension0);
    for (NSUInteger length = dimension0; length; length = va_arg(args, NSUInteger)) {
        if (rank == kMaxDimensions) {
            va_end(args);
            [NSException raise:NSInvalidArgumentException format:@"MPSNDArray supports at most %u dimensions", kMaxDimensions];
        }
        sizes[rank++] = length;
    }
    va_end(args);
    return [self descriptorWithDataType:type dimensionCount:rank dimensionSizes:sizes];
}

- (id)copyWithZone:(NSZone *)zone {
    MPSNDArrayDescriptor *copy = [[[self class] allocWithZone:zone] initWithType:_dataType rank:_numberOfDimensions lengths:_lengths];
    copy->_preferPackedRows = _preferPackedRows;
    memcpy(copy->_starts, _starts, sizeof(_starts));
    memcpy(copy->_sliceLengths, _sliceLengths, sizeof(_sliceLengths));
    copy->_order = _order;
    return copy;
}

- (NSUInteger)numberOfDimensions {
    return _numberOfDimensions;
}

- (void)setNumberOfDimensions:(NSUInteger)rank {
    if (rank > kMaxDimensions) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray supports at most %u dimensions", kMaxDimensions];
    }
    if (rank < _numberOfDimensions) {
        NSUInteger lengths[kMaxDimensions];
        for (NSUInteger dimension = 0; dimension < rank; dimension++) {
            lengths[dimension] = [self lengthOfDimension:dimension];
        }
        [self reshapeWithDimensionCount:rank dimensionSizes:lengths];
    } else {
        _numberOfDimensions = rank;
    }
}

- (NSUInteger)lengthOfDimension:(NSUInteger)dimension {
    return dimension < _numberOfDimensions ? _sliceLengths[_order[dimension]] : 1;
}

- (MPSDimensionSlice)sliceRangeForDimension:(NSUInteger)dimension {
    if (dimension >= _numberOfDimensions) {
        return (MPSDimensionSlice){0, 1};
    }
    NSUInteger axis = _order[dimension];
    return (MPSDimensionSlice){_starts[axis], _sliceLengths[axis]};
}

- (void)sliceDimension:(NSUInteger)dimension withSubrange:(MPSDimensionSlice)range {
    if (dimension >= _numberOfDimensions) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray dimension is outside its rank"];
    }
    MPSDimensionSlice current = [self sliceRangeForDimension:dimension];
    if (range.start > current.length || range.length > current.length - range.start) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray slice is outside its dimension"];
    }
    NSUInteger axis = _order[dimension];
    _starts[axis] += range.start;
    _sliceLengths[axis] = range.length;
}

- (void)transposeDimension:(NSUInteger)first withDimension:(NSUInteger)second {
    if (first >= _numberOfDimensions || second >= _numberOfDimensions) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray transpose dimension is outside its rank"];
    }
    unsigned char axis = _order[first];
    _order[first] = _order[second];
    _order[second] = axis;
}

- (void)permuteWithDimensionOrder:(NSUInteger *)order {
    unsigned used = 0;
    vector_uchar16 result = _order;
    for (NSUInteger dimension = 0; dimension < _numberOfDimensions; dimension++) {
        NSUInteger axis = order[dimension];
        if (axis >= _numberOfDimensions || (used & (1U << axis))) {
            [NSException raise:NSInvalidArgumentException format:@"Invalid MPSNDArray dimension permutation"];
        }
        used |= 1U << axis;
        result[axis] = _order[dimension];
    }
    _order = result;
}

- (vector_uchar16)dimensionOrder {
    return _order;
}

- (MPSShape *)getShape {
    NSMutableArray *shape = [NSMutableArray arrayWithCapacity:_numberOfDimensions];
    for (NSUInteger dimension = _numberOfDimensions; dimension > 0; dimension--) {
        [shape addObject:@([self lengthOfDimension:dimension - 1])];
    }
    return shape;
}

- (void)reshapeWithDimensionCount:(NSUInteger)rank dimensionSizes:(NSUInteger *)sizes {
    if (rank > kMaxDimensions || (rank && !sizes)) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPSNDArray dimension count or sizes"];
    }
    NSUInteger count = 1;
    for (NSUInteger dimension = 0; dimension < rank; dimension++) {
        count = MPSCheckedMultiply(count, sizes[dimension]);
        if (count >= (1UL << 31)) {
            [NSException raise:NSInvalidArgumentException format:@"An MPSNDArray must have fewer than 2^31 elements"];
        }
    }
    for (NSUInteger dimension = 0; dimension < kMaxDimensions; dimension++) {
        _lengths[dimension] = dimension < rank ? sizes[dimension] : 1;
        _sliceLengths[dimension] = _lengths[dimension];
        _starts[dimension] = 0;
        _order[dimension] = (unsigned char)dimension;
    }
    _numberOfDimensions = rank;
}

- (void)reshapeWithShape:(MPSShape *)shape {
    if (shape.count > kMaxDimensions) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray supports at most %u dimensions", kMaxDimensions];
    }
    NSUInteger sizes[kMaxDimensions];
    for (NSUInteger dimension = 0; dimension < shape.count; dimension++) {
        sizes[dimension] = [shape[shape.count - 1 - dimension] unsignedIntegerValue];
    }
    [self reshapeWithDimensionCount:shape.count dimensionSizes:sizes];
}

- (MPSNDArrayLayout)mpsStorageLayoutWithPackedRows:(BOOL)packed {
    MPSNDArrayLayout layout = {.rank = _numberOfDimensions};
    NSUInteger stride = elementBits(_dataType);
    for (NSUInteger dimension = 0; dimension < layout.rank; dimension++) {
        layout.lengths[dimension] = _lengths[dimension];
        layout.strides[dimension] = stride;
        stride = MPSCheckedMultiply(stride, _lengths[dimension]);
        if (dimension == 0 && !packed) {
            stride = MPSCheckedAdd(stride, 127) & ~(NSUInteger)127;
        }
    }
    return layout;
}

- (MPSNDArrayLayout)mpsViewOfLayout:(MPSNDArrayLayout)layout {
    MPSNDArrayLayout view = {.rank = _numberOfDimensions, .bitOffset = layout.bitOffset};
    for (NSUInteger dimension = 0; dimension < view.rank; dimension++) {
        NSUInteger axis = _order[dimension];
        view.lengths[dimension] = _sliceLengths[axis];
        view.strides[dimension] = layout.strides[axis];
        view.bitOffset = MPSCheckedAdd(view.bitOffset, MPSCheckedMultiply(_starts[axis], view.strides[dimension]));
    }
    return view;
}
@end

// the descriptor needs no device, so 32-bit programs have it too
#if __OBJC2__
@interface MPSNDArray () {
    MPSNDArrayLayout _layout;
    MPSNDArray *_parent;
}
- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer descriptor:(MPSNDArrayDescriptor *)descriptor
                          layout:(MPSNDArrayLayout)layout userBuffer:(BOOL)userBuffer parent:(MPSNDArray *)parent;
- (void)mpsRelinquishBackingBuffer;
@end

@interface MPSTemporaryNDArray () {
    MPSTemporaryResource *_lease;
    MPSTemporaryNDArray *_aliasOwner;
    NSUInteger _aliasReadCount;
    NSUInteger _viewReads;
}
- (instancetype)initWithLease:(MPSTemporaryResource *)lease descriptor:(MPSNDArrayDescriptor *)descriptor
                       layout:(MPSNDArrayLayout)layout;
- (instancetype)initWithAliasOwner:(MPSTemporaryNDArray *)owner source:(MPSNDArray *)source
                        descriptor:(MPSNDArrayDescriptor *)descriptor layout:(MPSNDArrayLayout)layout;
@end

@interface MPSDefaultNDArrayAllocator : NSObject <MPSNDArrayAllocator> {
    BOOL _temporary;
}
- (instancetype)initWithTemporary:(BOOL)temporary;
@end

@implementation MPSDefaultNDArrayAllocator
- (instancetype)initWithTemporary:(BOOL)temporary {
    if ((self = [super init])) {
        _temporary = temporary;
    }
    return self;
}

- (MPSNDArray *)arrayForCommandBuffer:(id<MTLCommandBuffer>)cmdBuf
                     arrayDescriptor:(MPSNDArrayDescriptor *)descriptor kernel:(MPSKernel *)kernel {
    return _temporary ? [MPSTemporaryNDArray temporaryNDArrayWithCommandBuffer:cmdBuf descriptor:descriptor] :
        [[[MPSNDArray alloc] initWithDevice:cmdBuf.device descriptor:descriptor] autorelease];
}
@end

static id<MPSNDArrayAllocator> defaultArrayAllocator(BOOL temporary) {
    static MPSDefaultNDArrayAllocator *allocators[2];
    @synchronized ([MPSDefaultNDArrayAllocator class]) {
        if (!allocators[temporary]) {
            allocators[temporary] = [[MPSDefaultNDArrayAllocator alloc] initWithTemporary:temporary];
        }
        return allocators[temporary];
    }
}

@implementation MPSNDArray

@synthesize label = _label;
@synthesize device = _device;

+ (id<MPSNDArrayAllocator>)defaultAllocator {
    return defaultArrayAllocator(NO);
}

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer descriptor:(MPSNDArrayDescriptor *)descriptor
                          layout:(MPSNDArrayLayout)layout userBuffer:(BOOL)userBuffer parent:(MPSNDArray *)parent {
    if (!buffer || bytesForBits(endBit(layout, elementBits(descriptor.dataType))) > buffer.length) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray layout exceeds its Metal buffer"];
    }
    if ((self = [super init])) {
        _buffer = [buffer retain];
        _device = [buffer.device retain];
        _descriptor = [descriptor copy];
        _layout = layout;
        _offset = layout.bitOffset / 8;
        _userBuffer = userBuffer;
        _parent = [parent retain];
    }
    return self;
}

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset descriptor:(MPSNDArrayDescriptor *)descriptor {
    MPSNDArrayLayout storage = [descriptor mpsStorageLayoutWithPackedRows:YES];
    storage.bitOffset = MPSCheckedMultiply(8, offset);
    MPSNDArrayLayout layout = [descriptor mpsViewOfLayout:storage];
    // a buffer too small for the array at this offset gives no object
    if (!buffer || bytesForBits(endBit(layout, elementBits(descriptor.dataType))) > buffer.length) {
        [self release];
        return nil;
    }
    return [self initWithBuffer:buffer descriptor:descriptor layout:layout userBuffer:YES parent:nil];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(MPSNDArrayDescriptor *)descriptor {
    MPSNDArrayLayout storage = [descriptor mpsStorageLayoutWithPackedRows:descriptor.preferPackedRows];
    NSUInteger length = bytesForBits(endBit(storage, elementBits(descriptor.dataType)));
    id<MTLBuffer> buffer = [[device newBufferWithLength:MAX(length, 1) options:MTLResourceStorageModeShared] autorelease];
    if (!buffer) {
        [self release];
        [NSException raise:NSGenericException format:@"Couldn't allocate an MPSNDArray buffer"];
    }
    return [self initWithBuffer:buffer descriptor:descriptor layout:[descriptor mpsViewOfLayout:storage]
                       userBuffer:NO parent:nil];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device scalar:(double)value {
    NSUInteger one = 1;
    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32
                                                                     dimensionCount:1 dimensionSizes:&one];
    if ((self = [self initWithDevice:device descriptor:descriptor])) {
        float scalar = (float)value;
        [self writeBytes:&scalar strideBytes:NULL];
    }
    return self;
}

- (MPSDataType)dataType {
    return _descriptor.dataType;
}

- (size_t)dataTypeSize {
    return bytesForBits(elementBits(self.dataType));
}

- (NSUInteger)numberOfDimensions {
    return _layout.rank;
}

- (NSUInteger)lengthOfDimension:(NSUInteger)dimension {
    return dimension < _layout.rank ? _layout.lengths[dimension] : 1;
}

// describes this array's own shape, without the slices and transposes that made a view of it
- (MPSNDArrayDescriptor *)descriptor {
    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:self.dataType
        dimensionCount:_layout.rank dimensionSizes:_layout.lengths];
    descriptor.preferPackedRows = _descriptor.preferPackedRows;
    return descriptor;
}

- (MPSNDArray *)parent {
    return _parent;
}

- (id<MTLBuffer>)mpsBuffer {
    return _parent ? [_parent mpsBuffer] : _buffer;
}

- (MPSNDArrayLayout)mpsLayout {
    return _layout;
}

- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    [_parent mpsCheckCommandBuffer:commandBuffer];
    if (!commandBuffer || commandBuffer.device != _device) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray and command buffer must use the same device"];
    }
}

- (void)mpsConsumeRead {
    [_parent mpsConsumeRead];
}

- (NSUInteger)resourceSize {
    return self.mpsBuffer.allocatedSize;
}

- (id<MTLBuffer>)userBuffer {
    return _userBuffer ? self.mpsBuffer : nil;
}

- (MPSNDArray *)mpsViewWithDescriptor:(MPSNDArrayDescriptor *)descriptor layout:(MPSNDArrayLayout)layout {
    id<MTLBuffer> buffer = self.mpsBuffer;
    if (bytesForBits(endBit(layout, elementBits(descriptor.dataType))) > buffer.length) {
        return nil;
    }
    return [[[MPSNDArray alloc] initWithBuffer:buffer descriptor:descriptor layout:layout userBuffer:_userBuffer
                                        parent:self] autorelease];
}

- (MPSNDArray *)mpsViewWithDescriptor:(MPSNDArrayDescriptor *)descriptor {
    if (descriptor.dataType != self.dataType) {
        return nil;
    }
    MPSNDArrayLayout storage = [descriptor mpsStorageLayoutWithPackedRows:YES];
    BOOL sameShape = storage.rank == _layout.rank;
    for (NSUInteger dimension = 0; sameShape && dimension < storage.rank; dimension++) {
        sameShape = storage.lengths[dimension] == _layout.lengths[dimension];
    }
    if (sameShape) {
        storage = _layout;
    } else if (isPacked(_layout, elementBits(self.dataType)) && elementCount(storage) == elementCount(_layout)) {
        storage.bitOffset = _layout.bitOffset;
    } else {
        return nil;
    }
    return [self mpsViewWithDescriptor:descriptor layout:[descriptor mpsViewOfLayout:storage]];
}

- (MPSNDArray *)mpsReadOwner {
    return _parent ? [_parent mpsReadOwner] : self;
}

- (MPSNDArray *)mpsReshapeViewWithDescriptor:(MPSNDArrayDescriptor *)descriptor
                              commandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    if (commandBuffer) {
        [self mpsCheckCommandBuffer:commandBuffer];
    }
    MPSNDArrayLayout view = [descriptor mpsStorageLayoutWithPackedRows:YES];
    if (descriptor.dataType != self.dataType || elementCount(view) != elementCount(_layout)) {
        return nil;
    }
    view.bitOffset = _layout.bitOffset;
    NSUInteger target = 0;
    if (elementCount(view)) {
        for (NSUInteger first = 0; first < _layout.rank;) {
            NSUInteger length = _layout.lengths[first];
            NSUInteger stride = _layout.strides[first++];
            if (length == 1) {
                continue;
            }
            // A new axis can cross adjacent old axes only when their storage is contiguous.
            while (first < _layout.rank) {
                NSUInteger next = _layout.lengths[first];
                if (next != 1 && _layout.strides[first] != MPSCheckedMultiply(length, stride)) {
                    break;
                }
                length = MPSCheckedMultiply(length, next);
                first++;
            }
            NSUInteger placed = 1;
            while (target < view.rank && (placed < length || view.lengths[target] == 1)) {
                view.strides[target] = MPSCheckedMultiply(stride, placed);
                placed = MPSCheckedMultiply(placed, view.lengths[target++]);
            }
            if (placed != length) {
                return nil;
            }
        }
    }
    MPSNDArray *owner = [self mpsReadOwner];
    if ([owner isKindOfClass:[MPSTemporaryNDArray class]]) {
        // The alias holds one source read until its own last read.
        MPSTemporaryNDArray *alias = [[MPSTemporaryNDArray alloc] initWithAliasOwner:(MPSTemporaryNDArray *)owner
            source:self descriptor:descriptor layout:view];
        [self mpsConsumeRead];
        return [alias autorelease];
    }
    return [self mpsViewWithDescriptor:descriptor layout:view];
}

- (MPSNDArray *)arrayViewWithDescriptor:(MPSNDArrayDescriptor *)descriptor {
    return [self mpsViewWithDescriptor:descriptor];
}

- (MPSNDArray *)arrayViewWithDimensionCount:(NSUInteger)rank dimensionSizes:(const NSUInteger *)sizes
                                   strides:(const NSUInteger *)strides {
    if (rank && (!strides || strides[0] != 1)) {
        return nil;
    }
    for (NSUInteger dimension = 1; dimension < rank; dimension++) {
        if (strides[dimension] < strides[dimension - 1]) {
            return nil;
        }
    }
    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:self.dataType dimensionCount:rank
                                                                   dimensionSizes:(NSUInteger *)sizes];
    MPSNDArrayLayout view = [descriptor mpsStorageLayoutWithPackedRows:YES];
    view.bitOffset = _layout.bitOffset;
    for (NSUInteger dimension = 0; dimension < rank; dimension++) {
        view.strides[dimension] = MPSCheckedMultiply(strides[dimension], elementBits(self.dataType));
    }
    return [self mpsViewWithDescriptor:descriptor layout:view];
}

- (MPSNDArray *)arrayViewWithShape:(MPSShape *)shape strides:(MPSShape *)strides {
    NSUInteger rank = shape ? shape.count : self.numberOfDimensions;
    if (rank > kMaxDimensions || strides.count != rank || !isPacked(_layout, elementBits(self.dataType))) {
        return nil;
    }
    NSUInteger sizes[kMaxDimensions];
    NSUInteger steps[kMaxDimensions];
    for (NSUInteger dimension = 0; dimension < rank; dimension++) {
        sizes[dimension] = shape ? [shape[rank - 1 - dimension] unsignedIntegerValue] : [self lengthOfDimension:dimension];
        steps[dimension] = [strides[rank - 1 - dimension] unsignedIntegerValue];
    }
    return [self arrayViewWithDimensionCount:rank dimensionSizes:sizes strides:steps];
}

- (MPSNDArray *)arrayViewWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf descriptor:(MPSNDArrayDescriptor *)descriptor
                                  aliasing:(MPSAliasingStrategy)aliasing {
    [self mpsCheckCommandBuffer:cmdBuf];
    MPSAliasingStrategy rule = aliasing & MPSAliasingStrategyAliasingReserved;
    if (rule == MPSAliasingStrategyAliasingReserved || descriptor.dataType != self.dataType) {
        return nil;
    }
    if (rule != MPSAliasingStrategyShallNotAlias) {
        MPSNDArray *view = [self mpsViewWithDescriptor:descriptor];
        if (view || rule == MPSAliasingStrategyShallAlias) {
            return view;
        }
    }
    MPSNDArrayLayout destination = [descriptor mpsViewOfLayout:[descriptor mpsStorageLayoutWithPackedRows:YES]];
    if (elementCount(_layout) != elementCount(destination)) {
        return nil;
    }
    MPSNDArray *result = nil;
    @try {
        result = (aliasing & MPSAliasingStrategyPreferTemporaryMemory) &&
            !(aliasing & MPSAliasingStrategyPreferNonTemporaryMemory) ?
            [MPSTemporaryNDArray temporaryNDArrayWithCommandBuffer:cmdBuf descriptor:descriptor] :
            [[[MPSNDArray alloc] initWithDevice:cmdBuf.device descriptor:descriptor] autorelease];
        MPSNDArrayCopy(cmdBuf, self.mpsBuffer, result.mpsBuffer, self.dataType, result.dataType, _layout, result.mpsLayout);
    } @catch (NSException *exception) {
        if ([result isKindOfClass:[MPSTemporaryNDArray class]]) {
            ((MPSTemporaryNDArray *)result).readCount = 0;
        }
        if ([exception.name isEqualToString:NSGenericException] || [exception.name isEqualToString:NSInvalidArgumentException]) {
            return nil;
        }
        @throw;
    }
    [self mpsConsumeRead];
    return result;
}

- (void)copyWithCallerMemory:(uint8_t *)caller strides:(const NSInteger *)strides toCaller:(BOOL)toCaller {
    id<MTLBuffer> buffer = self.mpsBuffer;
    uint8_t *storage = [buffer contents];
    if (!caller || !storage) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray byte access requires CPU-visible storage"];
    }
    NSUInteger bits = elementBits(self.dataType);
    NSUInteger count = elementCount(_layout);
    if (!count) {
        return;
    }
    if (!strides && bits % 8 == 0 && _layout.bitOffset % 8 == 0 && isPacked(_layout, bits)) {
        NSUInteger length = MPSCheckedMultiply(count, bits / 8);
        if (toCaller) {
            memmove(caller, storage + _offset, length);
        } else {
            memmove(storage + _offset, caller, length);
            if (buffer.storageMode == MTLStorageModeManaged) {
                [buffer didModifyRange:NSMakeRange(_offset, length)];
            }
        }
        return;
    }
    for (NSUInteger index = 0; index < count; index++) {
        NSUInteger bit = _layout.bitOffset;
        NSUInteger linear = index;
        NSInteger userByte = 0;
        for (NSUInteger dimension = 0; dimension < _layout.rank; dimension++) {
            NSUInteger coordinate = linear % _layout.lengths[dimension];
            linear /= _layout.lengths[dimension];
            bit += coordinate * _layout.strides[dimension];
            NSInteger step;
            if (strides && (coordinate > NSIntegerMax ||
                __builtin_mul_overflow((NSInteger)coordinate, strides[dimension], &step) ||
                __builtin_add_overflow(userByte, step, &userByte))) {
                [NSException raise:NSInvalidArgumentException format:@"MPSNDArray caller stride overflows"];
            }
        }
        if (bits >= 8) {
            uint8_t *user = strides ? caller + userByte : caller + index * (bits / 8);
            uint8_t *element = storage + bit / 8;
            memmove(toCaller ? user : element, toCaller ? element : user, bits / 8);
        } else {
            NSUInteger callerBit = strides ? 0 : MPSCheckedMultiply(index, bits);
            uint8_t *user = strides ? caller + userByte : caller + callerBit / 8;
            uint8_t *element = storage + bit / 8;
            unsigned mask = (1U << bits) - 1U;
            unsigned userShift = callerBit % 8;
            unsigned storageShift = bit % 8;
            if (toCaller) {
                *user = (*user & ~(mask << userShift)) | (((*element >> storageShift) & mask) << userShift);
            } else {
                *element = (*element & ~(mask << storageShift)) | (((*user >> userShift) & mask) << storageShift);
            }
        }
    }
    if (!toCaller && buffer.storageMode == MTLStorageModeManaged) {
        [buffer didModifyRange:NSMakeRange(_offset, bytesForBits(endBit(_layout, bits)) - _offset)];
    }
}

- (void)readBytes:(void *)buffer strideBytes:(NSInteger *)strideBytes {
    [self copyWithCallerMemory:buffer strides:strideBytes toCaller:YES];
}

- (void)writeBytes:(void *)buffer strideBytes:(NSInteger *)strideBytes {
    [self copyWithCallerMemory:buffer strides:strideBytes toCaller:NO];
}

- (void)exportDataWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf toBuffer:(id<MTLBuffer>)buffer
               destinationDataType:(MPSDataType)type offset:(NSUInteger)offset rowStrides:(NSInteger *)rowStrides {
    MPSNDArrayTransferBuffer(self, cmdBuf, buffer, type, offset, rowStrides, YES);
}

- (void)importDataWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf fromBuffer:(id<MTLBuffer>)buffer
                    sourceDataType:(MPSDataType)type offset:(NSUInteger)offset rowStrides:(NSInteger *)rowStrides {
    MPSNDArrayTransferBuffer(self, cmdBuf, buffer, type, offset, rowStrides, NO);
}

- (void)exportDataWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf toImages:(MPSImageBatch *)images offset:(MPSImageCoordinate)offset {
    MPSNDArrayTransferImages(self, cmdBuf, images, offset, YES);
}

- (void)importDataWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf fromImages:(MPSImageBatch *)images offset:(MPSImageCoordinate)offset {
    MPSNDArrayTransferImages(self, cmdBuf, images, offset, NO);
}

- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    [self mpsCheckCommandBuffer:commandBuffer];
    MPSSynchronizeResource(self.mpsBuffer, commandBuffer);
}

- (void)mpsRelinquishBackingBuffer {
    [_buffer release];
    _buffer = nil;
}

- (void)dealloc {
    [_parent release];
    [_device release];
    [_descriptor release];
    [_buffer release];
    [_label release];
    [super dealloc];
}
@end

@implementation MPSTemporaryNDArray
+ (id<MPSNDArrayAllocator>)defaultAllocator {
    return defaultArrayAllocator(YES);
}

+ (instancetype)temporaryNDArrayWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer descriptor:(MPSNDArrayDescriptor *)descriptor {
    MPSNDArrayLayout storage = [descriptor mpsStorageLayoutWithPackedRows:descriptor.preferPackedRows];
    NSUInteger bytes = bytesForBits(endBit(storage, elementBits(descriptor.dataType)));
    MPSTemporaryResource *lease = MPSAcquireTemporaryBuffer(commandBuffer, MAX(bytes, 1));
    MPSTemporaryNDArray *array = [[[self alloc] initWithLease:lease descriptor:descriptor
                                                      layout:[descriptor mpsViewOfLayout:storage]] autorelease];
    MPSKeepUntilCompleted(commandBuffer, array);
    return array;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(MPSNDArrayDescriptor *)descriptor {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"An MPSTemporaryNDArray requires a command buffer"];
    return nil;
}

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset descriptor:(MPSNDArrayDescriptor *)descriptor {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"An MPSTemporaryNDArray requires a command buffer"];
    return nil;
}

- (instancetype)initWithLease:(MPSTemporaryResource *)lease descriptor:(MPSNDArrayDescriptor *)descriptor
                       layout:(MPSNDArrayLayout)layout {
    if ((self = [super initWithBuffer:(id<MTLBuffer>)lease.resource descriptor:descriptor layout:layout userBuffer:NO parent:nil])) {
        _lease = [lease retain];
        [self mpsRelinquishBackingBuffer];
    }
    return self;
}

- (instancetype)initWithAliasOwner:(MPSTemporaryNDArray *)owner source:(MPSNDArray *)source
                        descriptor:(MPSNDArrayDescriptor *)descriptor layout:(MPSNDArrayLayout)layout {
    if ((self = [super initWithBuffer:source.mpsBuffer descriptor:descriptor layout:layout userBuffer:NO parent:source])) {
        _aliasOwner = owner->_aliasOwner ?: owner;
        @synchronized (_aliasOwner) {
            [_aliasOwner mpsSetLeaseReadCount:MPSAdjustReadCount([_aliasOwner mpsLeaseReadCount], 1)];
            _aliasOwner->_viewReads++;
        }
        _aliasReadCount = 1;
        [self mpsRelinquishBackingBuffer];
    }
    return self;
}

- (MPSNDArray *)mpsReadOwner {
    return self;
}

- (id<MTLBuffer>)mpsBuffer {
    if (_aliasOwner) {
        if (!self.readCount) {
            [NSException raise:NSInvalidArgumentException format:@"The temporary MPSNDArray view has expired"];
        }
        return (id<MTLBuffer>)_aliasOwner->_lease.resource;
    }
    if (!self.readCount) {
        [NSException raise:NSInvalidArgumentException format:@"The temporary MPSNDArray has expired"];
    }
    return (id<MTLBuffer>)_lease.resource;
}

- (NSUInteger)readCount {
    @synchronized (self) {
        return _aliasOwner ? _aliasReadCount : [self mpsLeaseReadCount] - _viewReads;
    }
}

- (NSUInteger)mpsLeaseReadCount {
    return _lease.readCount;
}

- (void)setReadCount:(NSUInteger)readCount {
    @synchronized (self) {
        if (!self.readCount && readCount) {
            [NSException raise:NSInvalidArgumentException format:@"An expired temporary MPSNDArray cannot be reused"];
        }
        if (_aliasOwner) {
            if (_aliasReadCount && !readCount) {
                @synchronized (_aliasOwner) {
                    _aliasOwner->_viewReads--;
                    [_aliasOwner mpsSetLeaseReadCount:MPSAdjustReadCount([_aliasOwner mpsLeaseReadCount], -1)];
                }
            }
            _aliasReadCount = readCount;
            return;
        }
        [self mpsSetLeaseReadCount:MPSCheckedAdd(readCount, _viewReads)];
    }
}

- (void)mpsSetLeaseReadCount:(NSUInteger)readCount {
    _lease.readCount = readCount;
}

- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    if (_aliasOwner) {
        (void)[self mpsBuffer];
        [_aliasOwner->_lease checkCommandBuffer:commandBuffer];
        return;
    }
    (void)[self mpsBuffer];
    [_lease checkCommandBuffer:commandBuffer];
}

- (void)mpsConsumeRead {
    @synchronized (self) {
        [self mpsConsumeReadLocked];
    }
}

- (void)mpsConsumeReadLocked {
    self.readCount = MPSAdjustReadCount(self.readCount, -1);
}

- (void)dealloc {
    if (_aliasOwner) {
        self.readCount = 0;
    }
    [_lease release];
    [super dealloc];
}
@end

#else
#import <Metal/stubs.h>
// code that only asks for the protocol needs no device
__attribute__((used)) static Protocol *mpsAllocatorProtocol(void) {
    return @protocol(MPSNDArrayAllocator);
}
@implementation MPSNDArray
MTL_UNSUPPORTED_CLASS
@end
@implementation MPSTemporaryNDArray
MTL_UNSUPPORTED_CLASS
@end
#endif
