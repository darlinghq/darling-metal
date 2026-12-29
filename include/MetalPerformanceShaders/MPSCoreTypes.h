// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Types shared by MetalPerformanceShaders and the frameworks built on it (MPSGraph): the element
// type of matrices, arrays and tensors, the shape of a tensor, and a range along one dimension.

#ifndef MPSCoreTypes_h
#define MPSCoreTypes_h

#import <Foundation/Foundation.h>
#import <Metal/MTLTypes.h>

@protocol MTLDevice;

@protocol MPSDeviceProvider <NSObject>
- (id<MTLDevice>)mpsMTLDevice;
@end

typedef struct {
    NSInteger x;
    NSInteger y;
    NSInteger z;
} MPSOffset;

typedef struct MPSOrigin {
    double x;
    double y;
    double z;
} MPSOrigin;

typedef struct MPSSize {
    double width;
    double height;
    double depth;
} MPSSize;

typedef struct MPSRegion {
    MPSOrigin origin;
    MPSSize size;
} MPSRegion;

typedef NS_ENUM(NSUInteger, MPSImageEdgeMode) {
    MPSImageEdgeModeZero = 0,
    MPSImageEdgeModeClamp = 1,
    MPSImageEdgeModeMirror API_AVAILABLE(macos(10.14.1), ios(12.1), tvos(12.1)),
    MPSImageEdgeModeMirrorWithEdge API_AVAILABLE(macos(10.14.1), ios(12.1), tvos(12.1)),
    MPSImageEdgeModeConstant API_AVAILABLE(macos(10.14.1), ios(12.1), tvos(12.1)),
};

FOUNDATION_EXPORT const MTLRegion MPSRectNoClip API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

typedef NS_OPTIONS(NSUInteger, MPSKernelOptions) {
    MPSKernelOptionsNone = 0,
    MPSKernelOptionsSkipAPIValidation = 1U << 0,
    MPSKernelOptionsAllowReducedPrecision = 1U << 1,
    MPSKernelOptionsDisableInternalTiling = 1U << 2,
    MPSKernelOptionsInsertDebugGroups = 1U << 3,
    MPSKernelOptionsVerbose = 1U << 4,
};

typedef NS_ENUM(NSUInteger, MPSImageFeatureChannelFormat) {
    MPSImageFeatureChannelFormatNone = 0,
    MPSImageFeatureChannelFormatUnorm8 = 1,
    MPSImageFeatureChannelFormatUnorm16 = 2,
    MPSImageFeatureChannelFormatFloat16 = 3,
    MPSImageFeatureChannelFormatFloat32 = 4,
    MPSImageFeatureChannelFormat_reserved0 API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0)) = 5,
    MPSImageFeatureChannelFormatCount API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0)),
};

typedef NS_ENUM(uint32_t, MPSFloatDataTypeBit) {
    MPSFloatDataTypeSignBit = 0x00800000,
    MPSFloatDataTypeExponentBit = 0x007C0000,
    MPSFloatDataTypeMantissaBit = 0x0003FC00,
};

typedef NS_ENUM(uint32_t, MPSFloatDataTypeShift) {
    MPSFloatDataTypeSignShift = 23,
    MPSFloatDataTypeExponentShift = 18,
    MPSFloatDataTypeMantissaShift = 10,
};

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
    MPSDataTypeComplexBFloat16 = MPSDataTypeAlternateEncodingBit | MPSDataTypeComplexFloat16,

    MPSDataTypeNormalizedBit = 0x40000000,
    MPSDataTypeUnorm1 = MPSDataTypeNormalizedBit | 1,
    MPSDataTypeUnorm8 = MPSDataTypeNormalizedBit | 8,
};

// The lengths of the dimensions of a tensor, outermost (slowest varying) first.
typedef NSArray<NSNumber *> MPSShape;

typedef NS_OPTIONS(NSUInteger, MPSAliasingStrategy) {
    MPSAliasingStrategyDefault = 0,
    MPSAliasingStrategyDontCare = MPSAliasingStrategyDefault,
    MPSAliasingStrategyShallAlias = 1UL << 0,
    MPSAliasingStrategyShallNotAlias = 1UL << 1,
    MPSAliasingStrategyAliasingReserved = MPSAliasingStrategyShallAlias | MPSAliasingStrategyShallNotAlias,
    MPSAliasingStrategyPreferTemporaryMemory = 1UL << 2,
    MPSAliasingStrategyPreferNonTemporaryMemory = 1UL << 3,
};

typedef struct MPSScaleTransform {
    double scaleX;
    double scaleY;
    double translateX;
    double translateY;
} MPSScaleTransform;

typedef struct MPSImageCoordinate {
    NSUInteger x;
    NSUInteger y;
    NSUInteger channel;
} MPSImageCoordinate;

typedef struct MPSImageRegion {
    MPSImageCoordinate offset;
    MPSImageCoordinate size;
} MPSImageRegion;

@class MPSImage;
typedef NSArray<MPSImage *> MPSImageBatch;

// A range of indices along one dimension: the first index and the number of indices.
typedef struct MPSDimensionSlice {
    NSUInteger start;
    NSUInteger length;
} MPSDimensionSlice;

#endif // MPSCoreTypes_h
