// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSNDArrayKernelInternal.h"
#import "MPSImageInternal.h"
#import "MPSTemporaryResources.h"

#if __OBJC2__
static NSString *const indexedSource = @""
#include "mps/ndarray-transfer.metal.inc"
#include "mps/ndarray-kernel.metal.inc"
#include "mps/ndarray-indexed.metal.inc"
;

static NSString *const arithmeticSource = @""
#include "mps/ndarray-transfer.metal.inc"
#include "mps/ndarray-kernel.metal.inc"
#include "mps/ndarray-arithmetic.metal.inc"
;

static NSString *const blockedSource = @""
#include "mps/ndarray-transfer.metal.inc"
#include "mps/ndarray-kernel.metal.inc"
#include "mps/ndarray-arithmetic.metal.inc"
#include "mps/ndarray-product-blocked.metal.inc"
;

MPSNDArrayDescriptor *MPSNDArrayDescriptorForArray(MPSNDArray *array, MPSDataType type) {
    MPSNDArrayLayout layout = array.mpsLayout;
    return [MPSNDArrayDescriptor descriptorWithDataType:type dimensionCount:layout.rank dimensionSizes:layout.lengths];
}

void MPSNDArrayCheckShape(MPSNDArray *array, MPSNDArrayDescriptor *descriptor) {
    if (array.numberOfDimensions != descriptor.numberOfDimensions) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray destination rank does not match the result"];
    }
    for (NSUInteger d = 0; d < array.numberOfDimensions; d++) {
        if ([array lengthOfDimension:d] != [descriptor lengthOfDimension:d]) {
            [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray destination does not match the result at dimension %lu",
                (unsigned long)d];
        }
    }
}

static void bindArray(MPSNDArrayKernelPass *pass, NSUInteger slot, MPSNDArray *array, id<MTLBuffer> buffer) {
    MPSDataType type = array.dataType;
    if (!MPSNDArrayPackKernelLayout(&pass->layout[slot], array.mpsLayout, type & 0xffff, buffer.length)) {
        [NSException raise:NSInvalidArgumentException format:@"An MPSNDArray layout exceeds its buffer or has incompatible alignment"];
    }
    pass->type[slot] = type;
}

static void encode(id<MTLComputeCommandEncoder> encoder, id<MTLComputePipelineState> pipeline,
                   id<MTLBuffer> const *buffers, id<MTLBuffer> output, id<MTLBuffer> predicate,
                   NSUInteger predicateOffset, id<MTLBuffer> buckets, const MPSNDArrayKernelPass *pass, NSUInteger slots) {
    [encoder setComputePipelineState:pipeline];
    for (NSUInteger slot = 0; slot < slots; slot++) {
        [encoder setBuffer:buffers[slot] ?: output offset:0 atIndex:slot];
    }
    [encoder setBuffer:output offset:0 atIndex:8];
    [encoder setBytes:pass length:sizeof(*pass) atIndex:9];
    [encoder setBuffer:predicate ?: output offset:predicateOffset atIndex:10];
    if (slots == 3) {
        [encoder setBuffer:buckets ?: output offset:0 atIndex:11];
    }
    NSUInteger threads = pass->workCount;
    NSUInteger side = MPSNDArrayKernelGridSide;
    NSUInteger rows = (threads + side - 1) / side;
    MTLSize grid = MTLSizeMake(MIN(threads, side), MIN(rows, side), (rows + side - 1) / side);
    MTLSize group = MTLSizeMake(MAX(pipeline.threadExecutionWidth, 1), 1, 1);
    [encoder dispatchThreadgroups:MTLSizeMake((grid.width + group.width - 1) / group.width, grid.height, grid.depth)
                 threadsPerThreadgroup:group];
}

void MPSNDArrayEncodePass(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer,
    id<MTLComputeCommandEncoder> encoder, MPSNDArray *const *inputs, MPSNDArray *destination,
    MPSNDArrayKernelPass pass, BOOL arithmetic) {
    if (!destination || commandBuffer.device != kernel.device || (encoder && encoder.device != kernel.device)) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray kernel, destination and encoder require the same Metal device"];
    }
    [destination mpsCheckCommandBuffer:commandBuffer];
    id<MTLBuffer> output = destination.mpsBuffer;
    MPSNDArrayLayout layout = destination.mpsLayout;
    NSUInteger slots = arithmetic ? MPSNDArrayKernelInputCount : 3;
    NSMutableArray *keepAlive = [NSMutableArray arrayWithObject:output];
    NSMutableArray *readOwners = [NSMutableArray arrayWithCapacity:slots];
    id<MTLBuffer> buffers[MPSNDArrayKernelInputCount] = {nil};
    BOOL aliases = NO;
    for (NSUInteger slot = 0; slot < slots; slot++) {
        MPSNDArray *source = inputs[slot];
        if (source) {
            [source mpsCheckCommandBuffer:commandBuffer];
            buffers[slot] = source.mpsBuffer;
            [keepAlive addObject:buffers[slot]];
            MPSNDArray *owner = [source mpsReadOwner];
            if ([readOwners indexOfObjectIdenticalTo:owner] == NSNotFound) {
                [readOwners addObject:owner];
            }
            aliases |= buffers[slot] == output;
        }
    }
    NSUInteger count = MPSNDArrayElementCount(layout);
    if (!count) {
        for (MPSNDArray *owner in readOwners) {
            [owner mpsConsumeRead];
        }
        return;
    }
    bindArray(&pass, 8, destination, output);
    for (NSUInteger slot = 0; slot < slots; slot++) {
        if (inputs[slot]) {
            bindArray(&pass, slot, inputs[slot], buffers[slot]);
        }
    }
    pass.count = (uint32_t)count;
    pass.serial = MPSNDArrayKernelNeedsSerialWrites(layout, destination.dataType & 0xffff);
    MPSPredicate *predicate = [(id)commandBuffer isKindOfClass:[MPSCommandBuffer class]] ?
        [(MPSCommandBuffer *)commandBuffer predicate] : nil;
    id<MTLBuffer> predicateBuffer = predicate.predicateBuffer;
    NSUInteger predicateOffset = predicate.predicateOffset;
    if (predicate) {
        if (!predicateBuffer || predicateBuffer.device != kernel.device || predicateOffset % sizeof(uint32_t) ||
            predicateOffset > predicateBuffer.length || predicateBuffer.length - predicateOffset < sizeof(uint32_t)) {
            [NSException raise:NSInvalidArgumentException format:@"Invalid MPSNDArray predicate buffer or offset"];
        }
        [keepAlive addObject:predicateBuffer];
        pass.predicate = 1;
    }
    // Finish the reads into scratch storage before writing an overlapping destination.
    MPSNDArrayKernelPass copy = {0};
    BOOL snapshotPredicate = predicateBuffer == output;
    MPSTemporaryResource *bucketStorage = nil;
    MPSTemporaryNDArray *scratch = nil;
    BOOL ownsEncoder = !encoder;
    @try {
        id<MTLBuffer> intermediate = output;
        if (aliases) {
            MPSNDArrayDescriptor *descriptor = MPSNDArrayDescriptorForArray(destination, destination.dataType);
            scratch = [MPSTemporaryNDArray temporaryNDArrayWithCommandBuffer:commandBuffer descriptor:descriptor];
            intermediate = scratch.mpsBuffer;
            [keepAlive addObject:intermediate];
            copy.layout[8] = pass.layout[8];
            copy.type[8] = pass.type[8];
            copy.count = pass.count;
            copy.serial = pass.serial;
            copy.predicate = pass.predicate;
            bindArray(&pass, 8, scratch, intermediate);
            pass.serial = MPSNDArrayKernelNeedsSerialWrites(scratch.mpsLayout, destination.dataType & 0xffff);
            copy.layout[0] = pass.layout[8];
            copy.type[0] = pass.type[8];
        }
        MPSNDArrayPlanKernel(&pass, aliases);
        MPSNDArrayPlanKernel(&copy, NO);
        BOOL blocked = pass.product != MPSNDArrayProductGeneral;
        NSString *entry = arithmetic ? @"mps_ndarray_arithmetic" : @"mps_ndarray_indexed";
        if (pass.product == MPSNDArrayProductDense) {
            entry = @"mps_ndarray_product_dense";
        } else if (pass.product == MPSNDArrayProductQuantized) {
            entry = @"mps_ndarray_product_quantized";
        }
        id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(kernel.device,
            blocked ? blockedSource : (arithmetic ? arithmeticSource : indexedSource), entry) autorelease];
        [keepAlive addObject:pipeline];
        id<MTLComputePipelineState> copyPipeline = pipeline;
        if (arithmetic && (aliases || snapshotPredicate)) {
            copyPipeline = [MPSImageNewPipeline(kernel.device, indexedSource, @"mps_ndarray_indexed") autorelease];
            [keepAlive addObject:copyPipeline];
        }
        id<MTLBuffer> buckets = nil;
        id<MTLComputePipelineState> bucketPipeline = nil;
        if (!arithmetic && pass.operation == MPSNDArrayKernelGatherGradient) {
            NSUInteger words = MPSCheckedAdd(pass.layout[8].lengths[pass.axis], pass.layout[1].lengths[0]);
            bucketStorage = MPSAcquireTemporaryBuffer(commandBuffer, MPSCheckedMultiply(words, sizeof(uint32_t)));
            buckets = (id<MTLBuffer>)bucketStorage.resource;
            bucketPipeline = [MPSImageNewPipeline(kernel.device, indexedSource, @"mps_ndarray_gather_buckets") autorelease];
            [keepAlive addObjectsFromArray:@[buckets, bucketPipeline]];
        }
        id<MTLBuffer> predicateSnapshot = nil;
        if (snapshotPredicate) {
            predicateSnapshot = [[kernel.device newBufferWithLength:sizeof(uint32_t)
                options:MTLResourceStorageModePrivate] autorelease];
            if (!predicateSnapshot) {
                [NSException raise:NSGenericException format:@"Couldn't allocate an MPSNDArray predicate snapshot"];
            }
            [keepAlive addObject:predicateSnapshot];
        }
        MPSImageKeepAlive(commandBuffer, keepAlive);
        if (!encoder) {
            encoder = [commandBuffer computeCommandEncoder];
            if (!encoder) {
                [NSException raise:NSGenericException format:@"Couldn't create the MPSNDArray compute encoder"];
            }
        }
        if (snapshotPredicate) {
            // The dispatch must keep testing the original predicate even if it writes that word.
            MPSNDArrayKernelPass snapshot = {.count = 1, .workCount = 1};
            snapshot.type[0] = snapshot.type[8] = MPSDataTypeUInt32;
            snapshot.layout[0].offset = MPSCheckedMultiply(predicateOffset, 8);
            id<MTLBuffer> snapshotInputs[] = {predicateBuffer, nil, nil};
            encode(encoder, copyPipeline, snapshotInputs, predicateSnapshot, nil, 0, nil, &snapshot, 3);
            [encoder memoryBarrierWithScope:MTLBarrierScopeBuffers];
            predicateBuffer = predicateSnapshot;
            predicateOffset = 0;
        }
        if (bucketPipeline) {
            [encoder setComputePipelineState:bucketPipeline];
            [encoder setBuffer:buffers[1] offset:0 atIndex:1];
            [encoder setBytes:&pass length:sizeof(pass) atIndex:9];
            [encoder setBuffer:predicateBuffer ?: output offset:predicateOffset atIndex:10];
            [encoder setBuffer:buckets offset:0 atIndex:11];
            [encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
            [encoder memoryBarrierWithScope:MTLBarrierScopeBuffers];
        }
        encode(encoder, pipeline, buffers, intermediate, predicateBuffer, predicateOffset, buckets, &pass, slots);
        if (aliases) {
            [encoder memoryBarrierWithScope:MTLBarrierScopeBuffers];
            id<MTLBuffer> copyBuffers[] = {intermediate, nil, nil};
            encode(encoder, copyPipeline, copyBuffers, output, predicateBuffer, predicateOffset, nil, &copy, 3);
        }
    } @finally {
        if (ownsEncoder) {
            [encoder endEncoding];
        }
        scratch.readCount = 0;
        bucketStorage.readCount = 0;
    }
    for (MPSNDArray *owner in readOwners) {
        [owner mpsConsumeRead];
    }
}
#endif
