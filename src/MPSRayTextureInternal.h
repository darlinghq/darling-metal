// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSRayTextureInternal_h
#define MPSRayTextureInternal_h

#import <Metal/MTLDeviceStorageCapabilities.h>
#import <Metal/MTLPixelFormatInfo.h>

#if __OBJC2__
static inline void MPSRayCheckFloatTexture(id<MTLTexture> texture, NSUInteger channels) {
    MTLPixelFormatInfo info = MTLPixelFormatGetInfo(texture.pixelFormat);
    if (!texture || info.blockWidth < channels || (info.typeFlags & 3) == 0) {
        [NSException raise:NSInvalidArgumentException format:@"MPS requires a float-readable texture with at least %lu channels",
            (unsigned long)channels];
    }
}

static inline void MPSRayCheckFrameTexture(id<MTLTexture> texture) {
    MTLPixelFormat format = texture.pixelFormat;
    if (format != MTLPixelFormatR32Uint && format != MTLPixelFormatRG32Uint && format != MTLPixelFormatRGBA32Uint) {
        [NSException raise:NSInvalidArgumentException format:@"MPSSVGF frame count requires 32-bit unsigned integer channels"];
    }
}

static inline void MPSRayCheckTextureWrite(id<MTLTexture> texture) {
    id<MTLDeviceStorageCapabilities> device = (id<MTLDeviceStorageCapabilities>)texture.device;
    if ([(id)device respondsToSelector:@selector(_supportsFormatlessShaderWrites:)] &&
        ![device _supportsFormatlessShaderWrites:texture.pixelFormat]) {
        [NSException raise:NSGenericException format:@"MPS destination format %lu requires VK_FORMAT_FEATURE_2_STORAGE_WRITE_WITHOUT_FORMAT_BIT",
            (unsigned long)texture.pixelFormat];
    }
}
#endif
#endif
