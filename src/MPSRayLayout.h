// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSRayLayout_h
#define MPSRayLayout_h

#include <stdint.h>

typedef struct {
    float lo[4], hi[4];
} MPSRayBounds;

typedef struct {
    float a[4], b[4], c[4], d[4];
    uint32_t primitive, buffer, mask, vertices;
} MPSRayPrimitive;

typedef struct {
    uint32_t key, index;
} MPSRayOrder;

typedef struct {
    uint32_t primitiveBase, boundsBase, orderBase, leaves;
} MPSRayChild;

typedef struct {
    float inverse0[4], inverse1[4], inverse2[4];
    MPSRayChild child;
    uint32_t mask, reflected, reserved[2];
} MPSRayInstance;

typedef struct {
    uint32_t gridWidth, count, base, slot, vertexCount, vertexStride, vertices, indexSize, hasMask;
} MPSRayGather;

typedef struct {
    uint32_t gridWidth, count, childCount, identity, hasMask;
} MPSRayGatherInstances;

typedef struct {
    uint32_t gridWidth, count, base, leaves, distance, span, top, sorted;
} MPSRayBuild;

typedef struct {
    uint32_t width, height, count, rayCapacity, resultCapacity, leaves, top, topCount;
    uint32_t rayStride, resultStride, rayType, resultType, any, mask, maskOptions, maskOperator;
    uint32_t cull, winding, indexSize, indirect, rayTextureChannels, outputTextureChannels;
} MPSRayQuery;

#endif
