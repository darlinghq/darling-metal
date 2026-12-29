// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNNeuronType_h
#define MPSCNNNeuronType_h

#import <MetalPerformanceShaders/MPSCoreTypes.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(int32_t, MPSCNNNeuronType) {
    MPSCNNNeuronTypeNone NS_SWIFT_NAME(none) = 0,
    MPSCNNNeuronTypeReLU,
    MPSCNNNeuronTypeLinear,
    MPSCNNNeuronTypeSigmoid,
    MPSCNNNeuronTypeHardSigmoid,
    MPSCNNNeuronTypeTanH,
    MPSCNNNeuronTypeAbsolute,
    MPSCNNNeuronTypeSoftPlus,
    MPSCNNNeuronTypeSoftSign,
    MPSCNNNeuronTypeELU,
    MPSCNNNeuronTypePReLU,
    MPSCNNNeuronTypeReLUN,
    MPSCNNNeuronTypePower,
    MPSCNNNeuronTypeExponential,
    MPSCNNNeuronTypeLogarithm,
    MPSCNNNeuronTypeGeLU,
    MPSCNNNeuronTypeCount,
};

NS_ASSUME_NONNULL_END
#endif
