// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#pragma once

#include <stdbool.h>
#include <stdint.h>

enum {
    MPSNDArrayKernelCopy,
    MPSNDArrayKernelGather,
    MPSNDArrayKernelGatherGradient,
    MPSNDArrayKernelSlice,
    MPSNDArrayKernelSliceGradient,
};

enum {
    MPSNDArrayKernelPlain,
    MPSNDArrayKernelAffine,
    MPSNDArrayKernelLUT,
    MPSNDArrayKernelVectorLUT,
};

enum {
    MPSNDArrayKernelZeroPoint = 1,
    MPSNDArrayKernelMinValue = 2,
    MPSNDArrayKernelImplicitZeroPoint = 4,
};

enum {
    MPSNDArrayProductGeneral,
    MPSNDArrayProductDense,
    MPSNDArrayProductQuantized,
};

enum { MPSNDArrayKernelInputCount = 8, MPSNDArrayKernelGridSide = 32768 };

typedef struct {
    uint64_t offset;
    uint64_t strides[16];
    uint32_t lengths[16], groupDivisors[16];
    uint32_t rank, reserved;
} MPSNDArrayKernelLayout;

typedef struct {
    MPSNDArrayKernelLayout layout[9];
    uint32_t type[9];
    uint32_t count, serial, predicate, reservedPredicate;
    uint32_t operation, axis;
    int32_t step[16];
    uint32_t multiply, addend;
    uint32_t scheme[2], flags[2], vectorAxis[2];
    float alpha, beta;
    uint32_t product, workCount, rowBlocks, batchBlocks, reserved;
} MPSNDArrayKernelPass;

static inline bool MPSNDArrayDenseMatrix(const MPSNDArrayKernelLayout *layout, uint32_t type) {
    if (layout->rank < 2 || (type != 0x10000010u && type != 0x10000020u)) {
        return false;
    }
    uint64_t bits = type & 65535u;
    if (layout->offset % bits) {
        return false;
    }
    unsigned int fast = layout->strides[0] == bits ? 0 : 1;
    unsigned int slow = 1 - fast;
    if (layout->strides[fast] != bits || layout->strides[slow] % bits ||
        layout->strides[slow] < bits * layout->lengths[fast]) {
        return false;
    }
    uint64_t span = bits * layout->lengths[fast];
    if (layout->lengths[slow] > 1) {
        span += (layout->lengths[slow] - 1) * layout->strides[slow];
    }
    for (unsigned int d = 2; d < layout->rank; d++) {
        if (layout->lengths[d] > 1) {
            if (layout->strides[d] % bits || layout->strides[d] < span) {
                return false;
            }
            span += (layout->lengths[d] - 1) * layout->strides[d];
        }
    }
    return true;
}

static inline uint32_t MPSNDArraySelectProduct(const MPSNDArrayKernelPass *pass, bool overlaps) {
    if (!pass->multiply || overlaps || pass->serial) {
        return MPSNDArrayProductGeneral;
    }
    if (pass->scheme[0] || pass->scheme[1]) {
        return MPSNDArrayProductQuantized;
    }
    if (MPSNDArrayDenseMatrix(&pass->layout[0], pass->type[0]) &&
        MPSNDArrayDenseMatrix(&pass->layout[1], pass->type[1]) &&
        MPSNDArrayDenseMatrix(&pass->layout[8], pass->type[8])) {
        return MPSNDArrayProductDense;
    }
    return MPSNDArrayProductGeneral;
}

static inline void MPSNDArrayPlanKernel(MPSNDArrayKernelPass *pass, bool overlaps) {
    pass->product = MPSNDArraySelectProduct(pass, overlaps);
    pass->workCount = pass->serial ? 1 : pass->count;
    pass->rowBlocks = 0;
    pass->batchBlocks = 0;
    uint32_t columns = pass->layout[8].lengths[0];
    if (pass->product != MPSNDArrayProductGeneral) {
        uint32_t rows = pass->layout[8].lengths[1];
        pass->rowBlocks = (columns + 3) / 4;
        uint32_t height = pass->product == MPSNDArrayProductDense ? 4 : 2;
        pass->batchBlocks = pass->rowBlocks * ((rows + height - 1) / height);
        pass->workCount = pass->count / (columns * rows) * pass->batchBlocks;
    } else if (!pass->serial && columns &&
               (pass->operation == MPSNDArrayKernelGather || pass->operation == MPSNDArrayKernelSlice ||
                (pass->operation == MPSNDArrayKernelGatherGradient && pass->axis != 0))) {
        pass->rowBlocks = (columns + 3) / 4;
        pass->workCount = pass->count / columns * pass->rowBlocks;
    }
    for (unsigned int side = 0; side < 2; side++) {
        unsigned int base = 2 + side * 3;
        const MPSNDArrayKernelLayout *data = &pass->layout[side];
        if (pass->scheme[side] == MPSNDArrayKernelAffine) {
            for (unsigned int slot = base; slot < base + 3; slot++) {
                MPSNDArrayKernelLayout *aux = &pass->layout[slot];
                for (unsigned int d = 0; d < aux->rank; d++) {
                    uint32_t length = d < data->rank ? data->lengths[d] : 1;
                    aux->groupDivisors[d] = aux->lengths[d] && length ? length / aux->lengths[d] : 1;
                }
            }
        } else if (pass->scheme[side] == MPSNDArrayKernelLUT || pass->scheme[side] == MPSNDArrayKernelVectorLUT) {
            MPSNDArrayKernelLayout *table = &pass->layout[base];
            bool vector = pass->scheme[side] == MPSNDArrayKernelVectorLUT;
            unsigned int d = data->rank;
            for (unsigned int t = table->rank; t > 1u + vector; t--) {
                if (vector && d && d - 1 == pass->vectorAxis[side]) {
                    d--;
                }
                if (d && table->lengths[t - 1]) {
                    table->groupDivisors[t - 1] = data->lengths[--d] / table->lengths[t - 1];
                }
            }
        }
    }
}
