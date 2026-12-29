// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNInternal.h"

#if __OBJC2__
#import <Metal/MTLDeviceStorageCapabilities.h>

void CNNRequire(BOOL condition, NSString *message) {
    if (!condition) {
        [NSException raise:NSInvalidArgumentException format:@"%@", message];
    }
}

uint32_t CNNSize(NSUInteger value) {
    CNNRequire(value <= INT32_MAX, @"CNN dimensions must fit signed 32-bit shader coordinates");
    return (uint32_t)value;
}

void CNNSetWindow(CNNSource *source, NSUInteger width, NSUInteger height, NSUInteger strideX,
                  NSUInteger strideY, NSUInteger dilationX, NSUInteger dilationY) {
    CNNRequire(width && height && strideX && strideY && dilationX && dilationY,
        @"CNN window sizes, strides and dilation rates must be positive");
    CNNSize(MPSCheckedAdd(MPSCheckedMultiply(width - 1, dilationX), 1));
    CNNSize(MPSCheckedAdd(MPSCheckedMultiply(height - 1, dilationY), 1));
    CNNSize(strideX);
    CNNSize(strideY);
    source->width = width;
    source->height = height;
    source->strideX = strideX;
    source->strideY = strideY;
    source->dilationX = dilationX;
    source->dilationY = dilationY;
}

NSUInteger CNNChannels(MPSImage *image, const CNNSource *source) {
    CNNRequire(source->channelOffset % 4 == 0 && source->channelOffset < image.featureChannels,
        @"CNN source channel offset must be a multiple of four inside the image");
    return MIN(image.featureChannels - source->channelOffset, source->channelLimit);
}

CNNImageInfo CNNImage(MPSImage *image, CNNSource source, NSUInteger images) {
    CNNRequire(source.offset.z >= 0 && (NSUInteger)source.offset.z <= image.numberOfImages &&
        images <= image.numberOfImages - (NSUInteger)source.offset.z, @"CNN source image range is out of bounds");
    CNNRequire(source.edge <= MPSImageEdgeModeConstant, @"Invalid CNN edge mode");
    return (CNNImageInfo){
        CNNSize(image.width), CNNSize(image.height), CNNSize(CNNChannels(image, &source)),
        CNNSize(source.channelOffset + image.mpsFeatureChannelOffset), CNNSize(source.offset.z),
        CNNSize(image.mpsFirstSlice), CNNSize(image.mpsSliceStride), (uint32_t)source.edge,
        MPSImageShaderOffset(source.offset.x), MPSImageShaderOffset(source.offset.y),
        CNNSize(source.width), CNNSize(source.height), CNNSize(source.strideX), CNNSize(source.strideY),
        CNNSize(source.dilationX), CNNSize(source.dilationY),
    };
}

static MTLRegion clippedRegion(MTLRegion clip, MPSImage *image) {
    clip.origin.x = MIN(clip.origin.x, image.width);
    clip.origin.y = MIN(clip.origin.y, image.height);
    clip.origin.z = MIN(clip.origin.z, image.numberOfImages);
    clip.size.width = MIN(clip.size.width, image.width - clip.origin.x);
    clip.size.height = MIN(clip.size.height, image.height - clip.origin.y);
    clip.size.depth = MIN(clip.size.depth, image.numberOfImages - clip.origin.z);
    return clip;
}

CNNOutputInfo CNNOutput(id<MPSCNNInternal> kernel, MPSImage *image, NSUInteger channels) {
    MTLRegion clip = clippedRegion(kernel.clipRect, image);
    NSUInteger start = kernel.destinationFeatureChannelOffset;
    CNNRequire(start % 4 == 0 && start <= image.featureChannels &&
        channels <= image.featureChannels - start, @"CNN destination does not have the requested feature channels");
    return (CNNOutputInfo){
        CNNSize(clip.origin.x), CNNSize(clip.origin.y), CNNSize(clip.origin.z),
        CNNSize(clip.size.width), CNNSize(clip.size.height), CNNSize(clip.size.depth), CNNSize(channels),
        CNNSize(start + image.mpsFeatureChannelOffset), CNNSize(image.mpsFirstSlice), CNNSize(image.mpsSliceStride),
        image.featureChannelFormat == MPSImageFeatureChannelFormatFloat16,
        image.parent ? UINT32_MAX : CNNSize(image.featureChannels),
    };
}

MTLSize CNNGrid(CNNOutputInfo out) {
    NSUInteger slices = (out.channelStart % 4 + out.channels + 3UL) / 4;
    return MTLSizeMake(out.width, out.height, out.channels ? MPSCheckedMultiply(slices, out.count) : 0);
}

static id<MTLTexture> arrayView(MPSImage *image) {
    id<MTLTexture> texture = image.mpsBackingTexture;
    if (texture.textureType == MTLTextureType2DArray) {
        return texture;
    }
    id<MTLTexture> view = [[texture newTextureViewWithPixelFormat:texture.pixelFormat
        textureType:MTLTextureType2DArray levels:NSMakeRange(0, 1) slices:NSMakeRange(0, 1)] autorelease];
    CNNRequire(view != nil, @"The CNN image needs a 2D array texture view");
    return view;
}

void CNNDispatch(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer, NSString *shader, NSString *name,
                 NSArray<MPSImage *> *sources, MPSImage *destination, const void *params, NSUInteger length,
                 NSArray<id<MTLBuffer>> *buffers, const NSUInteger *offsets, MTLSize grid) {
    if (!grid.width || !grid.height || !grid.depth) {
        return;
    }
    NSMutableArray *textures = [NSMutableArray arrayWithCapacity:sources.count + 1];
    for (MPSImage *source in sources) {
        [textures addObject:arrayView(source)];
    }
    if (destination) {
        id<MTLDeviceStorageCapabilities> capabilities = (id<MTLDeviceStorageCapabilities>)kernel.device;
        if ([(id)capabilities respondsToSelector:@selector(_supportsReadWritePixelFormat:)]) {
            CNNRequire([capabilities _supportsReadWritePixelFormat:destination.pixelFormat],
                @"CNN destination requires Vulkan storage-image read and write without a format");
        }
        [textures addObject:arrayView(destination)];
    }
    id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(kernel.device, shader, name) autorelease];
    MTLSize group = MTLSizeMake(MAX(pipeline.threadExecutionWidth, 1), 1, 1);
    id<MTLBuffer> indirect = MPSPreparePredicateDispatch(commandBuffer, grid, group);
    MPSImageKeepAlive(commandBuffer, textures);
    MPSImageKeepAlive(commandBuffer, @[pipeline]);
    if (buffers) {
        MPSImageKeepAlive(commandBuffer, buffers);
    }

    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    CNNRequire(encoder != nil, @"Could not open a CNN compute encoder");
    encoder.label = kernel.label;
    [encoder setComputePipelineState:pipeline];
    for (NSUInteger i = 0; i < textures.count; ++i) {
        [encoder setTexture:[textures objectAtIndex:i] atIndex:i];
    }
    [encoder setBytes:params length:length atIndex:0];
    for (NSUInteger i = 0; i < buffers.count; ++i) {
        [encoder setBuffer:[buffers objectAtIndex:i] offset:offsets ? offsets[i] : 0 atIndex:i + 1];
    }
    if (indirect) {
        MPSDispatchThreads(encoder, grid, group, indirect);
    } else {
        MTLSize groups = MTLSizeMake((grid.width + group.width - 1) / group.width, grid.height, grid.depth);
        [encoder dispatchThreadgroups:groups threadsPerThreadgroup:group];
    }
    [encoder endEncoding];
}
#endif
