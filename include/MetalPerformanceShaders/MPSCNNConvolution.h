// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNConvolution_h
#define MPSCNNConvolution_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>
#import <MetalPerformanceShaders/MPSCNNNeuron.h>

#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSCNNConvolution, MPSCNNConvolutionDescriptor, MPSCNNConvolutionTranspose;
@class MPSCNNConvolutionGradientState, MPSCNNConvolutionTransposeGradientState;
@class MPSCNNConvolutionWeightsAndBiasesState;

typedef NSArray<MPSCNNConvolutionGradientState *> MPSCNNConvolutionGradientStateBatch;
typedef NSArray<MPSCNNConvolutionTransposeGradientState *> MPSCNNConvolutionTransposeGradientStateBatch;

typedef NS_ENUM(uint32_t, MPSCNNConvolutionWeightsLayout) {
    MPSCNNConvolutionWeightsLayoutOHWI = 0,
};

typedef NS_ENUM(uint32_t, MPSCNNWeightsQuantizationType) {
    MPSCNNWeightsQuantizationTypeNone = 0,
    MPSCNNWeightsQuantizationTypeLinear = 1,
    MPSCNNWeightsQuantizationTypeLookupTable = 2,
};

typedef NS_OPTIONS(NSUInteger, MPSCNNConvolutionGradientOption) {
    MPSCNNConvolutionGradientOptionGradientWithData = 1U,
    MPSCNNConvolutionGradientOptionGradientWithWeightsAndBias = 2U,
    MPSCNNConvolutionGradientOptionAll = MPSCNNConvolutionGradientOptionGradientWithData |
        MPSCNNConvolutionGradientOptionGradientWithWeightsAndBias,
};

@protocol MPSCNNConvolutionDataSource <NSObject, NSCopying>

@required
- (MPSDataType)dataType;
- (MPSCNNConvolutionDescriptor *)descriptor;
- (void *)weights;
- (float * _Nullable)biasTerms;
- (BOOL)load;
- (void)purge;
- (NSString * _Nullable)label;
@optional
- (vector_float2 *)rangesForUInt8Kernel;
- (float *)lookupTableForUInt8Kernel;
- (MPSCNNWeightsQuantizationType)weightsQuantizationType;
- (MPSCNNConvolutionWeightsAndBiasesState * _Nullable)updateWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    gradientState:(MPSCNNConvolutionGradientState *)gradientState
    sourceState:(MPSCNNConvolutionWeightsAndBiasesState *)sourceState API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (BOOL)updateWithGradientState:(MPSCNNConvolutionGradientState *)gradientState
    sourceState:(MPSCNNConvolutionWeightsAndBiasesState *)sourceState API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (instancetype)copyWithZone:(NSZone * _Nullable)zone device:(id<MTLDevice> _Nullable)device API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));
- (MPSCNNConvolutionWeightsLayout)weightsLayout API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));
- (MPSDataType)kernelWeightsDataType API_AVAILABLE(macos(11.0), ios(14.0), tvos(14.0));

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNConvolutionDescriptor : NSObject <NSCopying, NSSecureCoding>

@property (nonatomic) NSUInteger kernelWidth;
@property (nonatomic) NSUInteger kernelHeight;
@property (nonatomic) NSUInteger inputFeatureChannels;
@property (nonatomic) NSUInteger outputFeatureChannels;
@property (nonatomic) NSUInteger strideInPixelsX;
@property (nonatomic) NSUInteger strideInPixelsY;
@property (nonatomic) NSUInteger groups;
@property (nonatomic) NSUInteger dilationRateX;
@property (nonatomic) NSUInteger dilationRateY;
@property (nonatomic, retain) MPSNNNeuronDescriptor *fusedNeuronDescriptor API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, retain) const MPSCNNNeuron * _Nullable neuron;
@property (class, readonly) BOOL supportsSecureCoding API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

- (void)encodeWithCoder:(NSCoder *)aCoder API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
+ (instancetype)cnnConvolutionDescriptorWithKernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight inputFeatureChannels:(NSUInteger)inputFeatureChannels
    outputFeatureChannels:(NSUInteger)outputFeatureChannels
    neuronFilter:(const MPSCNNNeuron * _Nullable)neuronFilter;
+ (instancetype)cnnConvolutionDescriptorWithKernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight inputFeatureChannels:(NSUInteger)inputFeatureChannels
    outputFeatureChannels:(NSUInteger)outputFeatureChannels API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (void)setBatchNormalizationParametersForInferenceWithMean:(const float * _Nullable)mean
    variance:(const float * _Nullable)variance gamma:(const float * _Nullable)gamma
    beta:(const float * _Nullable)beta epsilon:(const float)epsilon API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)parameterA
    parameterB:(float)parameterB;
- (MPSCNNNeuronType)neuronType;
- (float)neuronParameterA;
- (float)neuronParameterB;
- (void)setNeuronToPReLUWithParametersA:(NSData *)A;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNConvolutionWeightsAndBiasesState : MPSState

@property (nonatomic, readonly) id<MTLBuffer> weights;
@property (nonatomic, readonly) _Nullable id<MTLBuffer> biases;
@property (nonatomic, readonly) NSUInteger weightsOffset;
@property (nonatomic, readonly) NSUInteger biasesOffset;

- (instancetype)initWithWeights:(id<MTLBuffer>)weights biases:( _Nullable id<MTLBuffer>)biases;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    cnnConvolutionDescriptor:(MPSCNNConvolutionDescriptor *)descriptor;
+ (instancetype)temporaryCNNConvolutionWeightsAndBiasesStateWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    cnnConvolutionDescriptor:(MPSCNNConvolutionDescriptor *)descriptor;
- (instancetype)initWithWeights:(id<MTLBuffer>)weights weightsOffset:(NSUInteger)weightsOffset
    biases:( _Nullable id<MTLBuffer>)biases biasesOffset:(NSUInteger)biasesOffset
    cnnConvolutionDescriptor:(MPSCNNConvolutionDescriptor *)descriptor API_AVAILABLE(macos(10.15.0), ios(13.0), tvos(13.0));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNConvolutionGradientState : MPSNNGradientState <MPSImageSizeEncodingState>

@property (nonatomic, readonly) id<MTLBuffer> gradientForWeights;
@property (nonatomic, readonly) id<MTLBuffer> gradientForBiases;
@property (nonatomic, readonly, retain) MPSCNNConvolution *convolution;
@property (nonatomic, readonly) MPSCNNConvolutionWeightsLayout gradientForWeightsLayout API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));

@end

API_AVAILABLE(macos(10.15.0), ios(13.0), tvos(13.0))
@interface MPSCNNConvolutionTransposeGradientState : MPSCNNConvolutionGradientState

@property (nonatomic, readonly, retain) MPSCNNConvolutionTranspose *convolutionTranspose;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNConvolution : MPSCNNKernel

@property (nonatomic, readonly) NSUInteger inputFeatureChannels;
@property (nonatomic, readonly) NSUInteger outputFeatureChannels;
@property (nonatomic, readonly) NSUInteger groups;
@property (nonatomic, readonly, retain) id<MPSCNNConvolutionDataSource> dataSource;
@property (nonatomic, readonly) NSUInteger subPixelScaleFactor;
@property (nonatomic, readonly) const MPSCNNNeuron * _Nullable neuron;
@property (nonatomic, readonly) MPSCNNNeuronType neuronType
    API_DEPRECATED("Use fusedNeuronDescriptor.", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
@property (nonatomic, readonly) float neuronParameterA
    API_DEPRECATED("Use fusedNeuronDescriptor.", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
@property (nonatomic, readonly) float neuronParameterB
    API_DEPRECATED("Use fusedNeuronDescriptor.", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
@property (nonatomic, readonly) float neuronParameterC
    API_DEPRECATED("Use fusedNeuronDescriptor.", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
@property (nonatomic, readonly) MPSNNNeuronDescriptor * _Nullable fusedNeuronDescriptor API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));
@property (nonatomic, readonly) NSUInteger channelMultiplier;
@property (nonatomic) MPSNNConvolutionAccumulatorPrecisionOption accumulatorPrecisionOption API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));

- (instancetype)initWithDevice:(id<MTLDevice>)device
    weights:(id<MPSCNNConvolutionDataSource>)weights NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device
    convolutionDescriptor:(const MPSCNNConvolutionDescriptor *)convolutionDescriptor
    kernelWeights:(const float *)kernelWeights biasTerms:(const float * _Nullable)biasTerms
    flags:(MPSCNNConvolutionFlags)flags NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:weights:", ios(10.0, 11.0), tvos(10.0, 11.0));
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (MPSCNNConvolutionGradientState * _Nullable)resultStateForSourceImage:(MPSImage *)sourceImage
    sourceStates:(NSArray <MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSCNNConvolutionGradientStateBatch * _Nullable)resultStateBatchForSourceImage:(MPSImageBatch *)sourceImage
    sourceStates:(NSArray<MPSStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSCNNConvolutionGradientState * _Nullable)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImage *)sourceImage sourceStates:(NSArray <MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSCNNConvolutionGradientStateBatch * _Nullable)temporaryResultStateBatchForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImageBatch *)sourceImage
    sourceStates:(NSArray <MPSStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (void)reloadWeightsAndBiasesFromDataSource API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));
- (void)reloadWeightsAndBiasesWithDataSource:(id<MPSCNNConvolutionDataSource>)dataSource
    API_DEPRECATED("Use reloadWeightsAndBiasesFromDataSource.", macos(10.13.4, 10.14), ios(11.3, 12.0), tvos(11.3, 12.0));
- (void)reloadWeightsAndBiasesWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    state:(MPSCNNConvolutionWeightsAndBiasesState *)state API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSCNNConvolutionWeightsAndBiasesState *)exportWeightsAndBiasesWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    resultStateCanBeTemporary:(BOOL)resultStateCanBeTemporary API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNConvolutionGradient : MPSCNNGradientKernel

@property (nonatomic, readonly) NSUInteger sourceGradientFeatureChannels;
@property (nonatomic, readonly) NSUInteger sourceImageFeatureChannels;
@property (nonatomic, readonly) NSUInteger groups;
@property (nonatomic, readonly) NSUInteger channelMultiplier;
@property (nonatomic, readonly, retain) id<MPSCNNConvolutionDataSource> dataSource;
@property (nonatomic) MPSCNNConvolutionGradientOption gradientOption;
@property (nonatomic) BOOL serializeWeightsAndBiases
    API_DEPRECATED("This property has no effect.", macos(10.13.4, 10.14), ios(11.3, 12.0), tvos(11.3, 12.0));

- (instancetype)initWithDevice:(id<MTLDevice>)device
    weights:(id<MPSCNNConvolutionDataSource>)weights NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (void)reloadWeightsAndBiasesFromDataSource;
- (void)reloadWeightsAndBiasesWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    state:(MPSCNNConvolutionWeightsAndBiasesState *)state API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNConvolutionTranspose : MPSCNNKernel

@property (nonatomic, readonly) NSUInteger inputFeatureChannels;
@property (nonatomic, readonly) NSUInteger outputFeatureChannels;
@property (nonatomic) NSInteger kernelOffsetX;
@property (nonatomic) NSInteger kernelOffsetY;
@property (nonatomic, readonly) NSUInteger groups;
@property (nonatomic) MPSNNConvolutionAccumulatorPrecisionOption accumulatorPrecisionOption API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, readonly, retain) id<MPSCNNConvolutionDataSource> dataSource API_AVAILABLE(macos(10.15.0), ios(13.0), tvos(13.0));

- (instancetype)initWithDevice:(id<MTLDevice>)device
    weights:(id<MPSCNNConvolutionDataSource>)weights NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImage *)sourceImage
    convolutionGradientState:(MPSCNNConvolutionGradientState * _Nullable)convolutionGradientState API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImage
    convolutionGradientStates:(MPSCNNConvolutionGradientStateBatch * _Nullable)convolutionGradientState API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
    convolutionGradientState:(MPSCNNConvolutionGradientState * _Nullable)convolutionGradientState
    destinationImage:(MPSImage *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImage
    convolutionGradientStates:(MPSCNNConvolutionGradientStateBatch * _Nullable)convolutionGradientState
    destinationImages:(MPSImageBatch *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSCNNConvolutionTransposeGradientState * _Nullable)resultStateForSourceImage:(MPSImage *)sourceImage
    sourceStates:(NSArray <MPSCNNConvolutionGradientState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSCNNConvolutionTransposeGradientStateBatch * _Nullable)resultStateBatchForSourceImage:(MPSImageBatch *)sourceImage
    sourceStates:(NSArray<MPSCNNConvolutionGradientStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSCNNConvolutionTransposeGradientState * _Nullable)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImage *)sourceImage
    sourceStates:(NSArray <MPSCNNConvolutionGradientState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSCNNConvolutionTransposeGradientStateBatch * _Nullable)temporaryResultStateBatchForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImageBatch *)sourceImage
    sourceStates:(NSArray <MPSCNNConvolutionGradientStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (void)reloadWeightsAndBiasesFromDataSource API_AVAILABLE(macos(10.15.0), ios(13.0), tvos(13.0));
- (void)reloadWeightsAndBiasesWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    state:(MPSCNNConvolutionWeightsAndBiasesState *)state API_AVAILABLE(macos(10.15.0), ios(13.0), tvos(13.0));
- (MPSCNNConvolutionWeightsAndBiasesState *)exportWeightsAndBiasesWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    resultStateCanBeTemporary:(BOOL)resultStateCanBeTemporary API_AVAILABLE(macos(10.15.0), ios(13.0), tvos(13.0));
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImage *)sourceImage
    convolutionGradientState:(MPSCNNConvolutionGradientState * _Nullable)convolutionGradientState
    destinationState:(MPSCNNConvolutionTransposeGradientState * _Nullable *)outState
    destinationStateIsTemporary:(BOOL)isTemporary API_AVAILABLE(macos(10.15.0), ios(13.0), tvos(13.0));
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImages
    convolutionGradientStates:(MPSCNNConvolutionGradientStateBatch * _Nullable)convolutionGradientStates
    destinationStates:(MPSCNNConvolutionTransposeGradientStateBatch * _Nullable *)outStates
    destinationStateIsTemporary:(BOOL)isTemporary API_AVAILABLE(macos(10.15.0), ios(13.0), tvos(13.0));

@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSCNNConvolutionTransposeGradient : MPSCNNGradientKernel

@property (nonatomic, readonly) NSUInteger sourceGradientFeatureChannels;
@property (nonatomic, readonly) NSUInteger sourceImageFeatureChannels;
@property (nonatomic, readonly) NSUInteger groups;
@property (nonatomic, readonly, retain) id<MPSCNNConvolutionDataSource> dataSource;
@property (nonatomic) MPSCNNConvolutionGradientOption gradientOption;

- (instancetype)initWithDevice:(id<MTLDevice>)device
    weights:(id<MPSCNNConvolutionDataSource>)weights NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (void)reloadWeightsAndBiasesFromDataSource;
- (void)reloadWeightsAndBiasesWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    state:(MPSCNNConvolutionWeightsAndBiasesState *)state;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNBinaryConvolution : MPSCNNKernel

@property (nonatomic, readonly) NSUInteger inputFeatureChannels;
@property (nonatomic, readonly) NSUInteger outputFeatureChannels;

- (instancetype)initWithDevice:(id<MTLDevice>)device
    convolutionData:(id<MPSCNNConvolutionDataSource>)convolutionData scaleValue:(float)scaleValue
    type:(MPSCNNBinaryConvolutionType)type flags:(MPSCNNBinaryConvolutionFlags)flags;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    convolutionData:(id<MPSCNNConvolutionDataSource>)convolutionData
    outputBiasTerms:(const float * _Nullable)outputBiasTerms
    outputScaleTerms:(const float * _Nullable)outputScaleTerms
    inputBiasTerms:(const float * _Nullable)inputBiasTerms
    inputScaleTerms:(const float * _Nullable)inputScaleTerms type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNBinaryFullyConnected : MPSCNNBinaryConvolution

- (instancetype)initWithDevice:(id<MTLDevice>)device
    convolutionData:(id<MPSCNNConvolutionDataSource>)convolutionData scaleValue:(float)scaleValue
    type:(MPSCNNBinaryConvolutionType)type flags:(MPSCNNBinaryConvolutionFlags)flags;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    convolutionData:(id<MPSCNNConvolutionDataSource>)convolutionData
    outputBiasTerms:(const float * _Nullable)outputBiasTerms
    outputScaleTerms:(const float * _Nullable)outputScaleTerms
    inputBiasTerms:(const float * _Nullable)inputBiasTerms
    inputScaleTerms:(const float * _Nullable)inputScaleTerms type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNDepthWiseConvolutionDescriptor : MPSCNNConvolutionDescriptor

@property (nonatomic, readonly) NSUInteger channelMultiplier;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNFullyConnected : MPSCNNConvolution

- (instancetype)initWithDevice:(id<MTLDevice>)device
    weights:(id<MPSCNNConvolutionDataSource>)weights NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device
    convolutionDescriptor:(const MPSCNNConvolutionDescriptor *)convolutionDescriptor
    kernelWeights:(const float *)kernelWeights biasTerms:(const float * _Nullable)biasTerms
    flags:(MPSCNNConvolutionFlags)flags NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:weights:", ios(10.0, 11.0), tvos(10.0, 11.0));
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNFullyConnectedGradient : MPSCNNConvolutionGradient

- (instancetype)initWithDevice:(id<MTLDevice>)device
    weights:(id<MPSCNNConvolutionDataSource>)weights NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNSubPixelConvolutionDescriptor : MPSCNNConvolutionDescriptor

@property (nonatomic) NSUInteger subPixelScaleFactor;

@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNNGramMatrixCalculation : MPSCNNKernel

@property (nonatomic) float alpha;

- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device alpha:(float)alpha NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device;

@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNNGramMatrixCalculationGradient : MPSCNNGradientKernel

@property (nonatomic) float alpha;

- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device alpha:(float)alpha NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device;

@end

NS_ASSUME_NONNULL_END
#endif
