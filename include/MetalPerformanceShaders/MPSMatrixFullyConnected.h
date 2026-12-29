// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixFullyConnected_h
#define MPSMatrixFullyConnected_h

#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSMatrixTypes.h>
#import <MetalPerformanceShaders/MPSCNNNeuronType.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixFullyConnected : MPSMatrixBinaryKernel
@property (nonatomic) NSUInteger sourceNumberOfFeatureVectors;
@property (nonatomic) NSUInteger sourceInputFeatureChannels;
@property (nonatomic) NSUInteger sourceOutputFeatureChannels;
@property (nonatomic) double alpha;

- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)a parameterB:(float)b parameterC:(float)c;
- (MPSCNNNeuronType)neuronType;
- (float)neuronParameterA;
- (float)neuronParameterB;
- (float)neuronParameterC;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inputMatrix:(MPSMatrix *)inputMatrix
                  weightMatrix:(MPSMatrix *)weightMatrix biasVector:(nullable MPSVector *)biasVector
                  resultMatrix:(MPSMatrix *)resultMatrix
    NS_SWIFT_NAME(encode(commandBuffer:inputMatrix:weightMatrix:biasVector:resultMatrix:));
@end

API_AVAILABLE(macos(10.14), ios(12), macCatalyst(13.0), tvos(12))
@interface MPSMatrixFullyConnectedGradient : MPSMatrixBinaryKernel
@property (nonatomic) NSUInteger sourceNumberOfFeatureVectors;
@property (nonatomic) NSUInteger sourceInputFeatureChannels;
@property (nonatomic) NSUInteger sourceOutputFeatureChannels;
@property (nonatomic) double alpha;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (void)encodeGradientForDataToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                              gradientMatrix:(MPSMatrix const *)gradientMatrix weightMatrix:(MPSMatrix const *)weightMatrix
                  resultGradientForDataMatrix:(MPSMatrix *)resultGradientForDataMatrix;
- (void)encodeGradientForWeightsAndBiasToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                       gradientMatrix:(MPSMatrix const *)gradientMatrix inputMatrix:(MPSMatrix const *)inputMatrix
                        resultGradientForWeightMatrix:(MPSMatrix *)resultGradientForWeightMatrix
                          resultGradientForBiasVector:(nullable MPSVector *)resultGradientForBiasVector;
@end

NS_ASSUME_NONNULL_END
#endif
