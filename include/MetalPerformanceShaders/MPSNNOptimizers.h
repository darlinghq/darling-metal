// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNNOptimizers_h
#define MPSNNOptimizers_h

#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSCNNBatchNormalization.h>
#import <MetalPerformanceShaders/MPSCNNConvolution.h>

NS_ASSUME_NONNULL_BEGIN
@class MPSNNOptimizerDescriptor;

typedef NS_ENUM(NSUInteger, MPSNNRegularizationType) {
    MPSNNRegularizationTypeNone NS_SWIFT_NAME(None) = 0,
    MPSNNRegularizationTypeL1 = 1,
    MPSNNRegularizationTypeL2 = 2,
};

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSNNOptimizer : MPSKernel

@property (nonatomic, readonly) float learningRate;
@property (nonatomic, readonly) float gradientRescale;
@property (nonatomic) BOOL applyGradientClipping;
@property (nonatomic, readonly) float gradientClipMax;
@property (nonatomic, readonly) float gradientClipMin;
@property (nonatomic, readonly) float regularizationScale;
@property (nonatomic, readonly) MPSNNRegularizationType regularizationType;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (void)setLearningRate:(float)newLearningRate;

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSNNOptimizerAdam : MPSNNOptimizer

@property (nonatomic, readonly) double beta1;
@property (nonatomic, readonly) double beta2;
@property (nonatomic, readonly) float epsilon;
@property (nonatomic) NSUInteger timeStep;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device learningRate:(float)learningRate;
- (instancetype)initWithDevice:(id<MTLDevice>)device beta1:(double)beta1 beta2:(double)beta2
    epsilon:(float)epsilon timeStep:(NSUInteger)timeStep
    optimizerDescriptor:(MPSNNOptimizerDescriptor *)optimizerDescriptor;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientVector:(MPSVector *)inputGradientVector inputValuesVector:(MPSVector *)inputValuesVector
    inputMomentumVector:(MPSVector *)inputMomentumVector inputVelocityVector:(MPSVector *)inputVelocityVector
    resultValuesVector:(MPSVector *)resultValuesVector
    NS_SWIFT_NAME(encode(commandBuffer:inputGradientVector:inputValuesVector:inputMomentumVector:inputVelocityVector:resultValuesVector:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientMatrix:(MPSMatrix *)inputGradientMatrix inputValuesMatrix:(MPSMatrix *)inputValuesMatrix
    inputMomentumMatrix:(MPSMatrix *)inputMomentumMatrix inputVelocityMatrix:(MPSMatrix *)inputVelocityMatrix
    resultValuesMatrix:(MPSMatrix *)resultValuesMatrix
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
    NS_SWIFT_NAME(encode(commandBuffer:inputGradientMatrix:inputValuesMatrix:inputMomentumMatrix:inputVelocityMatrix:resultValuesMatrix:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientVector:(MPSVector *)inputGradientVector inputValuesVector:(MPSVector *)inputValuesVector
    inputMomentumVector:(MPSVector *)inputMomentumVector inputVelocityVector:(MPSVector *)inputVelocityVector
    maximumVelocityVector:(MPSVector * _Nullable)maximumVelocityVector
    resultValuesVector:(MPSVector *)resultValuesVector
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
    NS_SWIFT_NAME(encode(commandBuffer:inputGradientVector:inputValuesVector:inputMomentumVector:inputVelocityVector:maximumVelocityVector:resultValuesVector:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientMatrix:(MPSMatrix *)inputGradientMatrix inputValuesMatrix:(MPSMatrix *)inputValuesMatrix
    inputMomentumMatrix:(MPSMatrix *)inputMomentumMatrix inputVelocityMatrix:(MPSMatrix *)inputVelocityMatrix
    maximumVelocityMatrix:(MPSMatrix * _Nullable)maximumVelocityMatrix
    resultValuesMatrix:(MPSMatrix *)resultValuesMatrix
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
    NS_SWIFT_NAME(encode(commandBuffer:inputGradientMatrix:inputValuesMatrix:inputMomentumMatrix:inputVelocityMatrix:maximumVelocityMatrix:resultValuesMatrix:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    convolutionGradientState:(MPSCNNConvolutionGradientState *)convolutionGradientState
    convolutionSourceState:(MPSCNNConvolutionWeightsAndBiasesState *)convolutionSourceState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> * _Nullable)inputVelocityVectors
    resultState:(MPSCNNConvolutionWeightsAndBiasesState *)resultState
    NS_SWIFT_NAME(encode(commandBuffer:convolutionGradientState:convolutionSourceState:inputMomentumVectors:inputVelocityVectors:resultState:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    convolutionGradientState:(MPSCNNConvolutionGradientState *)convolutionGradientState
    convolutionSourceState:(MPSCNNConvolutionWeightsAndBiasesState *)convolutionSourceState
    inputMomentumVectors:(NSArray<MPSVector *> *)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> *)inputVelocityVectors
    maximumVelocityVectors:(NSArray<MPSVector *> * _Nullable)maximumVelocityVectors
    resultState:(MPSCNNConvolutionWeightsAndBiasesState *)resultState
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
    NS_SWIFT_NAME(encode(commandBuffer:convolutionGradientState:convolutionSourceState:inputMomentumVectors:inputVelocityVectors:maximumVelocityVectors:resultState:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> * _Nullable)inputVelocityVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState
    NS_SWIFT_NAME(encode(commandBuffer:batchNormalizationState:inputMomentumVectors:inputVelocityVectors:resultState:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState
    inputMomentumVectors:(NSArray<MPSVector *> *)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> *)inputVelocityVectors
    maximumVelocityVectors:(NSArray<MPSVector *> * _Nullable)maximumVelocityVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
    NS_SWIFT_NAME(encode(commandBuffer:batchNormalizationState:inputMomentumVectors:inputVelocityVectors:maximumVelocityVectors:resultState:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationGradientState:(MPSCNNBatchNormalizationState *)batchNormalizationGradientState
    batchNormalizationSourceState:(MPSCNNBatchNormalizationState *)batchNormalizationSourceState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> * _Nullable)inputVelocityVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState
    NS_SWIFT_NAME(encode(commandBuffer:batchNormalizationGradientState:batchNormalizationSourceState:inputMomentumVectors:inputVelocityVectors:resultState:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationGradientState:(MPSCNNBatchNormalizationState *)batchNormalizationGradientState
    batchNormalizationSourceState:(MPSCNNBatchNormalizationState *)batchNormalizationSourceState
    inputMomentumVectors:(NSArray<MPSVector *> *)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> *)inputVelocityVectors
    maximumVelocityVectors:(NSArray<MPSVector *> * _Nullable)maximumVelocityVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
    NS_SWIFT_NAME(encode(commandBuffer:batchNormalizationGradientState:batchNormalizationSourceState:inputMomentumVectors:inputVelocityVectors:maximumVelocityVectors:resultState:));

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSNNOptimizerDescriptor : NSObject

@property (nonatomic) float learningRate;
@property (nonatomic) float gradientRescale;
@property (nonatomic) BOOL applyGradientClipping;
@property (nonatomic) float gradientClipMax;
@property (nonatomic) float gradientClipMin;
@property (nonatomic) float regularizationScale;
@property (nonatomic) MPSNNRegularizationType regularizationType;
- (instancetype)initWithLearningRate:(float)learningRate gradientRescale:(float)gradientRescale
    regularizationType:(MPSNNRegularizationType)regularizationType
    regularizationScale:(float)regularizationScale;
- (instancetype)initWithLearningRate:(float)learningRate gradientRescale:(float)gradientRescale
    applyGradientClipping:(BOOL)applyGradientClipping gradientClipMax:(float)gradientClipMax
    gradientClipMin:(float)gradientClipMin regularizationType:(MPSNNRegularizationType)regularizationType
    regularizationScale:(float)regularizationScale;
+ (instancetype)optimizerDescriptorWithLearningRate:(float)learningRate gradientRescale:(float)gradientRescale
    regularizationType:(MPSNNRegularizationType)regularizationType
    regularizationScale:(float)regularizationScale;
+ (instancetype)optimizerDescriptorWithLearningRate:(float)learningRate gradientRescale:(float)gradientRescale
    applyGradientClipping:(BOOL)applyGradientClipping gradientClipMax:(float)gradientClipMax
    gradientClipMin:(float)gradientClipMin regularizationType:(MPSNNRegularizationType)regularizationType
    regularizationScale:(float)regularizationScale;

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSNNOptimizerRMSProp : MPSNNOptimizer

@property (nonatomic, readonly) double decay;
@property (nonatomic, readonly) float epsilon;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device learningRate:(float)learningRate;
- (instancetype)initWithDevice:(id<MTLDevice>)device decay:(double)decay epsilon:(float)epsilon
    optimizerDescriptor:(MPSNNOptimizerDescriptor *)optimizerDescriptor;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientVector:(MPSVector *)inputGradientVector inputValuesVector:(MPSVector *)inputValuesVector
    inputSumOfSquaresVector:(MPSVector *)inputSumOfSquaresVector
    resultValuesVector:(MPSVector *)resultValuesVector
    NS_SWIFT_NAME(encode(commandBuffer:inputGradientVector:inputValuesVector:inputSumOfSquaresVector:resultValuesVector:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientMatrix:(MPSMatrix *)inputGradientMatrix inputValuesMatrix:(MPSMatrix *)inputValuesMatrix
    inputSumOfSquaresMatrix:(MPSMatrix *)inputSumOfSquaresMatrix
    resultValuesMatrix:(MPSMatrix *)resultValuesMatrix
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
    NS_SWIFT_NAME(encode(commandBuffer:inputGradientMatrix:inputValuesMatrix:inputSumOfSquaresMatrix:resultValuesMatrix:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    convolutionGradientState:(MPSCNNConvolutionGradientState *)convolutionGradientState
    convolutionSourceState:(MPSCNNConvolutionWeightsAndBiasesState *)convolutionSourceState
    inputSumOfSquaresVectors:(NSArray<MPSVector *> * _Nullable)inputSumOfSquaresVectors
    resultState:(MPSCNNConvolutionWeightsAndBiasesState *)resultState
    NS_SWIFT_NAME(encode(commandBuffer:convolutionGradientState:convolutionSourceState:inputSumOfSquaresVectors:resultState:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState
    inputSumOfSquaresVectors:(NSArray<MPSVector *> * _Nullable)inputSumOfSquaresVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState
    NS_SWIFT_NAME(encode(commandBuffer:batchNormalizationState:inputSumOfSquaresVectors:resultState:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationGradientState:(MPSCNNBatchNormalizationState *)batchNormalizationGradientState
    batchNormalizationSourceState:(MPSCNNBatchNormalizationState *)batchNormalizationSourceState
    inputSumOfSquaresVectors:(NSArray<MPSVector *> * _Nullable)inputSumOfSquaresVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState
    NS_SWIFT_NAME(encode(commandBuffer:batchNormalizationGradientState:batchNormalizationSourceState:inputSumOfSquaresVectors:resultState:));

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSNNOptimizerStochasticGradientDescent : MPSNNOptimizer

@property (nonatomic, readonly) float momentumScale;
@property (nonatomic, readonly) BOOL useNesterovMomentum
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
@property (nonatomic, readonly) BOOL useNestrovMomentum;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device learningRate:(float)learningRate;
- (instancetype)initWithDevice:(id<MTLDevice>)device momentumScale:(float)momentumScale
    useNesterovMomentum:(BOOL)useNesterovMomentum
    optimizerDescriptor:(MPSNNOptimizerDescriptor *)optimizerDescriptor
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device momentumScale:(float)momentumScale
    useNestrovMomentum:(BOOL)useNestrovMomentum
    optimizerDescriptor:(MPSNNOptimizerDescriptor *)optimizerDescriptor;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientVector:(MPSVector *)inputGradientVector inputValuesVector:(MPSVector *)inputValuesVector
    inputMomentumVector:(MPSVector * _Nullable)inputMomentumVector
    resultValuesVector:(MPSVector *)resultValuesVector
    NS_SWIFT_NAME(encode(commandBuffer:inputGradientVector:inputValuesVector:inputMomentumVector:resultValuesVector:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientMatrix:(MPSMatrix *)inputGradientMatrix inputValuesMatrix:(MPSMatrix *)inputValuesMatrix
    inputMomentumMatrix:(MPSMatrix * _Nullable)inputMomentumMatrix
    resultValuesMatrix:(MPSMatrix *)resultValuesMatrix
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
    NS_SWIFT_NAME(encode(commandBuffer:inputGradientMatrix:inputValuesMatrix:inputMomentumMatrix:resultValuesMatrix:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    convolutionGradientState:(MPSCNNConvolutionGradientState *)convolutionGradientState
    convolutionSourceState:(MPSCNNConvolutionWeightsAndBiasesState *)convolutionSourceState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    resultState:(MPSCNNConvolutionWeightsAndBiasesState *)resultState
    NS_SWIFT_NAME(encode(commandBuffer:convolutionGradientState:convolutionSourceState:inputMomentumVectors:resultState:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState
    NS_SWIFT_NAME(encode(commandBuffer:batchNormalizationState:inputMomentumVectors:resultState:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationGradientState:(MPSCNNBatchNormalizationState *)batchNormalizationGradientState
    batchNormalizationSourceState:(MPSCNNBatchNormalizationState *)batchNormalizationSourceState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState
    NS_SWIFT_NAME(encode(commandBuffer:batchNormalizationGradientState:batchNormalizationSourceState:inputMomentumVectors:resultState:));

@end

NS_ASSUME_NONNULL_END

#endif
