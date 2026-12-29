// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNDArrayMatrixMultiplication_h
#define MPSNDArrayMatrixMultiplication_h

#import <MetalPerformanceShaders/MPSNDArrayKernel.h>

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayMatrixMultiplication : MPSNDArrayMultiaryKernel
@property (nonatomic) double alpha;
@property (nonatomic) double beta;
@end

#endif
