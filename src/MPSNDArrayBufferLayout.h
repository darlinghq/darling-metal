// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#pragma once

#include <stddef.h>

static inline int MPSNDArrayBufferBitStrides(unsigned long rank, const unsigned long *lengths,
        unsigned long elementBits, const long *rowBytes, unsigned long *result) {
    unsigned long packed = elementBits;
    for (unsigned long dimension = 0; dimension < rank; dimension++) {
        if (rowBytes && dimension) {
            long bits;
            if (__builtin_mul_overflow(rowBytes[dimension - 1], 8L, &bits)) {
                return 0;
            }
            result[dimension] = (unsigned long)bits;
        } else {
            result[dimension] = packed;
            if (!rowBytes && dimension + 1 < rank && __builtin_mul_overflow(packed, lengths[dimension], &packed)) {
                return 0;
            }
        }
    }
    return 1;
}
