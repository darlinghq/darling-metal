// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNDArrayGather_h
#define MPSNDArrayGather_h

#import <MetalPerformanceShaders/MPSNDArrayKernel.h>
#import <MetalPerformanceShaders/MPSNDArrayGradientState.h>

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayGather : MPSNDArrayBinaryKernel
@property (nonatomic) NSUInteger axis;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayGatherGradient : MPSNDArrayBinaryPrimaryGradientKernel
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayGatherGradientState : MPSNDArrayGradientState
@end

#endif
