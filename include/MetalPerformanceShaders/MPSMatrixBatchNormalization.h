// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixBatchNormalization_h
#define MPSMatrixBatchNormalization_h

#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSMatrixTypes.h>
#import <MetalPerformanceShaders/MPSCNNNeuronType.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.14), ios(12), macCatalyst(13.0), tvos(12))
@interface MPSMatrixBatchNormalization : MPSMatrixUnaryKernel
@property (nonatomic) NSUInteger sourceNumberOfFeatureVectors;
@property (nonatomic) NSUInteger sourceInputFeatureChannels;
@property (nonatomic) float epsilon;
@property (nonatomic) BOOL computeStatistics;

- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)a parameterB:(float)b parameterC:(float)c;
- (MPSCNNNeuronType)neuronType;
- (float)neuronParameterA;
- (float)neuronParameterB;
- (float)neuronParameterC;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inputMatrix:(MPSMatrix *)inputMatrix
                     meanVector:(MPSVector *)meanVector varianceVector:(MPSVector *)varianceVector
                    gammaVector:(nullable MPSVector *)gammaVector betaVector:(nullable MPSVector *)betaVector
                   resultMatrix:(MPSMatrix *)resultMatrix
    NS_SWIFT_NAME(encode(commandBuffer:inputMatrix:meanVector:varianceVector:gammaVector:betaVector:resultMatrix:));
@end

API_AVAILABLE(macos(10.14), ios(12), macCatalyst(13.0), tvos(12))
@interface MPSMatrixBatchNormalizationGradient : MPSMatrixBinaryKernel
@property (nonatomic) NSUInteger sourceNumberOfFeatureVectors;
@property (nonatomic) NSUInteger sourceInputFeatureChannels;
@property (nonatomic) float epsilon;

- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)a parameterB:(float)b parameterC:(float)c;
- (MPSCNNNeuronType)neuronType;
- (float)neuronParameterA;
- (float)neuronParameterB;
- (float)neuronParameterC;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer gradientMatrix:(MPSMatrix *)gradientMatrix inputMatrix:(MPSMatrix *)inputMatrix
                     meanVector:(MPSVector *)meanVector varianceVector:(MPSVector *)varianceVector
                    gammaVector:(nullable MPSVector *)gammaVector betaVector:(nullable MPSVector *)betaVector
     resultGradientForDataMatrix:(MPSMatrix *)resultGradientForDataMatrix
     resultGradientForGammaVector:(nullable MPSVector *)resultGradientForGammaVector
      resultGradientForBetaVector:(nullable MPSVector *)resultGradientForBetaVector;
@end

NS_ASSUME_NONNULL_END
#endif
