// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#include "MPSKernelTypes.h"

kernel void kernelTypesProbe(constant MPSCustomKernelInfo& info [[buffer(0)]],
    device float4* output [[buffer(1)]], uint index [[thread_position_in_grid]]) {
    if (index >= info.clipSize.x) return;
    ThreadgroupInfo threadInfo = MPSInitThreadgroupInfo(ushort3(0, 0, ushort(index)), ushort3(0), ushort3(0), info);
    float4 value = float4(float(threadInfo.sliceID), float(threadInfo.imageID), -2.0f, 0.125f);
    output[index] = MPSConvertFromBFloat16AsUnorm16(MPSConvertToBFloat16AsUnorm16(value));
}

constant uint arrayType [[function_constant(MPSNDArrayIndex)]];
constant uint reserved [[function_constant(MPSReservedIndex)]];
constant uint linking [[function_constant(MPSTextureLinkingIndex)]];
constant uint arrayMultiDest [[function_constant(MPSNDArrayMultiDestIndex)]];
constant uint multiDest0 [[function_constant(MPSMultiDest0Index)]];
constant uint multiDest1 [[function_constant(MPSMultiDest1Index)]];
constant uint srcAddress [[function_constant(MPSMultiDestSrcAddressingIndex)]];
constant uint dstAddress [[function_constant(MPSMultiDestDstAddressingIndex)]];
constant uint user [[function_constant(MPSFirstUserAvailableIndex)]];

kernel void functionIndicesProbe(device uint* output [[buffer(0)]]) {
    output[0] = kMPSDeviceSupportsWritableArrayOfTextures ? kMPSDeviceCaps : 0;
    output[1] = kMPSDestIs2dArray && kMPSSrc1IsArray2d ? kMPSConstant : 0;
    output[2] = MPSMaxBatchSize;
    output[3] = kMPSUserConstant;
    output[4] = arrayType;
    output[5] = reserved;
    output[6] = linking;
    output[7] = arrayMultiDest;
    output[8] = multiDest0;
    output[9] = multiDest1;
    output[10] = srcAddress;
    output[11] = dstAddress;
    output[12] = user;
}
