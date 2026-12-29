// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageFilterInternal.h"
#import "MPSMatrixInternal.h"
#import "MPSTemporaryResources.h"
#import <Metal/MTLDeviceStorageCapabilities.h>
#import <Metal/stubs.h>

#if __OBJC2__
static NSString *const copyShader = @""
#include "mps/ndarray-transfer.metal.inc"
#include "mps/filter-copy.metal.inc"
;

typedef struct {
    uint32_t width, height, channels, firstChannel;
    uint32_t slice, base, planar, type;
} MPSImageCopyPass;

static MPSDataType imageChannelType(MPSImage *image) {
    switch (image.featureChannelFormat) {
        case MPSImageFeatureChannelFormatUnorm8: return MPSDataTypeUnorm8;
        case MPSImageFeatureChannelFormatFloat16: return MPSDataTypeFloat16;
        case MPSImageFeatureChannelFormatFloat32: return MPSDataTypeFloat32;
        default: return MPSDataTypeInvalid;
    }
}

static BOOL needsExistingLanes(MPSImage *image, NSUInteger slice, NSUInteger firstChannel) {
    if (!image.parent) {
        return NO;
    }
    NSUInteger last = firstChannel + image.featureChannels;
    return (slice == 0 && firstChannel != 0) || (slice == (last - 1) / 4 && last % 4 != 0);
}

static void encodeCopy(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer, MPSImageBatch *images,
                       MPSMatrix *matrix, MTLOrigin origin, NSUInteger batch, MPSDataLayout layout, BOOL toImage, BOOL batched) {
    if (!matrix || !images || !kernel.device || commandBuffer.device != kernel.device ||
        matrix.device != kernel.device || batch >= matrix.matrices || origin.z || origin.x > matrix.rows ||
        origin.y > matrix.columns) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid matrix layout, origin, or device for MPS image copy"];
    }
    [matrix mpsCheckCommandBuffer:commandBuffer];
    id<MTLDeviceStorageCapabilities> capabilities = (id<MTLDeviceStorageCapabilities>)kernel.device;
    if ([(id)capabilities respondsToSelector:@selector(_supportsShaderByteAddressing)] &&
        ![capabilities _supportsShaderByteAddressing]) {
        [NSException raise:NSGenericException format:@"MPS image copy requires Vulkan storageBuffer8BitAccess and shaderInt8"];
    }
    NSUInteger bytes = (matrix.dataType & 0xFFFF) / 8;
    NSUInteger start = MPSCheckedAdd(MPSCheckedAdd(matrix.offset, MPSCheckedMultiply(batch, matrix.matrixBytes)),
                                     MPSCheckedMultiply(origin.y, bytes));
    NSUInteger row = origin.x;
    MPSImage *first = images.firstObject;
    for (MPSImage *image in images) {
        [image mpsCheckCommandBuffer:commandBuffer];
        if (matrix.dataType == MPSDataTypeInvalid || matrix.dataType != imageChannelType(image)) {
            [NSException raise:NSInvalidArgumentException format:@"MPS image and matrix must have the same scalar type"];
        }
        if (batched && (image.numberOfImages != 1 || image.width != first.width ||
                        image.height != first.height || image.featureChannels != first.featureChannels)) {
            [NSException raise:NSInvalidArgumentException format:@"MPS matrix copy batches require equally sized single images"];
        }
        NSUInteger elements = MPSCheckedMultiply(MPSCheckedMultiply(image.width, image.height), image.featureChannels);
        if (image.numberOfImages > matrix.rows - row || elements > matrix.columns - origin.y) {
            [NSException raise:NSInvalidArgumentException format:@"MPS image copy is outside the matrix dimensions"];
        }
        row += image.numberOfImages;
        NSUInteger end = MPSCheckedAdd(MPSCheckedAdd(start, MPSCheckedMultiply(row - 1, matrix.rowBytes)),
                                      MPSCheckedMultiply(elements, bytes));
        if (end > matrix.data.length || end > INT32_MAX / 8) {
            [NSException raise:NSInvalidArgumentException format:@"MPS image copy exceeds the matrix buffer bit offset range"];
        }
        if (toImage && image.parent && ([image mpsFeatureChannelOffset] || image.featureChannels % 4) &&
            [(id)capabilities respondsToSelector:@selector(_supportsReadWritePixelFormat:)] &&
            ![capabilities _supportsReadWritePixelFormat:image.pixelFormat]) {
            [NSException raise:NSGenericException
                        format:@"MPS image view copy requires Vulkan formatless storage image read and write support"];
        }
    }

    MPSImageKeepAlive(commandBuffer, @[matrix.data]);
    row = origin.x;
    for (MPSImage *image in images) {
        id<MTLTexture> backing = [image mpsBackingTexture];
        NSUInteger firstChannel = [image mpsFeatureChannelOffset];
        NSUInteger slices = (firstChannel + image.featureChannels + 3) / 4;
        MPSImageCopyPass pass = {
            .width = (uint32_t)image.width, .height = (uint32_t)image.height, .channels = (uint32_t)image.featureChannels,
            .firstChannel = (uint32_t)firstChannel, .planar = layout == MPSDataLayoutFeatureChannelsxHeightxWidth,
            .type = (uint32_t)matrix.dataType,
        };
        for (NSUInteger local = 0; local < image.numberOfImages; local++, row++) {
            pass.base = (uint32_t)((start + row * matrix.rowBytes) * 8);
            for (NSUInteger slice = 0; slice < slices; slice++) {
                id<MTLTexture> texture = backing;
                if (backing.textureType == MTLTextureType2DArray) {
                    NSUInteger index = [image mpsFirstSlice] + local * [image mpsSliceStride] + slice;
                    texture = [[backing newTextureViewWithPixelFormat:backing.pixelFormat textureType:MTLTextureType2D
                                                               levels:NSMakeRange(0, 1) slices:NSMakeRange(index, 1)] autorelease];
                }
                if (!texture) {
                    [NSException raise:NSInvalidArgumentException format:@"Couldn't view the MPS image slice for matrix copy"];
                }
                MPSImageKeepAlive(commandBuffer, @[texture]);
                pass.slice = (uint32_t)slice;
                NSString *entry = toImage ? (needsExistingLanes(image, slice, firstChannel) ? @"mpsCopyToImageView" : @"mpsCopyToImage")
                                         : @"mpsCopyToMatrix";
                MPSFilterDispatch(commandBuffer, copyShader, entry, &texture, 1, &pass, sizeof(pass),
                                  matrix.data, pass.width, pass.height);
            }
        }
        if (!toImage) {
            [image mpsConsumeRead];
        }
    }
    if (toImage && images.count) {
        [matrix mpsConsumeRead];
    }
}

#define COPY_CODING(originProperty, batch) \
- (instancetype)initWithDevice:(id<MTLDevice>)device { \
    return [self initWithDevice:device dataLayout:MPSDataLayoutFeatureChannelsxHeightxWidth]; \
} \
- (instancetype)initWithDevice:(id<MTLDevice>)device dataLayout:(MPSDataLayout)layout { \
    if (layout != MPSDataLayoutHeightxWidthxFeatureChannels && layout != MPSDataLayoutFeatureChannelsxHeightxWidth) { \
        [self release]; \
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS matrix copy data layout"]; \
    } \
    if ((self = [super initWithDevice:device])) { \
        _dataLayout = layout; \
    } \
    return self; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        _dataLayout = [coder containsValueForKey:@"dataLayout"] ? [coder decodeIntegerForKey:@"dataLayout"] \
            : MPSDataLayoutFeatureChannelsxHeightxWidth; \
        if (_dataLayout != MPSDataLayoutHeightxWidthxFeatureChannels && _dataLayout != MPSDataLayoutFeatureChannelsxHeightxWidth) { \
            [self release]; \
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS matrix copy data layout in archive"]; \
        } \
        _##originProperty = MPSFilterDecodeRegion(coder, @"matrixOrigin").origin; \
        _##batch = [coder decodeInt64ForKey:@"matrixBatchIndex"]; \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [coder encodeInteger:_dataLayout forKey:@"dataLayout"]; \
    MPSFilterEncodeRegion(coder, (MTLRegion){_##originProperty, {0, 0, 0}}, @"matrixOrigin"); \
    [coder encodeInt64:_##batch forKey:@"matrixBatchIndex"]; \
} \
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    typeof(self) copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device dataLayout:_dataLayout]; \
    copy.originProperty = _##originProperty; \
    copy.batch = _##batch; \
    copy.label = self.label; \
    copy.options = self.options; \
    return copy; \
}

@implementation MPSImageCopyToMatrix
COPY_CODING(destinationMatrixOrigin, destinationMatrixBatchIndex)

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
            destinationMatrix:(MPSMatrix *)destinationMatrix {
    encodeCopy(self, commandBuffer, @[sourceImage], destinationMatrix, _destinationMatrixOrigin,
               _destinationMatrixBatchIndex, _dataLayout, NO, NO);
}

- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImages
                   destinationMatrix:(MPSMatrix *)destinationMatrix {
    encodeCopy(self, commandBuffer, sourceImages, destinationMatrix, _destinationMatrixOrigin,
               _destinationMatrixBatchIndex, _dataLayout, NO, YES);
}
@end

@implementation MPSMatrixCopyToImage
COPY_CODING(sourceMatrixOrigin, sourceMatrixBatchIndex)

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
             destinationImage:(MPSImage *)destinationImage {
    encodeCopy(self, commandBuffer, @[destinationImage], sourceMatrix, _sourceMatrixOrigin,
               _sourceMatrixBatchIndex, _dataLayout, YES, NO);
}

- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
                   destinationImages:(MPSImageBatch *)destinationImages {
    encodeCopy(self, commandBuffer, destinationImages, sourceMatrix, _sourceMatrixOrigin,
               _sourceMatrixBatchIndex, _dataLayout, YES, YES);
}
@end
#else
@implementation MPSImageCopyToMatrix
MTL_UNSUPPORTED_CLASS
@dynamic destinationMatrixOrigin, destinationMatrixBatchIndex, dataLayout;
@end
@implementation MPSMatrixCopyToImage
MTL_UNSUPPORTED_CLASS
@dynamic sourceMatrixOrigin, sourceMatrixBatchIndex, dataLayout;
@end
#endif
