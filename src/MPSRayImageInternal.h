// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSRayImageInternal_h
#define MPSRayImageInternal_h

#include <stdint.h>

typedef struct {
    uint32_t width, height, flags;
    float blendFactor;
} MPSTemporalAAParameters;

typedef struct {
    uint32_t width, height, flags, channels;
    uint32_t minimumFrames, estimateRadius, prefilterRadius, filterRadius, step;
    float depthWeight, normalWeight, luminanceWeight;
    float blend, threshold, estimateSigma, prefilterSigma, filterSigma;
} MPSSVGFParameters;

#ifdef __OBJC__
#import "MPSImageInternal.h"
#import "MPSRayTextureInternal.h"

#if __OBJC2__
static inline void MPSRayImageDispatch(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer,
                                       NSString *source, NSString *entry, const id<MTLTexture> *textures,
                                       NSUInteger inputs, NSUInteger count, const void *params, NSUInteger length) {
    MPSImageCheckTextures(kernel, commandBuffer, textures, inputs, count);
    NSUInteger width = textures[0].width, height = textures[0].height;
    if (width > INT32_MAX || height > INT32_MAX) {
        [NSException raise:NSInvalidArgumentException format:@"%@ texture dimensions exceed shader limits", kernel.class];
    }
    NSMutableArray *resources = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; ++i) {
        if (textures[i].width != width || textures[i].height != height) {
            [NSException raise:NSInvalidArgumentException format:@"%@ requires matching texture dimensions", kernel.class];
        }
        if (i >= inputs) MPSRayCheckTextureWrite(textures[i]);
        for (NSUInteger j = inputs; j < i; ++j) {
            if (textures[i] == textures[j]) {
                [NSException raise:NSInvalidArgumentException format:@"%@ requires distinct output textures", kernel.class];
            }
        }
        [resources addObject:textures[i]];
    }

    id<MTLComputePipelineState> pipeline = MPSImageNewPipeline(kernel.device, source, entry);
    BOOL debugGroup = (kernel.options & MPSKernelOptionsInsertDebugGroups) != 0;
    MPSImageKeepAlive(commandBuffer, resources);
    if (debugGroup) {
        [commandBuffer pushDebugGroup:kernel.label ?: NSStringFromClass(kernel.class)];
    }
    @try {
        MPSImageDispatch(commandBuffer, pipeline, textures, count, params, length, nil, width, height);
    } @finally {
        if (debugGroup) {
            [commandBuffer popDebugGroup];
        }
        [pipeline release];
    }
}
#endif
#endif
#endif
