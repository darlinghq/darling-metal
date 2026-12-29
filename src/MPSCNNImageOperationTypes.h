// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNImageOperationTypes_h
#define MPSCNNImageOperationTypes_h

#include "MPSCNNShaderTypes.h"

typedef struct {
    CNNImageInfo src, other;
    CNNOutputInfo dst;
    uint32_t axis, operation, windowX, windowY, strideX, strideY;
    int32_t srcX, srcY, otherX, otherY;
    uint32_t width, height, otherWidth, otherHeight;
    float weight;
} CNNReducePass;

typedef struct {
    CNNImageInfo src, other;
    CNNOutputInfo dst;
    uint32_t logarithmic;
} CNNSoftMaxPass;

typedef struct {
    CNNImageInfo src, other;
    CNNOutputInfo dst;
    uint32_t operation, width, height, before, corners, regions, imageBase;
    uint32_t clipX, clipY, clipWidth, clipHeight, channelBase, channelCount;
    int32_t shiftX, shiftY;
    float fill;
} CNNGeometryPass;

typedef struct {
    CNNImageInfo src, other;
    CNNOutputInfo dst;
    uint32_t operation, compare, srcStride, otherStride, hasMask, secondary;
    uint32_t targetWidth, targetHeight, targetChannels, maskWidth, maskHeight, maskChannels;
    uint32_t targetStrideX, targetStrideY, targetStrideC, clipX, clipY, clipWidth, clipHeight;
    uint32_t maskFirstImage, maskImageCount, targetFirstImage;
    int32_t targetX, targetY;
    float primaryScale, secondaryScale, bias, minimum, maximum, threshold;
} CNNArithmeticPass;

typedef struct {
    CNNImageInfo src;
    CNNOutputInfo dst;
    uint32_t strideX, strideY, strideC, seed, sequence, width, height, channels, writeMask;
    int32_t maskX, maskY;
    uint32_t maskImage, maskChannel, clipX, clipY, clipWidth, clipHeight;
    uint32_t clipImage, clipCount, gradientCount;
    float probability;
} CNNDropoutPass;

typedef struct {
    float alpha, beta, delta, p0, pm, ps;
} CNNLocalConfig;

typedef struct {
    CNNImageInfo src, grad;
    CNNOutputInfo dst;
    CNNLocalConfig config;
    uint32_t operation, kw, kh, width, height, count, clipX, clipY;
} CNNLocalPass;

enum { CNNNormTilePixels = 128 };

typedef struct {
    CNNImageInfo src, grad;
    CNNOutputInfo dst;
    CNNActivation activation;
    uint32_t groups, tiles, images, batch, accumulate, statisticsGradient;
    uint32_t width, height, imageBase, clipX, clipY, clipWidth, clipHeight;
    float epsilon;
} CNNNormPass;

#endif
