// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNShaderTypes_h
#define MPSCNNShaderTypes_h

#include <stdint.h>

typedef struct {
    uint32_t width, height, channels, channelStart, imageStart, firstSlice, sliceStride, edge;
    int32_t x, y;
    uint32_t windowX, windowY, strideX, strideY, dilationX, dilationY;
} CNNImageInfo;

typedef struct {
    uint32_t x, y, image, width, height, count, channels, channelStart, firstSlice, sliceStride, halfStorage, validChannels;
} CNNOutputInfo;

typedef struct {
    uint32_t type;
    float a, b, c;
} CNNActivation;

typedef struct {
    CNNImageInfo src, original;
    CNNOutputInfo dst;
    CNNActivation activation;
    int32_t gradientX, gradientY, sourceX, sourceY;
} CNNNeuronPass;

typedef struct {
    CNNImageInfo src, original;
    CNNOutputInfo dst;
    uint32_t operation, padX, padY, inputWidth, inputHeight;
    int32_t targetX, targetY;
} CNNPoolingPass;

typedef struct {
    CNNImageInfo src;
    CNNOutputInfo dst;
    uint32_t scaleX, scaleY, inputWidth, inputHeight, outputWidth, outputHeight, linear, corners;
    int32_t targetX, targetY;
} CNNUpsamplingPass;

typedef struct {
    CNNImageInfo src, original;
    CNNOutputInfo dst;
    float alpha;
} CNNGramPass;

typedef struct {
    CNNImageInfo src, original;
    CNNOutputInfo dst;
    CNNActivation activation;
    uint32_t inputs, outputs, groups, multiplier, subPixel, type, beta, halfAccumulator;
    int32_t transposed, kernelX, kernelY, targetX, targetY;
    uint32_t gradientWidth, gradientHeight, gradientCount, addGradient;
    uint32_t inputBias, inputScale, outputScale;
} CNNConvolutionPass;

#endif
