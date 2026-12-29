// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNNGradientState_h
#define MPSNNGradientState_h

#import <MetalPerformanceShaders/MPSState.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSNNGradientState : MPSState
@end

typedef NSArray<MPSNNGradientState *> MPSNNGradientStateBatch;

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSNNBinaryGradientState : MPSState
@end

typedef NSArray<MPSNNBinaryGradientState *> MPSNNBinaryGradientStateBatch;

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNNMultiaryGradientState : MPSState
@end

typedef NSArray<MPSNNMultiaryGradientState *> MPSNNMultiaryGradientStateBatch;

NS_ASSUME_NONNULL_END

#endif
