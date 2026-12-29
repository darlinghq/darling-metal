// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSRayIntersectorTypes_h
#define MPSRayIntersectorTypes_h

#ifdef __METAL_VERSION__
#include <metal_stdlib>
using namespace metal;
typedef packed_float3 MPSPackedFloat3;
typedef float3 vector_float3;
typedef float2 vector_float2;
#else
#include <simd/simd.h>
#include <math.h>

typedef struct _MPSPackedFloat3 {
    union {
        struct { float x, y, z; };
        float elements[3];
    };
#ifdef __cplusplus
    _MPSPackedFloat3() : x(0), y(0), z(0) {}
    _MPSPackedFloat3(float a, float b, float c) : x(a), y(b), z(c) {}
    _MPSPackedFloat3(vector_float3 p) : _MPSPackedFloat3(p.x, p.y, p.z) {}
    operator vector_float3() const { return (vector_float3){x, y, z}; }
    float &operator[](int i) { return elements[i]; }
    const float &operator[](int i) const { return elements[i]; }
#endif
} MPSPackedFloat3;
#endif

typedef struct _MPSAxisAlignedBoundingBox {
    vector_float3 min;
    vector_float3 max;
#if defined(__cplusplus) && !defined(__METAL_VERSION__)
    _MPSAxisAlignedBoundingBox() : min((vector_float3){INFINITY, INFINITY, INFINITY}),
                                  max((vector_float3){-INFINITY, -INFINITY, -INFINITY}) {}
    _MPSAxisAlignedBoundingBox(vector_float3 p) : min(p), max(p) {}
    _MPSAxisAlignedBoundingBox(vector_float3 lo, vector_float3 hi) : min(lo), max(hi) {}
#endif
} MPSAxisAlignedBoundingBox;

typedef struct {
    vector_float3 origin, direction;
} MPSRayOriginDirection;

typedef struct {
    MPSPackedFloat3 origin, direction;
} MPSRayPackedOriginDirection;

typedef struct {
    MPSPackedFloat3 origin;
    float minDistance;
    MPSPackedFloat3 direction;
    float maxDistance;
} MPSRayOriginMinDistanceDirectionMaxDistance;

typedef struct {
    MPSPackedFloat3 origin;
    unsigned int mask;
    MPSPackedFloat3 direction;
    float maxDistance;
} MPSRayOriginMaskDirectionMaxDistance;

typedef struct { float distance; } MPSIntersectionDistance;
typedef struct { float distance; unsigned int primitiveIndex; } MPSIntersectionDistancePrimitiveIndex;
typedef struct {
    float distance;
    unsigned int primitiveIndex;
    vector_float2 coordinates;
} MPSIntersectionDistancePrimitiveIndexCoordinates;
typedef struct {
    float distance;
    unsigned int primitiveIndex, instanceIndex;
} MPSIntersectionDistancePrimitiveIndexInstanceIndex;
typedef struct {
    float distance;
    unsigned int primitiveIndex, instanceIndex;
    vector_float2 coordinates;
} MPSIntersectionDistancePrimitiveIndexInstanceIndexCoordinates;
typedef struct {
    float distance;
    unsigned int primitiveIndex, bufferIndex;
} MPSIntersectionDistancePrimitiveIndexBufferIndex;
typedef struct {
    float distance;
    unsigned int primitiveIndex, bufferIndex;
    vector_float2 coordinates;
} MPSIntersectionDistancePrimitiveIndexBufferIndexCoordinates;
typedef struct {
    float distance;
    unsigned int primitiveIndex, bufferIndex, instanceIndex;
} MPSIntersectionDistancePrimitiveIndexBufferIndexInstanceIndex;
typedef struct {
    float distance;
    unsigned int primitiveIndex, bufferIndex, instanceIndex;
    vector_float2 coordinates;
} MPSIntersectionDistancePrimitiveIndexBufferIndexInstanceIndexCoordinates;

#endif
