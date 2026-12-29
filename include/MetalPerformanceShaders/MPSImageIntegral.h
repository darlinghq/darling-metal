// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImageIntegral_h
#define MPSImageIntegral_h

#import <MetalPerformanceShaders/MPSImageKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageIntegral : MPSUnaryImageKernel
@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageIntegralOfSquares : MPSUnaryImageKernel
@end

NS_ASSUME_NONNULL_END
#endif
