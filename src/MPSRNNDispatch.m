// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSRNNInternal.h"

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/matrix-compute.metal.inc"
#include "mps/cnn-activation.metal.inc"
#include "mps/rnn-transfer.metal.inc"
#include "mps/rnn-forward.metal.inc"
#include "mps/rnn-backward.metal.inc"
;

id<MTLBuffer> RNNBuffer(id<MTLDevice> device, NSUInteger elements) {
    NSUInteger size = MPSCheckedMultiply(MAX(1, elements), sizeof(float));
    CNNSize(size);
    id<MTLBuffer> buffer = [[device newBufferWithLength:size options:MTLResourceStorageModePrivate] autorelease];
    CNNRequire(buffer != nil, @"Could not allocate an RNN intermediate buffer");
    return buffer;
}

static MTLSize linearGrid(NSUInteger elements) {
    CNNSize(elements);
    return MTLSizeMake(MIN(elements, RNNDispatchWidth), (elements + RNNDispatchWidth - 1) / RNNDispatchWidth, 1);
}

void RNNDispatch(MPSKernel *kernel, id<MTLCommandBuffer> command, NSString *name,
                 const void *parameters, NSUInteger length, NSArray<id<MTLBuffer>> *buffers, NSUInteger elements) {
    CNNDispatch(kernel, command, shader, name, nil, nil, parameters, length, buffers, NULL,
        linearGrid(elements));
}

MPSMatrixBinding RNNBind(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSMatrix *matrix,
                        MTLOrigin origin, NSUInteger rows, NSUInteger columns, NSUInteger extraBytes) {
    MPSMatrixBinding binding = MPSMatrixBind(kernel, command, matrix, origin, rows, columns, MPSMatrixFloat);
    // GUESS: A matrix byte offset must align to the element it addresses.
    NSUInteger bytes = (matrix.dataType & 65535) / 8;
    binding.offset = MPSCheckedAdd(binding.offset, extraBytes);
    CNNRequire(binding.batches == 1 && binding.offset % bytes == 0 &&
        MPSCheckedAdd(binding.offset, binding.span) <= binding.buffer.length, @"Invalid RNN matrix layout or byte offset");
    return binding;
}

void RNNRequireDisjoint(MPSMatrixBinding destination, const MPSMatrixBinding *sources, NSUInteger count) {
    for (NSUInteger i = 0; i < count; ++i) {
        CNNRequire(MPSMatrixDisjoint(destination, sources[i], 0, 1),
            @"An RNN destination matrix overlaps a source or another direction's destination");
    }
}

void RNNTransfer(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSMatrixBinding matrix, id<MTLBuffer> packed,
                 NSUInteger rows, NSUInteger columns, NSUInteger offset, NSUInteger stride, uint32_t mode) {
    RNNMatrixTransfer p = {CNNSize(rows), CNNSize(columns), matrix.layout.stride, matrix.layout.type,
        CNNSize(offset), CNNSize(stride), mode};
    const NSUInteger bindings[] = {matrix.offset, 0};
    NSUInteger elements = MPSCheckedMultiply(rows, columns);
    CNNDispatch(kernel, command, shader, @"rnnMatrixTransfer", nil, nil, &p, sizeof(p),
        @[matrix.buffer, packed], bindings, linearGrid(elements));
}

MPSMatrixDescriptor *RNNMatrixDescriptor(NSUInteger rows, NSUInteger columns, MPSDataType type) {
    return [MPSMatrixDescriptor matrixDescriptorWithRows:rows columns:columns
        rowBytes:[MPSMatrixDescriptor rowBytesForColumns:columns dataType:type] dataType:type];
}

NSUInteger RNNSites(RNNGeometry geometry) {
    return MPSCheckedMultiply(MPSCheckedMultiply(geometry.width, geometry.height), geometry.images);
}

void RNNImageLoad(MPSRNNImageInferenceLayer *kernel, id<MTLCommandBuffer> command, MPSImage *image,
                  id<MTLBuffer> packed, NSUInteger channels, NSUInteger offset, BOOL external) {
    CNNSource source = external ? *[kernel mpsSourceAtIndex:0] : (CNNSource){.channelLimit = NSUIntegerMax};
    // GUESS: Use a centered, unit-stride convolution on the full image and translate the external input.
    MPSOffset shift = source.offset;
    source.offset.z = 0;
    source.channelLimit = MIN(channels, source.channelLimit);
    CNNRequire(CNNChannels(image, &source) == channels, @"The RNN source image has too few channels");
    RNNImageTransfer p = {.source = CNNImage(image, source, image.numberOfImages),
        .width = CNNSize(image.width), .height = CNNSize(image.height), .images = CNNSize(image.numberOfImages),
        .channels = CNNSize(channels), .offset = CNNSize(offset), .imageShift = MPSImageShaderOffset(shift.z)};
    CNNDispatch(kernel, command, shader, @"rnnImageLoad", @[image], nil, &p, sizeof(p), @[packed], NULL,
        MTLSizeMake(p.width, p.height, CNNSize(MPSCheckedMultiply(p.images, p.channels))));
}

void RNNImageStore(MPSRNNImageInferenceLayer *kernel, id<MTLCommandBuffer> command, MPSImage *image,
                   id<MTLBuffer> packed, NSUInteger channels, NSUInteger offset, BOOL external) {
    CNNOutputInfo destination = external ? CNNOutput(kernel, image, channels) :
        (CNNOutputInfo){.width = CNNSize(image.width), .height = CNNSize(image.height),
            .count = CNNSize(image.numberOfImages), .channels = CNNSize(channels),
            .channelStart = CNNSize(image.mpsFeatureChannelOffset), .firstSlice = CNNSize(image.mpsFirstSlice),
            .sliceStride = CNNSize(image.mpsSliceStride), .validChannels = CNNSize(image.featureChannels)};
    RNNImageTransfer p = {.destination = destination, .width = CNNSize(image.width), .height = CNNSize(image.height),
        .images = CNNSize(image.numberOfImages), .channels = CNNSize(channels), .offset = CNNSize(offset)};
    CNNDispatch(kernel, command, shader, @"rnnImageStore", nil, image, &p, sizeof(p), @[packed], NULL, CNNGrid(destination));
}
#endif
