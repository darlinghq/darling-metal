// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSNDArrayQuantizationInternal.h"
#include "MPSNDArrayKernelLayout.h"
#include <stdlib.h>

@interface MPSNDArrayQuantizationDescriptor () {
#if __OBJC2__
    void *_private;
#endif
}
- (instancetype)initWithMPSQuantization:(MPSNDArrayQuantization)quantization;
- (MPSNDArrayQuantization *)mpsMutableQuantization;
@end

@implementation MPSNDArrayQuantizationDescriptor
- (instancetype)init {
    return [self initWithMPSQuantization:(MPSNDArrayQuantization){
        .type = MPSDataTypeUInt8, .scheme = MPSNDArrayQuantizationTypeNone, .vectorAxis = NSUIntegerMax
    }];
}

- (instancetype)initWithMPSQuantization:(MPSNDArrayQuantization)quantization {
    if ((self = [super init])) {
        _private = malloc(sizeof(quantization));
        if (!_private) {
            [self release];
            return nil;
        }
        *(MPSNDArrayQuantization *)_private = quantization;
    }
    return self;
}

- (MPSNDArrayQuantization *)mpsMutableQuantization {
    return _private;
}

- (MPSNDArrayQuantization)mpsQuantization {
    return *[self mpsMutableQuantization];
}

- (MPSDataType)quantizationDataType {
    return self.mpsQuantization.type;
}

- (MPSNDArrayQuantizationScheme)quantizationScheme {
    return self.mpsQuantization.scheme;
}

- (id)copyWithZone:(NSZone *)zone {
    return [[[self class] allocWithZone:zone] initWithMPSQuantization:self.mpsQuantization];
}

- (void)dealloc {
    free(_private);
    [super dealloc];
}
@end

@implementation MPSNDArrayAffineQuantizationDescriptor
- (instancetype)init {
    // QUIRK: -init gives Int8 data with neither a zero point nor a minimum. Observed on macOS 27.3, arm64 (tier 2).
    // Test: mps_ndarray.
    return [self initWithDataType:MPSDataTypeInt8 hasZeroPoint:NO hasMinValue:NO];
}

- (instancetype)initWithDataType:(MPSDataType)type hasZeroPoint:(BOOL)hasZeroPoint hasMinValue:(BOOL)hasMinValue {
    uint32_t flags = (hasZeroPoint ? MPSNDArrayKernelZeroPoint : 0) | (hasMinValue ? MPSNDArrayKernelMinValue : 0);
    return [super initWithMPSQuantization:(MPSNDArrayQuantization){
        .type = type, .scheme = MPSNDArrayQuantizationTypeAffine, .vectorAxis = NSUIntegerMax, .flags = flags
    }];
}

- (BOOL)hasZeroPoint {
    return (self.mpsQuantization.flags & MPSNDArrayKernelZeroPoint) != 0;
}

- (void)setHasZeroPoint:(BOOL)enabled {
    MPSNDArrayQuantization *settings = self.mpsMutableQuantization;
    settings->flags = (settings->flags & ~MPSNDArrayKernelZeroPoint) | (enabled ? MPSNDArrayKernelZeroPoint : 0);
}

- (BOOL)hasMinValue {
    return (self.mpsQuantization.flags & MPSNDArrayKernelMinValue) != 0;
}

- (void)setHasMinValue:(BOOL)enabled {
    MPSNDArrayQuantization *settings = self.mpsMutableQuantization;
    settings->flags = (settings->flags & ~MPSNDArrayKernelMinValue) | (enabled ? MPSNDArrayKernelMinValue : 0);
}

- (bool)implicitZeroPoint {
    return (self.mpsQuantization.flags & MPSNDArrayKernelImplicitZeroPoint) != 0;
}

- (void)setImplicitZeroPoint:(bool)enabled {
    if (enabled && self.quantizationDataType != MPSDataTypeInt4) {
        [NSException raise:NSInvalidArgumentException format:@"Implicit zero point requires MPSDataTypeInt4"];
    }
    MPSNDArrayQuantization *settings = self.mpsMutableQuantization;
    settings->flags = (settings->flags & ~MPSNDArrayKernelImplicitZeroPoint) | (enabled ? MPSNDArrayKernelImplicitZeroPoint : 0);
}
@end

@implementation MPSNDArrayLUTQuantizationDescriptor
- (instancetype)init {
    return [self initWithDataType:MPSDataTypeUInt8];
}

- (instancetype)initWithDataType:(MPSDataType)type {
    // Scalar tables use a sentinel axis internally.
    return [super initWithMPSQuantization:(MPSNDArrayQuantization){
        .type = type, .scheme = MPSNDArrayQuantizationTypeLUT, .vectorAxis = NSUIntegerMax
    }];
}

- (instancetype)initWithDataType:(MPSDataType)type vectorAxis:(NSUInteger)axis {
    if (axis >= 4) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"The vector lookup axis must be below four"];
    }
    return [super initWithMPSQuantization:(MPSNDArrayQuantization){
        .type = type, .scheme = MPSNDArrayQuantizationTypeLUT, .vectorAxis = axis
    }];
}
@end
