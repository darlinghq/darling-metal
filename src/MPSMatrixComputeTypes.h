// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixComputeTypes_h
#define MPSMatrixComputeTypes_h

#include <stdint.h>

typedef struct {
    uint32_t stride, type;
} MPSMatrixLayout;

typedef struct {
    MPSMatrixLayout layout[9];
    uint32_t rows, columns, interior, flags;
    uint32_t index, neuron;
    float alpha, beta, a, b, c;
} MPSMatrixPass;

#endif
