// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#pragma once

#import <MetalPerformanceShaders/MPSNDArrayQuantization.h>

typedef struct {
    MPSDataType type;
    MPSNDArrayQuantizationScheme scheme;
    NSUInteger vectorAxis;
    uint32_t flags;
} MPSNDArrayQuantization;

@interface MPSNDArrayQuantizationDescriptor (MPSNDArrayQuantizationSettings)
- (MPSNDArrayQuantization)mpsQuantization;
@end
