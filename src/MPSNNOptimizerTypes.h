// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNNOptimizerTypes_h
#define MPSNNOptimizerTypes_h

#include <stdint.h>

typedef struct {
    uint32_t offset, rowBytes, matrixBytes, type;
} MPSNNOptimizerLayout;

typedef struct {
    MPSNNOptimizerLayout layout[6];
    uint32_t columns, rows, matrices, kind, regularization, clip, nesterov, copyValues;
    float rate, rescale, minimum, maximum, penalty, first, second, epsilon;
} MPSNNOptimizerPass;

#endif
