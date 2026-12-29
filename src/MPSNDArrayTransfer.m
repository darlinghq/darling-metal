// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSNDArrayInternal.h"
#import "MPSNDArrayKernelInternal.h"
#import "MPSNDArrayBufferLayout.h"
#import "MPSImageInternal.h"
#import "MPSTemporaryResources.h"
#import <Metal/MTLDeviceStorageCapabilities.h>
#include <stdlib.h>

#if __OBJC2__

static NSString *const transferSource = @""
#include "mps/ndarray-transfer.metal.inc"
;

typedef struct {
    uint32_t rank;
    int32_t offset;
    uint32_t lengths[MPSNDArrayMaxDimensions];
    int32_t strides[MPSNDArrayMaxDimensions];
} ShaderLayout;

typedef struct {
    ShaderLayout source, destination;
    uint32_t sourceType, destinationType, count, serial;
} Transfer;

static BOOL conversionType(MPSDataType type) {
    switch (type) {
    case MPSDataTypeFloat32:
    case MPSDataTypeFloat16:
    case MPSDataTypeBFloat16:
    case MPSDataTypeBool:
    case MPSDataTypeUnorm1:
    case MPSDataTypeUnorm8:
    case MPSDataTypeInt2:
    case MPSDataTypeInt4:
    case MPSDataTypeInt8:
    case MPSDataTypeInt16:
    case MPSDataTypeInt32:
    case MPSDataTypeUInt2:
    case MPSDataTypeUInt4:
    case MPSDataTypeUInt8:
    case MPSDataTypeUInt16:
    case MPSDataTypeUInt32:
        return YES;
    default:
        return NO;
    }
}

static NSUInteger countOfElements(MPSNDArrayLayout layout) {
    NSUInteger count = 1;
    for (NSUInteger dimension = 0; dimension < layout.rank; dimension++) {
        count = MPSCheckedMultiply(count, layout.lengths[dimension]);
    }
    return count;
}

static BOOL packShaderLayout(ShaderLayout *output, MPSNDArrayLayout layout, NSUInteger width, NSUInteger bufferLength) {
    NSInteger lower = 0;
    NSInteger upper = 0;
    if (layout.bitOffset > INT32_MAX || (width >= 8 && layout.bitOffset % 8)) {
        return NO;
    }
    output->rank = (uint32_t)layout.rank;
    output->offset = (int32_t)layout.bitOffset;
    for (NSUInteger d = 0; d < layout.rank; d++) {
        NSInteger stride = (NSInteger)layout.strides[d];
        NSInteger extent;
        if (layout.lengths[d] > INT32_MAX || stride > INT32_MAX || stride < INT32_MIN ||
            (width >= 8 ? stride % 8 : stride % (NSInteger)width) ||
            __builtin_mul_overflow(stride, (NSInteger)(layout.lengths[d] - 1), &extent) ||
            (extent < 0 ? __builtin_add_overflow(lower, extent, &lower) : __builtin_add_overflow(upper, extent, &upper))) {
            return NO;
        }
        output->lengths[d] = (uint32_t)layout.lengths[d];
        output->strides[d] = (int32_t)stride;
    }
    if (lower < -(NSInteger)layout.bitOffset || upper > INT32_MAX - (NSInteger)layout.bitOffset - (NSInteger)width) {
        return NO;
    }
    NSUInteger end = layout.bitOffset + (NSUInteger)upper + width;
    return end / 8 + (end % 8 != 0) <= bufferLength;
}

static BOOL needsOrderedWrites(MPSNDArrayLayout layout, NSUInteger width) {
    if (width < 8) {
        return YES;
    }
    NSUInteger strides[MPSNDArrayMaxDimensions];
    NSUInteger lengths[MPSNDArrayMaxDimensions];
    NSUInteger occupied = 0;
    for (NSUInteger d = 0; d < layout.rank; d++) {
        if (layout.lengths[d] <= 1) {
            continue;
        }
        NSUInteger stride = (NSUInteger)labs((NSInteger)layout.strides[d]);
        NSUInteger index = occupied++;
        while (index && strides[index - 1] > stride) {
            strides[index] = strides[index - 1];
            lengths[index] = lengths[index - 1];
            index--;
        }
        strides[index] = stride;
        lengths[index] = layout.lengths[d];
    }
    for (NSUInteger d = 0; d < occupied; d++) {
        if (strides[d] < width) {
            return YES;
        }
        width += (lengths[d] - 1) * strides[d];
    }
    return NO;
}

NSUInteger MPSNDArrayElementCount(MPSNDArrayLayout layout) {
    return countOfElements(layout);
}

BOOL MPSNDArrayKernelNeedsSerialWrites(MPSNDArrayLayout layout, NSUInteger width) {
    return needsOrderedWrites(layout, width);
}

BOOL MPSNDArrayCanConvertType(MPSDataType type) {
    return conversionType(type);
}

void MPSNDArrayCopy(id<MTLCommandBuffer> commandBuffer, id<MTLBuffer> source, id<MTLBuffer> destination,
                    MPSDataType sourceType, MPSDataType destinationType, MPSNDArrayLayout sourceLayout,
                    MPSNDArrayLayout destinationLayout) {
    NSUInteger count = countOfElements(sourceLayout);
    NSUInteger sourceWidth = sourceType & 0xffff;
    NSUInteger destinationWidth = destinationType & 0xffff;
    if (!commandBuffer.device || source.device != commandBuffer.device || destination.device != commandBuffer.device ||
        count != countOfElements(destinationLayout) || !sourceWidth || !destinationWidth ||
        sourceWidth > 64 || destinationWidth > 64 || (sourceWidth & (sourceWidth - 1)) ||
        (destinationWidth & (destinationWidth - 1))) {
        [NSException raise:NSInvalidArgumentException format:@"Incompatible devices, shapes or element widths for MPSNDArray transfer"];
    }
    if (!count) {
        return;
    }
    if (sourceType != destinationType && (!conversionType(sourceType) || !conversionType(destinationType))) {
        [NSException raise:NSGenericException format:@"MPSNDArray conversion between types 0x%x and 0x%x is unavailable",
                                                    (unsigned)sourceType, (unsigned)destinationType];
    }
    Transfer transfer = {.sourceType = sourceType, .destinationType = destinationType};
    if (count > UINT32_MAX || !packShaderLayout(&transfer.source, sourceLayout, sourceWidth, source.length) ||
        !packShaderLayout(&transfer.destination, destinationLayout, destinationWidth, destination.length)) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray transfer exceeds its buffer or the shader's signed 32-bit bit offsets"];
    }
    if (source == destination) {
        NSUInteger bytes = MPSCheckedAdd(MPSCheckedMultiply(count, sourceWidth), 7) / 8;
        MPSNDArrayLayout intermediate = sourceLayout;
        intermediate.bitOffset = 0;
        NSUInteger stride = sourceWidth;
        for (NSUInteger d = 0; d < intermediate.rank; d++) {
            intermediate.strides[d] = stride;
            stride = MPSCheckedMultiply(stride, intermediate.lengths[d]);
        }
        MPSTemporaryResource *temporary = MPSAcquireTemporaryBuffer(commandBuffer, bytes);
        MPSNDArrayCopy(commandBuffer, source, (id<MTLBuffer>)temporary.resource, sourceType, sourceType, sourceLayout, intermediate);
        MPSNDArrayCopy(commandBuffer, (id<MTLBuffer>)temporary.resource, destination, sourceType, destinationType,
                        intermediate, destinationLayout);
        temporary.readCount = 0;
        return;
    }
    transfer.count = (uint32_t)count;
    transfer.serial = needsOrderedWrites(destinationLayout, destinationWidth);
    id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(commandBuffer.device, transferSource, @"mps_ndarray_transfer") autorelease];
    MPSImageKeepAlive(commandBuffer, @[pipeline, source, destination]);
    MTLSize grid = MTLSizeMake(transfer.serial ? 1 : count, 1, 1);
    MTLSize group = MTLSizeMake(pipeline.threadExecutionWidth, 1, 1);
    id<MTLBuffer> indirect = MPSPreparePredicateDispatch(commandBuffer, grid, group);
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't create the MPSNDArray transfer encoder"];
    }
    [encoder setComputePipelineState:pipeline];
    [encoder setBuffer:source offset:0 atIndex:0];
    [encoder setBuffer:destination offset:0 atIndex:1];
    [encoder setBytes:&transfer length:sizeof(transfer) atIndex:2];
    MPSDispatchThreads(encoder, grid, group, indirect);
    [encoder endEncoding];
}

static MPSNDArrayLayout bufferLayout(MPSNDArrayLayout layout, MPSDataType type, NSUInteger offset, const NSInteger *rowStrides) {
    layout.bitOffset = MPSCheckedMultiply(offset, 8);
    if (!MPSNDArrayBufferBitStrides(layout.rank, layout.lengths, type & 0xffff, rowStrides, layout.strides)) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray buffer stride overflows"];
    }
    return layout;
}

typedef struct {
    ShaderLayout array;
    uint32_t type, channels, width, height, image, originX, originY, firstChannel, firstSlice, slices, roundToHalf, paddingFrom;
} ImageTransfer;

static NSString *const imageTransferSource = @""
#include "mps/ndarray-transfer.metal.inc"
#include "mps/ndarray-image.metal.inc"
;

void MPSNDArrayTransferImages(MPSNDArray *array, id<MTLCommandBuffer> commandBuffer, MPSImageBatch *images,
                           MPSImageCoordinate offset, BOOL exporting) {
    [array mpsCheckCommandBuffer:commandBuffer];
    MPSNDArrayLayout layout = array.mpsLayout;
    MPSDataType type = array.dataType;
    NSUInteger bits = type & 0xffff;
    if (offset.channel % 4) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray image channel offset must be a multiple of four"];
    }
    if (layout.rank > 4 || !conversionType(type) || bits < 8 || (!exporting && needsOrderedWrites(layout, bits))) {
        [NSException raise:NSGenericException format:@"MPSNDArray image transfers require a rank up to four and a nonoverlapping byte-sized scalar layout"];
    }
    NSUInteger count = countOfElements(layout);
    if (!count) {
        return;
    }
    id<MTLBuffer> buffer = array.mpsBuffer;
    NSUInteger channels = [array lengthOfDimension:0];
    NSUInteger width = [array lengthOfDimension:1];
    NSUInteger height = [array lengthOfDimension:2];
    NSUInteger imageCount = [array lengthOfDimension:3];
    ImageTransfer transfer = {.type = type, .channels = (uint32_t)channels, .width = (uint32_t)width,
        .height = (uint32_t)height, .originX = (uint32_t)offset.x, .originY = (uint32_t)offset.y};
    if (count > UINT32_MAX || offset.x > UINT32_MAX || offset.y > UINT32_MAX ||
        !packShaderLayout(&transfer.array, layout, bits, buffer.length)) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray image transfer layout exceeds the shader's bit offsets"];
    }
    NSUInteger available = 0;
    for (MPSImage *image in images) {
        if (available >= imageCount) {
            break;
        }
        [image mpsCheckCommandBuffer:commandBuffer];
        if (offset.x > image.width || width > image.width - offset.x || offset.y > image.height ||
            height > image.height - offset.y || offset.channel > image.featureChannels ||
            channels > image.featureChannels - offset.channel) {
            [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray transfer is outside its image"];
        }
        MTLTextureUsage usage = image.usage;
        if (usage != MTLTextureUsageUnknown &&
            !(usage & (exporting ? MTLTextureUsageShaderWrite : MTLTextureUsageShaderRead))) {
            [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray image texture lacks the required shader usage"];
        }
        id<MTLDeviceStorageCapabilities> capabilities = (id<MTLDeviceStorageCapabilities>)commandBuffer.device;
        if (exporting && [(id)capabilities respondsToSelector:@selector(_supportsReadWritePixelFormat:)] &&
            ![capabilities _supportsReadWritePixelFormat:image.pixelFormat]) {
            [NSException raise:NSGenericException
                        format:@"MPSNDArray export needs Vulkan formatless storage image read and write support for pixel format %lu",
                               (unsigned long)image.pixelFormat];
        }
        available = MPSCheckedAdd(available, image.numberOfImages);
    }
    if (available < imageCount) {
        [NSException raise:NSInvalidArgumentException format:@"The image batch is smaller than the MPSNDArray"];
    }
    NSUInteger index = 0;
    for (MPSImage *image in images) {
        if (index >= imageCount) {
            break;
        }
        id<MTLTexture> texture = [image mpsBackingTexture];
        BOOL arrayTexture = texture.textureType == MTLTextureType2DArray;
        // Round before a Vulkan image store can use the driver's conversion mode.
        transfer.roundToHalf = image.featureChannelFormat == MPSImageFeatureChannelFormatFloat16;
        NSString *entry = exporting ? (arrayTexture ? @"mps_ndarray_to_array" : @"mps_ndarray_to_2d") :
                                   (arrayTexture ? @"mps_ndarray_from_array" : @"mps_ndarray_from_2d");
        id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(commandBuffer.device, imageTransferSource, entry) autorelease];
        NSUInteger firstChannel = [image mpsFeatureChannelOffset] + offset.channel;
        transfer.firstChannel = (uint32_t)(firstChannel % 4);
        NSUInteger covered = transfer.firstChannel + channels;
        transfer.slices = (uint32_t)(covered / 4 + (covered % 4 != 0));
        transfer.paddingFrom = 0;
        if (exporting) {
            MPSImage *root = image;
            while (root.parent) {
                root = root.parent;
            }
            NSUInteger slice = ([image mpsFirstSlice] + firstChannel / 4) % [root mpsSliceStride];
            NSUInteger live = root.featureChannels - slice * 4;
            if (live % 4 && transfer.slices == (live + 3) / 4) {
                transfer.paddingFrom = (uint32_t)live;
            }
        }
        MTLSize grid = MTLSizeMake(width, height, transfer.slices);
        MTLSize group = MTLSizeMake(pipeline.threadExecutionWidth, 1, 1);
        id<MTLBuffer> indirect = MPSPreparePredicateDispatch(commandBuffer, grid, group);
        MPSImageKeepAlive(commandBuffer, @[pipeline, buffer, texture]);
        id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
        if (!encoder) {
            [NSException raise:NSGenericException format:@"Couldn't create the MPSNDArray image transfer encoder"];
        }
        [encoder setComputePipelineState:pipeline];
        [encoder setTexture:texture atIndex:0];
        [encoder setBuffer:buffer offset:0 atIndex:0];
        for (NSUInteger local = 0; local < image.numberOfImages && index < imageCount; local++, index++) {
            transfer.image = (uint32_t)index;
            transfer.firstSlice = (uint32_t)([image mpsFirstSlice] + local * [image mpsSliceStride] + firstChannel / 4);
            [encoder setBytes:&transfer length:sizeof(transfer) atIndex:1];
            MPSDispatchThreads(encoder, grid, group, indirect);
        }
        [encoder endEncoding];
        if (!exporting) {
            [image mpsConsumeRead];
        }
    }
    if (exporting) {
        [array mpsConsumeRead];
    }
}

void MPSNDArrayTransferBuffer(MPSNDArray *array, id<MTLCommandBuffer> commandBuffer, id<MTLBuffer> buffer,
                              MPSDataType type, NSUInteger offset, const NSInteger *rowStrides, BOOL exporting) {
    [array mpsCheckCommandBuffer:commandBuffer];
    MPSNDArrayLayout layout = array.mpsLayout;
    MPSNDArrayLayout other = bufferLayout(layout, type, offset, rowStrides);
    if (exporting) {
        MPSNDArrayCopy(commandBuffer, array.mpsBuffer, buffer, array.dataType, type, layout, other);
        [array mpsConsumeRead];
    } else {
        MPSNDArrayCopy(commandBuffer, buffer, array.mpsBuffer, type, array.dataType, other, layout);
    }
}
#endif
