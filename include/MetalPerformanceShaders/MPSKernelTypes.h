// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSKernelTypes_h
#define MPSKernelTypes_h
#include "MPSFunctionConstantIndices.h"

#if defined(__METAL_VERSION__)
#include <metal_stdlib>
using namespace metal;
typedef short2 vector_short2;
typedef ushort2 vector_ushort2;
typedef ushort4 vector_ushort4;
#else
#include <stdint.h>
#if __has_include(<simd/simd.h>)
#include <simd/simd.h>
#else
typedef int16_t vector_short2 __attribute__((ext_vector_type(2)));
typedef uint16_t vector_ushort2 __attribute__((ext_vector_type(2)));
typedef uint16_t vector_ushort4 __attribute__((ext_vector_type(4)));
#endif
#endif

typedef enum : uint32_t {
    MPSDeviceCapsNull = 0,
    MPSDeviceSupportsReadableArrayOfTextures = 1U << 0,
    MPSDeviceSupportsWritableArrayOfTextures = 1U << 1,
    MPSDeviceSupportsReadWriteTextures = 1U << 2,
    MPSDeviceSupportsSimdgroupBarrier = 1U << 3,
    MPSDeviceSupportsQuadShuffle = 1U << 4,
    MPSDeviceSupportsSimdShuffle = 1U << 5,
    MPSDeviceSupportsSimdReduction = 1U << 6,
    MPSDeviceSupportsFloat32Filtering = 1U << 7,
    MPSDeviceSupportsNorm16BicubicFiltering = 1U << 8,
    MPSDeviceSupportsFloat16BicubicFiltering = 1U << 9,
    MPSDeviceIsAppleDevice = 1U << 10,
    MPSDeviceSupportsSimdShuffleAndFill = 1U << 11,
    MPSDeviceSupportsBFloat16Arithmetic = 1U << 12,
    MPSDeviceCapsLast = 1U << 13,
} MPSDeviceCapsValues;

typedef uint32_t MPSDeviceCaps;

typedef enum {
    MPSCustomKernelIndexDestIndex = 0,
    MPSCustomKernelIndexSrc0Index = 0,
    MPSCustomKernelIndexSrc1Index = 1,
    MPSCustomKernelIndexSrc2Index = 2,
    MPSCustomKernelIndexSrc3Index = 3,
    MPSCustomKernelIndexSrc4Index = 4,
    MPSCustomKernelIndexUserDataIndex = 30,
} MPSCustomKernelIndex;

typedef struct {
    uint32_t rowOffset;
    uint32_t columnOffset;
} MPSMatrixOffset;

typedef struct {
    uint16_t divisor;
    uint16_t recip;
    uint16_t addend;
    uint16_t shift;
} MPSIntegerDivisionParams;

typedef struct {
    vector_short2 kernelOrigin;
    vector_ushort2 kernelPhase;
    vector_ushort2 kernelSize;
    vector_short2 offset;
    vector_ushort2 stride;
    vector_ushort2 dilationRate;
    uint16_t featureChannelOffset;
    uint16_t featureChannels;
    uint16_t imageArrayOffset;
    uint16_t imageArraySize;
} MPSCustomKernelSourceInfo;

typedef struct {
    vector_ushort4 clipOrigin;
    vector_ushort4 clipSize;
    uint16_t destinationFeatureChannels;
    uint16_t destImageArraySize;
    uint16_t sourceImageCount;
    uint16_t threadgroupSize;
    uint16_t subbatchIndex;
    uint16_t subbatchStride;
    MPSIntegerDivisionParams idiv;
} MPSCustomKernelInfo;

typedef enum : uint32_t {
    MPSImageType2d,
    MPSImageType2d_array,
    MPSImageTypeArray2d,
    MPSImageTypeArray2d_array,
    MPSImageType_ArrayMask = 1,
    MPSImageType_BatchMask = 2,
    MPSImageType_typeMask = 3,
    MPSImageType_noAlpha = 4,
    MPSImageType_texelFormatMask = 0x38,
    MPSImageType_texelFormatShift = 3,
    MPSImageType_texelFormatStandard = 0 << MPSImageType_texelFormatShift,
    MPSImageType_texelFormatUnorm8 = 1 << MPSImageType_texelFormatShift,
    MPSImageType_texelFormatFloat16 = 2 << MPSImageType_texelFormatShift,
    MPSImageType_texelFormatBFloat16 = 3 << MPSImageType_texelFormatShift,
    MPSImageType_bitCount = 6,
    MPSImageType_mask = (1U << MPSImageType_bitCount) - 1U,
    MPSImageType2d_noAlpha = MPSImageType2d | MPSImageType_noAlpha,
    MPSImageType2d_array_noAlpha = MPSImageType2d_array | MPSImageType_noAlpha,
    MPSImageTypeArray2d_noAlpha = MPSImageTypeArray2d | MPSImageType_noAlpha,
    MPSImageTypeArray2d_array_noAlpha = MPSImageTypeArray2d_array | MPSImageType_noAlpha,
} MPSImageType;

#if defined(__METAL_VERSION__)
typedef uint32_t MPSFunctionConstant;

typedef struct {
    ushort2 globalID;
    ushort2 threadgroupID;
    ushort2 localID;
    ushort2 gridSize;
    ushort sliceID;
    ushort sliceCount;
    uniform<ushort> imageID;
    uniform<ushort> imageCount;
    uniform<ushort> threadgroupStorageSize;
} ThreadgroupInfo;

static inline uniform<ushort> MPSDecomposeGlobalID(constant MPSIntegerDivisionParams &params, thread ushort3 *globalID) {
    uint flattened = globalID->z;
    ushort image = ushort((flattened * uint(params.recip) + params.addend) >> params.shift);
    globalID->z = ushort(flattened - uint(image) * params.divisor);
    return make_uniform(image);
}

static inline ThreadgroupInfo MPSInitThreadgroupInfo(ushort3 globalID, ushort3 threadgroupID, ushort3 localID,
                                                    constant MPSCustomKernelInfo &info) {
    uniform<ushort> image = MPSDecomposeGlobalID(info.idiv, &globalID);
    ThreadgroupInfo result;
    result.globalID = globalID.xy;
    result.threadgroupID = threadgroupID.xy;
    result.localID = localID.xy;
    result.gridSize = info.clipSize.xy;
    result.sliceID = globalID.z;
    result.sliceCount = info.idiv.divisor;
    result.imageID = image;
    result.imageCount = make_uniform(info.clipSize.w);
    result.threadgroupStorageSize = make_uniform(info.threadgroupSize);
    return result;
}

static inline float4 MPSConvertToBFloat16AsUnorm16(float4 value) {
    uint4 bits = as_type<uint4>(value);
    uint4 rounded = (bits + 0x7fffu + ((bits >> 16) & 1u)) >> 16;
    uint4 nan = (bits >> 16) | 0x40u;
    return float4(select(rounded, nan, isnan(value))) / 65535.0f;
}

static inline float4 MPSConvertFromBFloat16AsUnorm16(float4 value) {
    uint4 bits = uint4(rint(clamp(value, 0.0f, 1.0f) * 65535.0f));
    return as_type<float4>(bits << 16);
}

[[deprecated]] static inline half4 MPSConvertToBFloat16AsUnorm16(half4 value) {
    return half4(as_type<float>(0x7fc00000u));
}

[[deprecated]] static inline uint4 MPSConvertToBFloat16AsUnorm16(uint4 value) {
    return uint4(0);
}

[[deprecated]] static inline int4 MPSConvertToBFloat16AsUnorm16(int4 value) {
    return int4(0);
}

[[deprecated]] static inline half4 MPSConvertFromBFloat16AsUnorm16(half4 value) {
    return half4(as_type<float>(0x7fc00000u));
}

#ifdef MPSDeviceCapsIndex
constant uint kMPSDeviceCaps [[function_constant(MPSDeviceCapsIndex)]];
constant bool kMPSDeviceSupportsReadableArrayOfTextures = bool(kMPSDeviceCaps & MPSDeviceSupportsReadableArrayOfTextures);
constant bool kMPSDeviceSupportsWritableArrayOfTextures = bool(kMPSDeviceCaps & MPSDeviceSupportsWritableArrayOfTextures);
constant bool kMPSDeviceSupportsReadWriteTextures = bool(kMPSDeviceCaps & MPSDeviceSupportsReadWriteTextures);
constant bool kMPSDeviceSupportsSimdgroupBarrier = bool(kMPSDeviceCaps & MPSDeviceSupportsSimdgroupBarrier);
constant bool kMPSDeviceSupportsQuadShuffle = bool(kMPSDeviceCaps & MPSDeviceSupportsQuadShuffle);
constant bool kMPSDeviceSupportsSimdShuffle = bool(kMPSDeviceCaps & MPSDeviceSupportsSimdShuffle);
constant bool kMPSDeviceSupportsSimdShuffleAndFill = bool(kMPSDeviceCaps & MPSDeviceSupportsSimdShuffleAndFill);
constant bool kMPSDeviceSupportsSimdReduction = bool(kMPSDeviceCaps & MPSDeviceSupportsSimdReduction);
constant bool kMPSDeviceSupportsFloat32Filtering = bool(kMPSDeviceCaps & MPSDeviceSupportsFloat32Filtering);
constant bool kMPSDeviceIsAppleDevice = bool(kMPSDeviceCaps & MPSDeviceIsAppleDevice);
constant bool kMPSDeviceSupportsNorm16BicubicFiltering = bool(kMPSDeviceCaps & MPSDeviceSupportsNorm16BicubicFiltering);
constant bool kMPSDeviceSupportsFloat16BicubicFiltering = bool(kMPSDeviceCaps & MPSDeviceSupportsFloat16BicubicFiltering);
constant bool kMPSDeviceSupportsBFloat16Arithmetic = bool(kMPSDeviceCaps & MPSDeviceSupportsBFloat16Arithmetic);
#endif

#ifdef MPSFunctionConstantIndex
constant MPSFunctionConstant kMPSConstant [[function_constant(MPSFunctionConstantIndex)]];

#define MPS_TEXTURE_TYPE(slot) MPSImageType((kMPSConstant >> ((slot) * MPSImageType_bitCount)) & MPSImageType_mask)
#define MPS_TEXTURE_DIMENSION(type) ((type) & MPSImageType_typeMask)
constant MPSImageType kMPSDestTextureType = MPS_TEXTURE_TYPE(0);
constant MPSImageType kMPSSrc0TextureType = MPS_TEXTURE_TYPE(0);
constant MPSImageType kMPSSrc1TextureType = MPS_TEXTURE_TYPE(1);
constant MPSImageType kMPSSrc2TextureType = MPS_TEXTURE_TYPE(2);
constant MPSImageType kMPSSrc3TextureType = MPS_TEXTURE_TYPE(3);
constant MPSImageType kMPSSrc4TextureType = MPS_TEXTURE_TYPE(4);

constant bool kMPSDestIs2d = MPS_TEXTURE_DIMENSION(kMPSDestTextureType) == MPSImageType2d;
constant bool kMPSDestIs2dArray = MPS_TEXTURE_DIMENSION(kMPSDestTextureType) == MPSImageType2d_array;
constant bool kMPSDestIsArray2d = MPS_TEXTURE_DIMENSION(kMPSDestTextureType) == MPSImageTypeArray2d;
constant bool kMPSDestIsArray2dArray = MPS_TEXTURE_DIMENSION(kMPSDestTextureType) == MPSImageTypeArray2d_array;
constant bool kMPSSrc0Is2d = MPS_TEXTURE_DIMENSION(kMPSSrc0TextureType) == MPSImageType2d;
constant bool kMPSSrc0Is2dArray = MPS_TEXTURE_DIMENSION(kMPSSrc0TextureType) == MPSImageType2d_array;
constant bool kMPSSrc0IsArray2d = MPS_TEXTURE_DIMENSION(kMPSSrc0TextureType) == MPSImageTypeArray2d;
constant bool kMPSSrc0IsArray2dArray = MPS_TEXTURE_DIMENSION(kMPSSrc0TextureType) == MPSImageTypeArray2d_array;
constant bool kMPSSrc1Is2d = MPS_TEXTURE_DIMENSION(kMPSSrc1TextureType) == MPSImageType2d;
constant bool kMPSSrc1Is2dArray = MPS_TEXTURE_DIMENSION(kMPSSrc1TextureType) == MPSImageType2d_array;
constant bool kMPSSrc1IsArray2d = MPS_TEXTURE_DIMENSION(kMPSSrc1TextureType) == MPSImageTypeArray2d;
constant bool kMPSSrc1IsArray2dArray = MPS_TEXTURE_DIMENSION(kMPSSrc1TextureType) == MPSImageTypeArray2d_array;
constant bool kMPSSrc2Is2d = MPS_TEXTURE_DIMENSION(kMPSSrc2TextureType) == MPSImageType2d;
constant bool kMPSSrc2Is2dArray = MPS_TEXTURE_DIMENSION(kMPSSrc2TextureType) == MPSImageType2d_array;
constant bool kMPSSrc2IsArray2d = MPS_TEXTURE_DIMENSION(kMPSSrc2TextureType) == MPSImageTypeArray2d;
constant bool kMPSSrc2IsArray2dArray = MPS_TEXTURE_DIMENSION(kMPSSrc2TextureType) == MPSImageTypeArray2d_array;
constant bool kMPSSrc3Is2d = MPS_TEXTURE_DIMENSION(kMPSSrc3TextureType) == MPSImageType2d;
constant bool kMPSSrc3Is2dArray = MPS_TEXTURE_DIMENSION(kMPSSrc3TextureType) == MPSImageType2d_array;
constant bool kMPSSrc3IsArray2d = MPS_TEXTURE_DIMENSION(kMPSSrc3TextureType) == MPSImageTypeArray2d;
constant bool kMPSSrc3IsArray2dArray = MPS_TEXTURE_DIMENSION(kMPSSrc3TextureType) == MPSImageTypeArray2d_array;
constant bool kMPSSrc4Is2d = MPS_TEXTURE_DIMENSION(kMPSSrc4TextureType) == MPSImageType2d;
constant bool kMPSSrc4Is2dArray = MPS_TEXTURE_DIMENSION(kMPSSrc4TextureType) == MPSImageType2d_array;
constant bool kMPSSrc4IsArray2d = MPS_TEXTURE_DIMENSION(kMPSSrc4TextureType) == MPSImageTypeArray2d;
constant bool kMPSSrc4IsArray2dArray = MPS_TEXTURE_DIMENSION(kMPSSrc4TextureType) == MPSImageTypeArray2d_array;
#undef MPS_TEXTURE_DIMENSION
#undef MPS_TEXTURE_TYPE
#endif

#ifdef MPSUserConstantIndex
constant MPSFunctionConstant kMPSUserConstant [[function_constant(MPSUserConstantIndex)]];
#endif

#ifdef MPSBatchSizeIndex
constant MPSFunctionConstant MPSMaxBatchSize [[function_constant(MPSBatchSizeIndex)]];
#endif
#else
typedef int64_t MPSFunctionConstant;
typedef uint32_t MPSFunctionConstantInMetal;
static const MPSFunctionConstant MPSFunctionConstantNone = -1;
static const MPSFunctionConstant MPSFunctionConstantNoneArray[2] = {-1, -1};

#ifdef __cplusplus
#define MPS_DEFAULT_IMAGE_TYPE = MPSImageType2d
#else
#define MPS_DEFAULT_IMAGE_TYPE
#endif
static inline MPSFunctionConstant MPSMakeFunctionConstant(MPSImageType destType, MPSImageType src1Type,
    MPSImageType src2Type MPS_DEFAULT_IMAGE_TYPE, MPSImageType src3Type MPS_DEFAULT_IMAGE_TYPE,
    MPSImageType src4Type MPS_DEFAULT_IMAGE_TYPE) {
    const MPSImageType types[] = {destType, src1Type, src2Type, src3Type, src4Type};
    uint32_t packed = 0;
    for (unsigned slot = 0; slot < sizeof(types) / sizeof(types[0]); slot++) {
        packed |= ((uint32_t)types[slot] & MPSImageType_mask) << (slot * MPSImageType_bitCount);
    }
    return packed;
}
#undef MPS_DEFAULT_IMAGE_TYPE

static inline MPSIntegerDivisionParams MPSFindIntegerDivisionParams(uint16_t divisor) {
    if (divisor == 0) {
        divisor = 1;
    }
    MPSIntegerDivisionParams params = {divisor, 1, 0, 0};
    unsigned log = 0;
    for (uint32_t value = params.divisor; value > 1; value >>= 1) {
        log++;
    }
    if ((params.divisor & (params.divisor - 1)) == 0) {
        params.shift = (uint16_t)log;
        return params;
    }

    // Round the reciprocal in the direction whose error fits the 16-bit numerator.
    params.shift = (uint16_t)(16 + log);
    uint32_t numerator = UINT32_C(1) << params.shift;
    uint32_t remainder = numerator % params.divisor;
    params.recip = (uint16_t)(numerator / params.divisor);
    if (params.divisor - remainder <= (UINT32_C(1) << log)) {
        params.recip++;
    } else {
        params.addend = params.recip;
    }
    return params;
}

typedef struct MPSCustomKernelArgumentCount {
    unsigned long destinationTextureCount;
    unsigned long sourceTextureCount;
    unsigned long broadcastTextureCount;
} MPSCustomKernelArgumentCount;
#endif

#endif
