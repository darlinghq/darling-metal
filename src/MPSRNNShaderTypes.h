// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSRNNShaderTypes_h
#define MPSRNNShaderTypes_h

#include "MPSCNNShaderTypes.h"

enum { RNNWeightInput, RNNWeightRecurrent, RNNWeightMemory, RNNWeightBias };
enum { RNNSingleGate, RNNGRU, RNNLSTM };
enum { RNNDispatchWidth = 32768 };
// Each tape plane stores one row-major value for every site and output feature.
enum { RNNHidden, RNNCell, RNNPreactivation, RNNGateValue = 6, RNNTapePlanes = 10 };
enum { RNNLoadMatrix, RNNStoreMatrix, RNNAddMatrix, RNNZeroMatrix };

typedef struct {
    uint32_t offset, columns, width, height, dilationX, dilationY, groups;
} RNNWeight;

typedef struct {
    RNNWeight weights[16];
    CNNActivation activation[5];
    uint32_t slopes[4];
    uint32_t input, output, cell, unitInput, diagonal, flip, count;
    float pnorm;
} RNNConfig;

typedef struct {
    uint32_t width, height, sites, active, previous, edge;
    uint32_t carry;
} RNNStep;

typedef struct {
    uint32_t rows, columns, rowBytes, type, offset, stride, mode;
} RNNMatrixTransfer;

typedef struct {
    CNNImageInfo source;
    CNNOutputInfo destination;
    uint32_t width, height, images, channels, offset, mode;
    int32_t imageShift;
} RNNImageTransfer;

typedef struct {
    uint32_t sites, forward, backward, mode;
} RNNCombine;

#endif
