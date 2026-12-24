// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Types shared by MetalPerformanceShaders and the frameworks built on it (MPSGraph): the element
// type of matrices, arrays and tensors, the shape of a tensor, and a range along one dimension.

#ifndef MPSCoreTypes_h
#define MPSCoreTypes_h

#import <Foundation/Foundation.h>

// An element type: a type-class bit (float, signed, normalised, alternate encoding, complex)
// combined with the element width in bits in the low bits.
typedef NS_ENUM(uint32_t, MPSDataType) {
    MPSDataTypeInvalid = 0,

    MPSDataTypeFloatBit = 0x10000000,
    MPSDataTypeFloat32 = MPSDataTypeFloatBit | 32,
    MPSDataTypeFloat16 = MPSDataTypeFloatBit | 16,

    MPSDataTypeComplexBit = 0x01000000,
    MPSDataTypeComplexFloat32 = MPSDataTypeFloatBit | MPSDataTypeComplexBit | 64,
    MPSDataTypeComplexFloat16 = MPSDataTypeFloatBit | MPSDataTypeComplexBit | 32,

    MPSDataTypeSignedBit = 0x20000000,
    MPSDataTypeIntBit = MPSDataTypeSignedBit,
    MPSDataTypeInt2 = MPSDataTypeSignedBit | 2,
    MPSDataTypeInt4 = MPSDataTypeSignedBit | 4,
    MPSDataTypeInt8 = MPSDataTypeSignedBit | 8,
    MPSDataTypeInt16 = MPSDataTypeSignedBit | 16,
    MPSDataTypeInt32 = MPSDataTypeSignedBit | 32,
    MPSDataTypeInt64 = MPSDataTypeSignedBit | 64,

    MPSDataTypeUInt2 = 2,
    MPSDataTypeUInt4 = 4,
    MPSDataTypeUInt8 = 8,
    MPSDataTypeUInt16 = 16,
    MPSDataTypeUInt32 = 32,
    MPSDataTypeUInt64 = 64,

    MPSDataTypeAlternateEncodingBit = 0x80000000,
    MPSDataTypeBool = MPSDataTypeAlternateEncodingBit | 8,
    MPSDataTypeBFloat16 = MPSDataTypeAlternateEncodingBit | MPSDataTypeFloat16,

    MPSDataTypeNormalizedBit = 0x40000000,
    MPSDataTypeUnorm1 = MPSDataTypeNormalizedBit | 1,
    MPSDataTypeUnorm8 = MPSDataTypeNormalizedBit | 8,
};

// The lengths of the dimensions of a tensor, outermost (slowest varying) first.
typedef NSArray<NSNumber *> MPSShape;

@class MPSImage;
typedef NSArray<MPSImage *> MPSImageBatch;

// A range of indices along one dimension: the first index and the number of indices.
typedef struct MPSDimensionSlice {
    NSUInteger start;
    NSUInteger length;
} MPSDimensionSlice;

#endif // MPSCoreTypes_h
