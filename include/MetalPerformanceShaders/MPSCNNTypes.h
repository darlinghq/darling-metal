// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNTypes_h
#define MPSCNNTypes_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(uint32_t, MPSCNNLossType) {
    MPSCNNLossTypeMeanAbsoluteError NS_SWIFT_NAME(meanAbsoluteError) = 0,
    MPSCNNLossTypeMeanSquaredError = 1,
    MPSCNNLossTypeSoftMaxCrossEntropy = 2,
    MPSCNNLossTypeSigmoidCrossEntropy = 3,
    MPSCNNLossTypeCategoricalCrossEntropy = 4,
    MPSCNNLossTypeHinge = 5,
    MPSCNNLossTypeHuber = 6,
    MPSCNNLossTypeCosineDistance = 7,
    MPSCNNLossTypeLog = 8,
    MPSCNNLossTypeKullbackLeiblerDivergence = 9,
    MPSCNNLossTypeCount = 10,
};

typedef NS_ENUM(int32_t, MPSCNNReductionType) {
    MPSCNNReductionTypeNone NS_SWIFT_NAME(none) = 0,
    MPSCNNReductionTypeSum = 1,
    MPSCNNReductionTypeMean = 2,
    MPSCNNReductionTypeSumByNonZeroWeights = 3,
    MPSCNNReductionTypeCount = 4,
};

NS_ASSUME_NONNULL_END

#endif
