// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNLossTypes_h
#define MPSCNNLossTypes_h

#include "MPSCNNShaderTypes.h"

typedef struct {
    CNNImageInfo prediction, labels, weights, incoming;
    CNNOutputInfo dst;
    uint32_t type, reduction, mode, weightPresent, gradPresent, classes;
    uint32_t images, slot, slots, suppress;
    float weight, smoothing, epsilon, delta;
} CNNLossPass;

typedef struct {
    CNNOutputInfo dst;
    float value;
} CNNGradientFillPass;

#endif
