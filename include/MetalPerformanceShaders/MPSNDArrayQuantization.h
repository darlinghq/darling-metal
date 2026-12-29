// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNDArrayQuantization_h
#define MPSNDArrayQuantization_h

#import <MetalPerformanceShaders/MPSCoreTypes.h>
#include <stdbool.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, MPSNDArrayQuantizationScheme) {
    MPSNDArrayQuantizationTypeNone = 0,
    MPSNDArrayQuantizationTypeAffine = 1,
    MPSNDArrayQuantizationTypeLUT = 2,
};

API_AVAILABLE(macos(15.0), ios(18.0), macCatalyst(18.0), tvos(18.0), visionos(2.0))
@interface MPSNDArrayQuantizationDescriptor : NSObject <NSCopying> {
#if !__OBJC2__
@private
    void *_private;
#endif
}
@property (nonatomic, readonly) MPSDataType quantizationDataType;
@property (nonatomic, readonly) MPSNDArrayQuantizationScheme quantizationScheme;
@end

API_AVAILABLE(macos(15.0), ios(18.0), macCatalyst(18.0), tvos(18.0), visionos(2.0))
@interface MPSNDArrayAffineQuantizationDescriptor : MPSNDArrayQuantizationDescriptor
@property (nonatomic) BOOL hasZeroPoint;
@property (nonatomic) BOOL hasMinValue;
@property (nonatomic) bool implicitZeroPoint;
- (instancetype)init;
- (instancetype)initWithDataType:(MPSDataType)type hasZeroPoint:(BOOL)hasZeroPoint hasMinValue:(BOOL)hasMinValue;
@end

API_AVAILABLE(macos(15.0), ios(18.0), macCatalyst(18.0), tvos(18.0), visionos(2.0))
@interface MPSNDArrayLUTQuantizationDescriptor : MPSNDArrayQuantizationDescriptor
- (instancetype)initWithDataType:(MPSDataType)type;
- (instancetype)initWithDataType:(MPSDataType)type vectorAxis:(NSUInteger)vectorAxis;
@end

NS_ASSUME_NONNULL_END

#endif
