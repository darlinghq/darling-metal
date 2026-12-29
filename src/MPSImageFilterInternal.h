// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageInternal.h"

#if __OBJC2__
typedef struct {
    uint32_t width, height, originX, originY;
    int32_t offsetX, offsetY;
    uint32_t edgeMode, kind;
} MPSFilterRegion;

static inline BOOL MPSFilterRegionForTextures(MPSUnaryImageKernel *kernel, id<MTLCommandBuffer> commandBuffer,
                                              id<MTLTexture> source, id<MTLTexture> destination,
                                              MPSFilterRegion *region) {
    const id<MTLTexture> textures[] = {source, destination};
    MPSImageCheckTextures(kernel, commandBuffer, textures, 1, 2);
    MTLRegion clip;
    if (!MPSImageClip(kernel.clipRect, destination, &clip)) {
        return NO;
    }
    *region = (MPSFilterRegion) {
        clip.size.width, clip.size.height, clip.origin.x, clip.origin.y,
        MPSImageShaderOffset(kernel.offset.x), MPSImageShaderOffset(kernel.offset.y), (uint32_t)kernel.edgeMode, 0,
    };
    return YES;
}

static inline id<MTLBuffer> MPSFilterBuffer(id<MTLCommandBuffer> commandBuffer, const void *bytes, NSUInteger length) {
    id<MTLBuffer> buffer = bytes
        ? [commandBuffer.device newBufferWithBytes:bytes length:length options:MTLResourceStorageModeShared]
        : [commandBuffer.device newBufferWithLength:length options:MTLResourceStorageModePrivate];
    if (!buffer) {
        [NSException raise:NSGenericException format:@"Couldn't allocate an MPS image filter buffer"];
    }
    [buffer autorelease];
    MPSImageKeepAlive(commandBuffer, @[buffer]);
    return buffer;
}

__attribute__((visibility("hidden"))) void MPSFilterEncodeLineGradient(id<MTLCommandBuffer> commandBuffer,
    id<MTLTexture> source, id<MTLTexture> gradient, MTLOrigin sourceOrigin);

static inline void MPSFilterDispatch(id<MTLCommandBuffer> commandBuffer, NSString *shader, NSString *entry,
                                      const id<MTLTexture> *textures, NSUInteger count, const void *params,
                                      NSUInteger length, id<MTLBuffer> buffer, NSUInteger width, NSUInteger height) {
    id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(commandBuffer.device, shader, entry) autorelease];
    MPSImageDispatch(commandBuffer, pipeline, textures, count, params, length, buffer, width, height);
}

// Darling archives store properties as scalar fields.
static inline void MPSFilterEncodeRegion(NSCoder *coder, MTLRegion region, NSString *key) {
    [coder encodeInt64:region.origin.x forKey:[key stringByAppendingString:@".x"]];
    [coder encodeInt64:region.origin.y forKey:[key stringByAppendingString:@".y"]];
    [coder encodeInt64:region.origin.z forKey:[key stringByAppendingString:@".z"]];
    [coder encodeInt64:region.size.width forKey:[key stringByAppendingString:@".width"]];
    [coder encodeInt64:region.size.height forKey:[key stringByAppendingString:@".height"]];
    [coder encodeInt64:region.size.depth forKey:[key stringByAppendingString:@".depth"]];
}

static inline MTLRegion MPSFilterDecodeRegion(NSCoder *coder, NSString *key) {
    if (![coder containsValueForKey:[key stringByAppendingString:@".x"]]) {
        return MPSRectNoClip;
    }
    return MTLRegionMake3D([coder decodeInt64ForKey:[key stringByAppendingString:@".x"]],
                           [coder decodeInt64ForKey:[key stringByAppendingString:@".y"]],
                           [coder decodeInt64ForKey:[key stringByAppendingString:@".z"]],
                           [coder decodeInt64ForKey:[key stringByAppendingString:@".width"]],
                           [coder decodeInt64ForKey:[key stringByAppendingString:@".height"]],
                           [coder decodeInt64ForKey:[key stringByAppendingString:@".depth"]]);
}

typedef NS_ENUM(uint32_t, MPSFilterPixelType) {
    MPSFilterPixelFloat, MPSFilterPixelSigned, MPSFilterPixelUnsigned,
};

static inline MPSFilterPixelType MPSFilterTexturePixelType(MTLPixelFormat format) {
    switch (format) {
        case MTLPixelFormatR8Sint:
        case MTLPixelFormatRG8Sint:
        case MTLPixelFormatRGBA8Sint:
        case MTLPixelFormatR16Sint:
        case MTLPixelFormatRG16Sint:
        case MTLPixelFormatRGBA16Sint:
        case MTLPixelFormatR32Sint:
        case MTLPixelFormatRG32Sint:
        case MTLPixelFormatRGBA32Sint:
            return MPSFilterPixelSigned;
        case MTLPixelFormatR8Uint:
        case MTLPixelFormatRG8Uint:
        case MTLPixelFormatRGBA8Uint:
        case MTLPixelFormatR16Uint:
        case MTLPixelFormatRG16Uint:
        case MTLPixelFormatRGBA16Uint:
        case MTLPixelFormatR32Uint:
        case MTLPixelFormatRG32Uint:
        case MTLPixelFormatRGBA32Uint:
        case MTLPixelFormatRGB10A2Uint:
            return MPSFilterPixelUnsigned;
        default:
            return MPSFilterPixelFloat;
    }
}

static inline NSUInteger MPSFilterChannels(MTLPixelFormat format) {
    switch (format) {
        case MTLPixelFormatA8Unorm:
        case MTLPixelFormatR8Unorm:
        case MTLPixelFormatR8Unorm_sRGB:
        case MTLPixelFormatR8Snorm:
        case MTLPixelFormatR16Unorm:
        case MTLPixelFormatR16Snorm:
        case MTLPixelFormatR16Float:
        case MTLPixelFormatR32Float:
            return 1;
        case MTLPixelFormatRG8Unorm:
        case MTLPixelFormatRG8Unorm_sRGB:
        case MTLPixelFormatRG8Snorm:
        case MTLPixelFormatRG16Unorm:
        case MTLPixelFormatRG16Snorm:
        case MTLPixelFormatRG16Float:
        case MTLPixelFormatRG32Float:
            return 2;
        case MTLPixelFormatRG11B10Float:
        case MTLPixelFormatRGB9E5Float:
            return 3;
        case MTLPixelFormatRGBA8Unorm:
        case MTLPixelFormatRGBA8Unorm_sRGB:
        case MTLPixelFormatRGBA8Snorm:
        case MTLPixelFormatBGRA8Unorm:
        case MTLPixelFormatBGRA8Unorm_sRGB:
        case MTLPixelFormatRGB10A2Unorm:
        case MTLPixelFormatRGBA16Unorm:
        case MTLPixelFormatRGBA16Snorm:
        case MTLPixelFormatRGBA16Float:
        case MTLPixelFormatRGBA32Float:
            return 4;
        default:
            [NSException raise:NSInvalidArgumentException format:@"Unsupported MPS filter pixel format %lu", (unsigned long)format];
            return 0;
    }
}

static inline BOOL MPSFilterIsEightBitColor(MTLPixelFormat format) {
    switch (format) {
        case MTLPixelFormatA8Unorm:
        case MTLPixelFormatR8Unorm:
        case MTLPixelFormatR8Unorm_sRGB:
        case MTLPixelFormatR8Snorm:
        case MTLPixelFormatRG8Unorm:
        case MTLPixelFormatRG8Unorm_sRGB:
        case MTLPixelFormatRG8Snorm:
        case MTLPixelFormatB5G6R5Unorm:
        case MTLPixelFormatA1BGR5Unorm:
        case MTLPixelFormatABGR4Unorm:
        case MTLPixelFormatBGR5A1Unorm:
        case MTLPixelFormatRGBA8Unorm:
        case MTLPixelFormatRGBA8Unorm_sRGB:
        case MTLPixelFormatRGBA8Snorm:
        case MTLPixelFormatBGRA8Unorm:
        case MTLPixelFormatBGRA8Unorm_sRGB:
            return YES;
        default:
            return NO;
    }
}

static inline BOOL MPSFilterWindowValid(NSUInteger width, NSUInteger height) {
    return width && height && width <= INT32_MAX && height <= INT32_MAX / width;
}

static inline NSData *MPSFilterWeights(NSUInteger width, NSUInteger height, const float *weights) {
    if (!MPSFilterWindowValid(width, height) || !(width & 1) || !(height & 1) || !weights) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS filter weights or dimensions"];
    }
    return [NSData dataWithBytes:weights length:width * height * sizeof(float)];
}

static inline NSData *MPSFilterDecodeWeights(NSCoder *coder, NSUInteger width, NSUInteger height, BOOL requiresOdd) {
    NSData *weights = [coder decodeObjectOfClass:[NSData class] forKey:@"weights"];
    if (!MPSFilterWindowValid(width, height) || (requiresOdd && (!(width & 1) || !(height & 1))) ||
        weights.length != width * height * sizeof(float)) {
        [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS filter weights in archive"];
    }
    return weights;
}

static inline MPSRegion MPSFilterWindowSourceRegion(MPSUnaryImageKernel *kernel, MTLSize size,
                                                    NSUInteger width, NSUInteger height) {
    MPSRegion region = MPSImageSourceRegion(kernel.clipRect, size, kernel.offset);
    if (region.size.width > 0 && region.size.height > 0) {
        region.origin.x -= width / 2;
        region.origin.y -= height / 2;
        region.size.width += width - 1;
        region.size.height += height - 1;
    }
    return region;
}
#endif
