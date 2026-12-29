// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNDArrayStridedSlice_h
#define MPSNDArrayStridedSlice_h

#import <MetalPerformanceShaders/MPSNDArrayKernel.h>

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayStridedSlice : MPSNDArrayUnaryKernel
@property (nonatomic, readwrite) MPSNDArrayOffsets strides;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayStridedSliceGradient : MPSNDArrayUnaryGradientKernel
@end

#endif
