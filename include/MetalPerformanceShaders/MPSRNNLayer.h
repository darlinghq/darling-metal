// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSRNNLayer_h
#define MPSRNNLayer_h

#import <MetalPerformanceShaders/MPSCNNConvolution.h>
#import <MetalPerformanceShaders/MPSMatrix.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, MPSRNNSequenceDirection) {
    MPSRNNSequenceDirectionForward NS_SWIFT_NAME(forward) = 0,
    MPSRNNSequenceDirectionBackward = 1,
};

typedef NS_ENUM(NSUInteger, MPSRNNBidirectionalCombineMode) {
    MPSRNNBidirectionalCombineModeNone NS_SWIFT_NAME(none) = 0,
    MPSRNNBidirectionalCombineModeAdd = 1,
    MPSRNNBidirectionalCombineModeConcatenate = 2,
};

typedef NS_ENUM(NSUInteger, MPSRNNMatrixId) {
    MPSRNNMatrixIdSingleGateInputWeights NS_SWIFT_NAME(SingleGateInputWeights) = 0,
    MPSRNNMatrixIdSingleGateRecurrentWeights = 1,
    MPSRNNMatrixIdSingleGateBiasTerms = 2,
    MPSRNNMatrixIdLSTMInputGateInputWeights = 3,
    MPSRNNMatrixIdLSTMInputGateRecurrentWeights = 4,
    MPSRNNMatrixIdLSTMInputGateMemoryWeights = 5,
    MPSRNNMatrixIdLSTMInputGateBiasTerms = 6,
    MPSRNNMatrixIdLSTMForgetGateInputWeights = 7,
    MPSRNNMatrixIdLSTMForgetGateRecurrentWeights = 8,
    MPSRNNMatrixIdLSTMForgetGateMemoryWeights = 9,
    MPSRNNMatrixIdLSTMForgetGateBiasTerms = 10,
    MPSRNNMatrixIdLSTMMemoryGateInputWeights = 11,
    MPSRNNMatrixIdLSTMMemoryGateRecurrentWeights = 12,
    MPSRNNMatrixIdLSTMMemoryGateMemoryWeights = 13,
    MPSRNNMatrixIdLSTMMemoryGateBiasTerms = 14,
    MPSRNNMatrixIdLSTMOutputGateInputWeights = 15,
    MPSRNNMatrixIdLSTMOutputGateRecurrentWeights = 16,
    MPSRNNMatrixIdLSTMOutputGateMemoryWeights = 17,
    MPSRNNMatrixIdLSTMOutputGateBiasTerms = 18,
    MPSRNNMatrixIdGRUInputGateInputWeights = 19,
    MPSRNNMatrixIdGRUInputGateRecurrentWeights = 20,
    MPSRNNMatrixIdGRUInputGateBiasTerms = 21,
    MPSRNNMatrixIdGRURecurrentGateInputWeights = 22,
    MPSRNNMatrixIdGRURecurrentGateRecurrentWeights = 23,
    MPSRNNMatrixIdGRURecurrentGateBiasTerms = 24,
    MPSRNNMatrixIdGRUOutputGateInputWeights = 25,
    MPSRNNMatrixIdGRUOutputGateRecurrentWeights = 26,
    MPSRNNMatrixIdGRUOutputGateInputGateWeights = 27,
    MPSRNNMatrixIdGRUOutputGateBiasTerms = 28,
    MPSRNNMatrixId_count = 29,
};

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSRNNDescriptor : NSObject {
#if !__OBJC2__
@private
    void *_rnnPrivate;
#endif
}

@property (nonatomic) NSUInteger inputFeatureChannels;
@property (nonatomic) NSUInteger outputFeatureChannels;
@property (nonatomic) BOOL useLayerInputUnitTransformMode;
@property (nonatomic) BOOL useFloat32Weights;
@property (nonatomic) MPSRNNSequenceDirection layerSequenceDirection;


@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSRNNSingleGateDescriptor : MPSRNNDescriptor

@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> inputWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> recurrentWeights;

+ (nonnull instancetype)createRNNSingleGateDescriptorWithInputFeatureChannels:(NSUInteger)inputFeatureChannels
    outputFeatureChannels:(NSUInteger)outputFeatureChannels
    API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0));

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSGRUDescriptor : MPSRNNDescriptor

@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> inputGateInputWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> inputGateRecurrentWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> recurrentGateInputWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> recurrentGateRecurrentWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> outputGateInputWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> outputGateRecurrentWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> outputGateInputGateWeights;
@property (nonatomic) float gatePnormValue;
@property (nonatomic) BOOL flipOutputGates;

+ (nonnull instancetype)createGRUDescriptorWithInputFeatureChannels:(NSUInteger)inputFeatureChannels
    outputFeatureChannels:(NSUInteger)outputFeatureChannels
    API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0));

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSLSTMDescriptor : MPSRNNDescriptor

@property (nonatomic) BOOL memoryWeightsAreDiagonal;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> inputGateInputWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> inputGateRecurrentWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> inputGateMemoryWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> forgetGateInputWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> forgetGateRecurrentWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> forgetGateMemoryWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> outputGateInputWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> outputGateRecurrentWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> outputGateMemoryWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> cellGateInputWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> cellGateRecurrentWeights;
@property (nonatomic, retain, nullable) id<MPSCNNConvolutionDataSource> cellGateMemoryWeights;
@property (nonatomic) MPSCNNNeuronType cellToOutputNeuronType;
@property (nonatomic) float cellToOutputNeuronParamA;
@property (nonatomic) float cellToOutputNeuronParamB;
@property (nonatomic) float cellToOutputNeuronParamC;

+ (nonnull instancetype)createLSTMDescriptorWithInputFeatureChannels:(NSUInteger)inputFeatureChannels
    outputFeatureChannels:(NSUInteger)outputFeatureChannels
    API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0));

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSRNNRecurrentImageState : MPSState

- (nullable MPSImage *)getRecurrentOutputImageForLayerIndex:(NSUInteger)layerIndex;
- (nullable MPSImage *)getMemoryCellImageForLayerIndex:(NSUInteger)layerIndex;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSRNNRecurrentMatrixState : MPSState

- (nullable MPSMatrix *)getRecurrentOutputMatrixForLayerIndex:(NSUInteger)layerIndex;
- (nullable MPSMatrix *)getMemoryCellMatrixForLayerIndex:(NSUInteger)layerIndex;

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSRNNMatrixTrainingState : MPSState
@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSRNNImageInferenceLayer : MPSCNNKernel

@property (nonatomic, readonly) NSUInteger inputFeatureChannels;
@property (nonatomic, readonly) NSUInteger outputFeatureChannels;
@property (nonatomic, readonly) NSUInteger numberOfLayers;
@property (nonatomic) BOOL recurrentOutputIsTemporary;
@property (nonatomic) BOOL storeAllIntermediateStates;
@property (nonatomic) MPSRNNBidirectionalCombineMode bidirectionalCombineMode;

- (nonnull instancetype)initWithDevice:(nonnull id<MTLDevice>)device
    rnnDescriptor:(nonnull const MPSRNNDescriptor *)rnnDescriptor
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0));
- (nonnull instancetype)initWithDevice:(nonnull id<MTLDevice>)device
    rnnDescriptors:(NSArray<const MPSRNNDescriptor *> * _Nonnull)rnnDescriptors
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0));
- (nonnull instancetype)initWithDevice:(nonnull id<MTLDevice>)device NS_UNAVAILABLE;
- (void)encodeSequenceToCommandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImage *> * _Nonnull)sourceImages
    destinationImages:(NSArray<MPSImage *> * _Nonnull)destinationImages
    recurrentInputState:(MPSRNNRecurrentImageState * _Nullable)recurrentInputState
    recurrentOutputStates:(NSMutableArray<MPSRNNRecurrentImageState *> * _Nullable)recurrentOutputStates
    NS_SWIFT_NAME(encodeSequence(commandBuffer:sourceImages:destinationImages:recurrentInputState:recurrentOutputStates:));
- (void)encodeBidirectionalSequenceToCommandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    sourceSequence:(NSArray<MPSImage *> * _Nonnull)sourceSequence
    destinationForwardImages:(NSArray<MPSImage *> * _Nonnull)destinationForwardImages
    destinationBackwardImages:(NSArray<MPSImage *> * _Nullable)destinationBackwardImages
    NS_SWIFT_NAME(encodeBidirectionalSequence(commandBuffer:sourceSequence:destinationForwardImages:destinationBackwardImages:));
- (nullable instancetype)initWithCoder:(NSCoder * _Nonnull)aDecoder device:(nonnull id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0));
- (nonnull instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSRNNMatrixInferenceLayer : MPSKernel

@property (nonatomic, readonly) NSUInteger inputFeatureChannels;
@property (nonatomic, readonly) NSUInteger outputFeatureChannels;
@property (nonatomic, readonly) NSUInteger numberOfLayers;
@property (nonatomic) BOOL recurrentOutputIsTemporary;
@property (nonatomic) BOOL storeAllIntermediateStates;
@property (nonatomic) MPSRNNBidirectionalCombineMode bidirectionalCombineMode;

- (nonnull instancetype)initWithDevice:(nonnull id<MTLDevice>)device
    rnnDescriptor:(nonnull const MPSRNNDescriptor *)rnnDescriptor
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0));
- (nonnull instancetype)initWithDevice:(nonnull id<MTLDevice>)device
    rnnDescriptors:(NSArray<const MPSRNNDescriptor *> * _Nonnull)rnnDescriptors
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0));
- (nonnull instancetype)initWithDevice:(nonnull id<MTLDevice>)device NS_UNAVAILABLE;
- (void)encodeSequenceToCommandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    sourceMatrices:(NSArray<MPSMatrix *> * _Nonnull)sourceMatrices
    sourceOffsets:(NSUInteger * _Nullable)sourceOffsets
    destinationMatrices:(NSArray<MPSMatrix *> * _Nonnull)destinationMatrices
    destinationOffsets:(NSUInteger * _Nullable)destinationOffsets
    recurrentInputState:(MPSRNNRecurrentMatrixState * _Nullable)recurrentInputState
    recurrentOutputStates:(NSMutableArray<MPSRNNRecurrentMatrixState *> * _Nullable)recurrentOutputStates
    NS_SWIFT_NAME(encodeSequence(commandBuffer:sourceMatrices:sourceOffsets:destinationMatrices:destinationOffsets:recurrentInputState:recurrentOutputStates:)) API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (void)encodeSequenceToCommandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    sourceMatrices:(NSArray<MPSMatrix *> * _Nonnull)sourceMatrices
    destinationMatrices:(NSArray<MPSMatrix *> * _Nonnull)destinationMatrices
    recurrentInputState:(MPSRNNRecurrentMatrixState * _Nullable)recurrentInputState
    recurrentOutputStates:(NSMutableArray<MPSRNNRecurrentMatrixState *> * _Nullable)recurrentOutputStates
    NS_SWIFT_NAME(encodeSequence(commandBuffer:sourceMatrices:destinationMatrices:recurrentInputState:recurrentOutputStates:));
- (void)encodeBidirectionalSequenceToCommandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    sourceSequence:(NSArray<MPSMatrix *> * _Nonnull)sourceSequence
    destinationForwardMatrices:(NSArray<MPSMatrix *> * _Nonnull)destinationForwardMatrices
    destinationBackwardMatrices:(NSArray<MPSMatrix *> * _Nullable)destinationBackwardMatrices
    NS_SWIFT_NAME(encodeBidirectionalSequence(commandBuffer:sourceSequence:destinationForwardMatrices:destinationBackwardMatrices:));
- (nullable instancetype)initWithCoder:(NSCoder * _Nonnull)aDecoder device:(nonnull id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0));
- (nonnull instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSRNNMatrixTrainingLayer : MPSKernel

@property (nonatomic, readonly) NSUInteger inputFeatureChannels;
@property (nonatomic, readonly) NSUInteger outputFeatureChannels;
@property (nonatomic) BOOL storeAllIntermediateStates;
@property (nonatomic) BOOL recurrentOutputIsTemporary;
@property (nonatomic) BOOL trainingStateIsTemporary;
@property (nonatomic) BOOL accumulateWeightGradients;

- (nonnull instancetype)initWithDevice:(nonnull id<MTLDevice>)device
    rnnDescriptor:(nonnull const MPSRNNDescriptor *)rnnDescriptor
    trainableWeights:(NSMutableArray<MPSMatrix *> * _Nonnull)trainableWeights
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (void)createWeightGradientMatrices:(NSMutableArray<MPSMatrix *> * _Nonnull)matricesOut
    dataType:(MPSDataType)dataType API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (void)createTemporaryWeightGradientMatrices:(NSMutableArray<MPSMatrix *> * _Nonnull)matricesOut
    dataType:(MPSDataType)dataType commandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (void)createWeightMatrices:(NSMutableArray<MPSMatrix *> * _Nonnull)matricesOut
    API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
- (nonnull instancetype)initWithDevice:(nonnull id<MTLDevice>)device NS_UNAVAILABLE;
- (void)encodeCopyWeightsToCommandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    weights:(NSArray<MPSMatrix *> * _Nonnull)weights matrixId:(MPSRNNMatrixId)matrixId
    matrix:(MPSMatrix * _Nonnull)matrix copyFromWeightsToMatrix:(BOOL)copyFromWeightsToMatrix
    matrixOffset:(MTLOrigin)matrixOffset
    NS_SWIFT_NAME(encodeCopyWeights(commandBuffer:weights:matrixId:matrix:copyFromWeightsToMatrix:matrixOffset:));
- (void)encodeForwardSequenceToCommandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    sourceMatrices:(NSArray<MPSMatrix *> * _Nonnull)sourceMatrices
    sourceOffsets:(NSUInteger * _Nullable)sourceOffsets
    destinationMatrices:(NSArray<MPSMatrix *> * _Nonnull)destinationMatrices
    destinationOffsets:(NSUInteger * _Nullable)destinationOffsets
    trainingStates:(NSMutableArray<MPSRNNMatrixTrainingState *> * _Nonnull)trainingStates
    recurrentInputState:(MPSRNNRecurrentMatrixState * _Nullable)recurrentInputState
    recurrentOutputStates:(NSMutableArray<MPSRNNRecurrentMatrixState *> * _Nullable)recurrentOutputStates
    weights:(NSArray<MPSMatrix *> * _Nonnull)weights
    NS_SWIFT_NAME(encodeForwardSequence(commandBuffer:sourceMatrices:sourceOffsets:destinationMatrices:destinationOffsets:trainingStates:recurrentInputState:recurrentOutputStates:weights:));
- (void)encodeForwardSequenceToCommandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    sourceMatrices:(NSArray<MPSMatrix *> * _Nonnull)sourceMatrices
    destinationMatrices:(NSArray<MPSMatrix *> * _Nonnull)destinationMatrices
    trainingStates:(NSMutableArray<MPSRNNMatrixTrainingState *> * _Nonnull)trainingStates
    weights:(NSArray<MPSMatrix *> * _Nonnull)weights
    NS_SWIFT_NAME(encodeForwardSequence(commandBuffer:sourceMatrices:destinationMatrices:trainingStates:weights:));
- (void)encodeGradientSequenceToCommandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    forwardSources:(NSArray<MPSMatrix *> * _Nonnull)forwardSources
    forwardSourceOffsets:(NSUInteger * _Nullable)forwardSourceOffsets
    sourceGradients:(NSArray<MPSMatrix *> * _Nonnull)sourceGradients
    sourceGradientOffsets:(NSUInteger * _Nullable)sourceGradientOffsets
    destinationGradients:(NSArray<MPSMatrix *> * _Nullable)destinationGradients
    destinationOffsets:(NSUInteger * _Nullable)destinationOffsets
    weightGradients:(NSArray<MPSMatrix *> * _Nullable)weightGradients
    trainingStates:(NSArray<MPSRNNMatrixTrainingState *> * _Nonnull)trainingStates
    recurrentInputState:(MPSRNNRecurrentMatrixState * _Nullable)recurrentInputState
    recurrentOutputStates:(NSMutableArray<MPSRNNRecurrentMatrixState *> * _Nullable)recurrentOutputStates
    weights:(NSArray<MPSMatrix *> * _Nonnull)weights
    NS_SWIFT_NAME(encodeGradientSequence(commandBuffer:forwardSources:forwardSourceOffsets:sourceGradients:sourceOffsets:destinationGradients:destinationOffsets:weightGradients:trainingStates:recurrentInputState:recurrentOutputStates:weights:));
- (void)encodeGradientSequenceToCommandBuffer:(nonnull id<MTLCommandBuffer>)commandBuffer
    forwardSources:(NSArray<MPSMatrix *> * _Nonnull)forwardSources
    sourceGradients:(NSArray<MPSMatrix *> * _Nonnull)sourceGradients
    destinationGradients:(NSArray<MPSMatrix *> * _Nullable)destinationGradients
    weightGradients:(NSArray<MPSMatrix *> * _Nullable)weightGradients
    trainingStates:(NSArray<MPSRNNMatrixTrainingState *> * _Nonnull)trainingStates
    weights:(NSArray<MPSMatrix *> * _Nonnull)weights
    NS_SWIFT_NAME(encodeGradientSequence(commandBuffer:forwardSources:sourceGradients:destinationGradients:weightGradients:trainingStates:weights:));
- (nullable instancetype)initWithCoder:(NSCoder * _Nonnull)aDecoder device:(nonnull id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0));
- (nonnull instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;

@end

NS_ASSUME_NONNULL_END
#endif
