// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNNGraphNodes_h
#define MPSNNGraphNodes_h

#import <MetalPerformanceShaders/MPSCNNLoss.h>
#import <MetalPerformanceShaders/MPSCNNMath.h>
#import <MetalPerformanceShaders/MPSCNNConvolution.h>
#import <MetalPerformanceShaders/MPSCNNBatchNormalization.h>
#import <MetalPerformanceShaders/MPSCNNGroupNormalization.h>
#import <MetalPerformanceShaders/MPSCNNInstanceNormalization.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSNNFilterNode, MPSNNGradientFilterNode, MPSNNImageNode, MPSNNStateNode;
@class MPSNNLossGradientNode, MPSNNLabelsNode, MPSCNNConvolutionGradientStateNode;
@class MPSNNGradientStateNode, MPSNNBinaryGradientStateNode;
@class MPSCNNConvolutionTransposeGradientStateNode;

typedef void (^MPSGradientNodeBlock)(MPSNNFilterNode *gradientNode,
    MPSNNFilterNode *inferenceNode, MPSNNImageNode *inferenceSource, MPSNNImageNode *gradientSource);

@protocol MPSHandle <NSObject, NSSecureCoding>

- (NSString * _Nullable)label;

@end

@protocol MPSImageTransformProvider <NSSecureCoding>

- (MPSScaleTransform)transformForSourceImage:(MPSImage *)image handle:(id<MPSHandle> _Nullable)handle;

@end

@protocol MPSNNGramMatrixCallback <NSSecureCoding, NSCopying>

- (float)alphaForSourceImage:(MPSImage *)sourceImage destinationImage:(MPSImage *)destinationImage;

@end

@protocol MPSNNLossCallback <NSSecureCoding, NSCopying>

- (float)scalarWeightForSourceImage:(MPSImage *)sourceImage destinationImage:(MPSImage *)destinationImage;

@end

@protocol MPSNNTrainableNode <NSObject>

@property (nonatomic) MPSNNTrainingStyle trainingStyle;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNFilterNode : NSObject

- (instancetype)init NS_UNAVAILABLE;
@property (nonatomic, readonly) MPSNNImageNode *resultImage;
@property (nonatomic, readonly, nullable) MPSNNStateNode *resultState;
@property (nonatomic, readonly, nullable) NSArray<MPSNNStateNode *> *resultStates;
@property (nonatomic, retain) id<MPSNNPadding> paddingPolicy;
@property (atomic, copy, nullable) NSString *label;
- (MPSNNGradientFilterNode *)gradientFilterWithSource:(MPSNNImageNode *)gradientImage;
- (MPSNNGradientFilterNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)gradientImages;
- (NSArray<MPSNNGradientFilterNode *> *)gradientFiltersWithSources:(NSArray<MPSNNImageNode *> *)gradientImages;
- (NSArray<MPSNNGradientFilterNode *> *)gradientFiltersWithSource:(MPSNNImageNode *)gradientImage;
- (NSArray<MPSNNFilterNode *> * _Nullable)trainingGraphWithSourceGradient:(MPSNNImageNode * _Nullable)gradientImage
    nodeHandler:(MPSGradientNodeBlock _Nullable)nodeHandler
    API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNGradientFilterNode : MPSNNFilterNode

- (MPSNNGradientFilterNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)sourceGradient
    NS_UNAVAILABLE;
- (NSArray<MPSNNGradientFilterNode *> *)gradientFiltersWithSources:(NSArray<MPSNNImageNode *> *)sourceGradient
    NS_UNAVAILABLE;
- (MPSNNGradientFilterNode *)gradientFilterWithSource:(MPSNNImageNode *)sourceGradient NS_UNAVAILABLE;
- (NSArray<MPSNNGradientFilterNode *> *)gradientFiltersWithSource:(MPSNNImageNode *)sourceGradient
    NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNBatchNormalizationGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNBatchNormalizationNode : MPSNNFilterNode <MPSNNTrainableNode>

@property (nonatomic) MPSCNNBatchNormalizationFlags flags;
@property (nonatomic) MPSNNTrainingStyle trainingStyle
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0));
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNBatchNormalizationDataSource>)dataSource;
- (instancetype)initWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNBatchNormalizationDataSource>)dataSource;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNConvolutionNode : MPSNNFilterNode <MPSNNTrainableNode>

@property (nonatomic) MPSNNTrainingStyle trainingStyle
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0));
@property (nonatomic) MPSNNConvolutionAccumulatorPrecisionOption accumulatorPrecision
    API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights;
@property (nonatomic, readonly, nullable) MPSCNNConvolutionGradientStateNode *convolutionGradientState
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNBinaryConvolutionNode : MPSCNNConvolutionNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    scaleValue:(float)scaleValue type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    scaleValue:(float)scaleValue type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    outputBiasTerms:(const float * _Nullable)outputBiasTerms
    outputScaleTerms:(const float * _Nullable)outputScaleTerms
    inputBiasTerms:(const float * _Nullable)inputBiasTerms
    inputScaleTerms:(const float * _Nullable)inputScaleTerms type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    outputBiasTerms:(const float * _Nullable)outputBiasTerms
    outputScaleTerms:(const float * _Nullable)outputScaleTerms
    inputBiasTerms:(const float * _Nullable)inputBiasTerms
    inputScaleTerms:(const float * _Nullable)inputScaleTerms type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));
@property (nonatomic, readonly, nullable) MPSCNNConvolutionGradientStateNode *convolutionGradientState
    NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNBinaryFullyConnectedNode : MPSCNNBinaryConvolutionNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    scaleValue:(float)scaleValue type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    scaleValue:(float)scaleValue type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    outputBiasTerms:(const float * _Nullable)outputBiasTerms
    outputScaleTerms:(const float * _Nullable)outputScaleTerms
    inputBiasTerms:(const float * _Nullable)inputBiasTerms
    inputScaleTerms:(const float * _Nullable)inputScaleTerms type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    outputBiasTerms:(const float * _Nullable)outputBiasTerms
    outputScaleTerms:(const float * _Nullable)outputScaleTerms
    inputBiasTerms:(const float * _Nullable)inputBiasTerms
    inputScaleTerms:(const float * _Nullable)inputScaleTerms type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNConvolutionGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage
    convolutionGradientState:(MPSCNNConvolutionGradientStateNode *)gradientState
    weights:(id<MPSCNNConvolutionDataSource> _Nullable)weights;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage
    convolutionGradientState:(MPSCNNConvolutionGradientStateNode *)gradientState
    weights:(id<MPSCNNConvolutionDataSource> _Nullable)weights;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNStateNode : NSObject

- (instancetype)init NS_UNAVAILABLE;
@property (nonatomic, retain, nullable) id<MPSHandle> handle;
@property (nonatomic) BOOL exportFromGraph;
@property (nonatomic) BOOL synchronizeResource
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNGradientStateNode : MPSNNStateNode
@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNConvolutionGradientStateNode : MPSNNGradientStateNode
@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSCNNConvolutionTransposeGradientNode : MPSCNNConvolutionGradientNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage
    convolutionTransposeGradientState:(MPSCNNConvolutionTransposeGradientStateNode *)gradientState
    weights:(id<MPSCNNConvolutionDataSource> _Nullable)weights;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage
    convolutionTransposeGradientState:(MPSCNNConvolutionTransposeGradientStateNode *)gradientState
    weights:(id<MPSCNNConvolutionDataSource> _Nullable)weights;

@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSCNNConvolutionTransposeGradientStateNode : MPSCNNConvolutionGradientStateNode
@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNConvolutionTransposeNode : MPSCNNConvolutionNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode
    convolutionGradientState:(MPSCNNConvolutionGradientStateNode * _Nullable)convolutionGradientState
    weights:(id<MPSCNNConvolutionDataSource>)weights
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode
    convolutionGradientState:(MPSCNNConvolutionGradientStateNode * _Nullable)convolutionGradientState
    weights:(id<MPSCNNConvolutionDataSource>)weights
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));
@property (nonatomic, readonly, nullable) MPSCNNConvolutionGradientStateNode *convolutionGradientState
    NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNCrossChannelNormalizationGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelSize:(NSUInteger)kernelSize;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelSize:(NSUInteger)kernelSize;
@property (nonatomic, readonly) NSUInteger kernelSize;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNormalizationNode : MPSNNFilterNode

@property (nonatomic) float alpha;
@property (nonatomic) float beta;
@property (nonatomic) float delta;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNCrossChannelNormalizationNode : MPSCNNNormalizationNode

@property (nonatomic) NSUInteger kernelSizeInFeatureChannels;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize
    NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNPoolingGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight
    strideInPixelsX:(NSUInteger)strideInPixelsX strideInPixelsY:(NSUInteger)strideInPixelsY
    paddingPolicy:(id<MPSNNPadding> _Nullable)paddingPolicy;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight
    strideInPixelsX:(NSUInteger)strideInPixelsX strideInPixelsY:(NSUInteger)strideInPixelsY
    paddingPolicy:(id<MPSNNPadding> _Nullable)paddingPolicy;
@property (nonatomic, readonly) NSUInteger kernelWidth;
@property (nonatomic, readonly) NSUInteger kernelHeight;
@property (nonatomic, readonly) NSUInteger strideInPixelsX;
@property (nonatomic, readonly) NSUInteger strideInPixelsY;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNDilatedPoolingMaxGradientNode : MPSCNNPoolingGradientNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight
    strideInPixelsX:(NSUInteger)strideInPixelsX strideInPixelsY:(NSUInteger)strideInPixelsY
    dilationRateX:(NSUInteger)dilationRateX dilationRateY:(NSUInteger)dilationRateY;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight
    strideInPixelsX:(NSUInteger)strideInPixelsX strideInPixelsY:(NSUInteger)strideInPixelsY
    dilationRateX:(NSUInteger)dilationRateX dilationRateY:(NSUInteger)dilationRateY;
@property (nonatomic, readonly) NSUInteger dilationRateX;
@property (nonatomic, readonly) NSUInteger dilationRateY;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNDilatedPoolingMaxNode : MPSNNFilterNode

@property (nonatomic, readonly) NSUInteger dilationRateX;
@property (nonatomic, readonly) NSUInteger dilationRateY;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size
    stride:(NSUInteger)stride dilationRate:(NSUInteger)dilationRate;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY dilationRateX:(NSUInteger)dilationRateX
    dilationRateY:(NSUInteger)dilationRateY;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size
    stride:(NSUInteger)stride dilationRate:(NSUInteger)dilationRate;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNDropoutGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    keepProbability:(float)keepProbability seed:(NSUInteger)seed maskStrideInPixels:(MTLSize)maskStrideInPixels;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    keepProbability:(float)keepProbability seed:(NSUInteger)seed maskStrideInPixels:(MTLSize)maskStrideInPixels;
@property (nonatomic, readonly) float keepProbability;
@property (nonatomic, readonly) NSUInteger seed;
@property (nonatomic, readonly) MTLSize maskStrideInPixels;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNDropoutNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source;
- (instancetype)initWithSource:(MPSNNImageNode *)source;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source keepProbability:(float)keepProbability;
- (instancetype)initWithSource:(MPSNNImageNode *)source keepProbability:(float)keepProbability;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source keepProbability:(float)keepProbability
    seed:(NSUInteger)seed maskStrideInPixels:(MTLSize)maskStrideInPixels;
- (instancetype)initWithSource:(MPSNNImageNode *)source keepProbability:(float)keepProbability
    seed:(NSUInteger)seed maskStrideInPixels:(MTLSize)maskStrideInPixels NS_DESIGNATED_INITIALIZER;
@property (nonatomic, readonly) float keepProbability;
@property (nonatomic, readonly) NSUInteger seed;
@property (nonatomic, readonly) MTLSize maskStrideInPixels;

@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSCNNFullyConnectedGradientNode : MPSCNNConvolutionGradientNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage
    convolutionGradientState:(MPSCNNConvolutionGradientStateNode *)gradientState
    weights:(id<MPSCNNConvolutionDataSource> _Nullable)weights;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage
    convolutionGradientState:(MPSCNNConvolutionGradientStateNode *)gradientState
    weights:(id<MPSCNNConvolutionDataSource> _Nullable)weights;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNFullyConnectedNode : MPSCNNConvolutionNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights;

@end

API_AVAILABLE(macos(10.15.0), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSCNNGroupNormalizationGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;

@end

API_AVAILABLE(macos(10.15.0), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSCNNGroupNormalizationNode : MPSNNFilterNode <MPSNNTrainableNode>

@property (nonatomic) MPSNNTrainingStyle trainingStyle
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0));
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNGroupNormalizationDataSource>)dataSource;
- (instancetype)initWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNGroupNormalizationDataSource>)dataSource;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNInstanceNormalizationGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNInstanceNormalizationNode : MPSNNFilterNode <MPSNNTrainableNode>

@property (nonatomic) MPSNNTrainingStyle trainingStyle
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0));
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNInstanceNormalizationDataSource>)dataSource;
- (instancetype)initWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNInstanceNormalizationDataSource>)dataSource;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNLocalContrastNormalizationGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight;
@property (nonatomic) float alpha;
@property (nonatomic) float beta;
@property (nonatomic) float delta;
@property (nonatomic) float p0;
@property (nonatomic) float pm;
@property (nonatomic) float ps;
@property (nonatomic, readonly) NSUInteger kernelWidth;
@property (nonatomic, readonly) NSUInteger kernelHeight;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNLocalContrastNormalizationNode : MPSCNNNormalizationNode

@property (nonatomic) float pm;
@property (nonatomic) float ps;
@property (nonatomic) float p0;
@property (nonatomic) NSUInteger kernelWidth;
@property (nonatomic) NSUInteger kernelHeight;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize
    NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNLogSoftMaxGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNLogSoftMaxNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNLossNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source lossDescriptor:(MPSCNNLossDescriptor *)descriptor;
- (instancetype)initWithSource:(MPSNNImageNode *)source lossDescriptor:(MPSCNNLossDescriptor *)descriptor;
@property (nonatomic, readonly, retain) MPSNNLabelsNode *inputLabels;
- (MPSNNGradientFilterNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)gradientImages
    NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode descriptor:(MPSNNNeuronDescriptor *)descriptor
    API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
@property (nonatomic, readonly) float a;
@property (nonatomic, readonly) float b;
@property (nonatomic, readonly) float c;
- (instancetype)init NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronAbsoluteNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronELUNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNNeuronExponentialNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSCNNNeuronGeLUNode : MPSCNNNeuronNode

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNNeuronGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    descriptor:(MPSNNNeuronDescriptor *)descriptor;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    descriptor:(MPSNNNeuronDescriptor *)descriptor;
@property (nonatomic, readonly) MPSNNNeuronDescriptor *descriptor;
- (instancetype)init NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronHardSigmoidNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronLinearNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNNeuronLogarithmNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronPReLUNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode aData:(NSData *)aData;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode aData:(NSData *)aData;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode NS_UNAVAILABLE;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNNeuronPowerNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronReLUNNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronReLUNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronSigmoidNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronSoftPlusNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronSoftSignNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNNeuronTanHNode : MPSCNNNeuronNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNPoolingAverageGradientNode : MPSCNNPoolingGradientNode
@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNPoolingNode : MPSNNFilterNode

@property (nonatomic, readonly) NSUInteger kernelWidth
    API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
@property (nonatomic, readonly) NSUInteger kernelHeight
    API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
@property (nonatomic, readonly) NSUInteger strideInPixelsX
    API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
@property (nonatomic, readonly) NSUInteger strideInPixelsY
    API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size
    stride:(NSUInteger)stride;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size
    stride:(NSUInteger)stride;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNPoolingAverageNode : MPSCNNPoolingNode
@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNPoolingL2NormGradientNode : MPSCNNPoolingGradientNode
@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNPoolingL2NormNode : MPSCNNPoolingNode
@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNPoolingMaxGradientNode : MPSCNNPoolingGradientNode
@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNPoolingMaxNode : MPSCNNPoolingNode
@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNSoftMaxGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNSoftMaxNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNSpatialNormalizationGradientNode : MPSNNGradientFilterNode

@property (nonatomic) NSUInteger kernelWidth;
@property (nonatomic) NSUInteger kernelHeight;
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelSize:(NSUInteger)kernelSize;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelSize:(NSUInteger)kernelSize;
@property (nonatomic) float alpha;
@property (nonatomic) float beta;
@property (nonatomic) float delta;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNSpatialNormalizationNode : MPSCNNNormalizationNode

@property (nonatomic) NSUInteger kernelWidth;
@property (nonatomic) NSUInteger kernelHeight;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize
    NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNUpsamplingBilinearGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    scaleFactorX:(double)scaleFactorX scaleFactorY:(double)scaleFactorY;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    scaleFactorX:(double)scaleFactorX scaleFactorY:(double)scaleFactorY;
@property (nonatomic, readonly) double scaleFactorX;
@property (nonatomic, readonly) double scaleFactorY;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNUpsamplingBilinearNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY alignCorners:(BOOL)alignCorners;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY alignCorners:(BOOL)alignCorners;
@property (nonatomic, readonly) double scaleFactorX;
@property (nonatomic, readonly) double scaleFactorY;
@property (nonatomic, readonly) BOOL alignCorners;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNUpsamplingNearestGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    scaleFactorX:(double)scaleFactorX scaleFactorY:(double)scaleFactorY;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    scaleFactorX:(double)scaleFactorX scaleFactorY:(double)scaleFactorY;
@property (nonatomic, readonly) double scaleFactorX;
@property (nonatomic, readonly) double scaleFactorY;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSCNNUpsamplingNearestNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY;
@property (nonatomic, readonly) double scaleFactorX;
@property (nonatomic, readonly) double scaleFactorY;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNYOLOLossNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source lossDescriptor:(MPSCNNYOLOLossDescriptor *)descriptor;
- (instancetype)initWithSource:(MPSNNImageNode *)source lossDescriptor:(MPSCNNYOLOLossDescriptor *)descriptor;
@property (nonatomic, readonly, retain) MPSNNLabelsNode *inputLabels;
- (MPSNNGradientFilterNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)gradientImages
    NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNArithmeticGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNBinaryGradientStateNode *)gradientState
    isSecondarySourceFilter:(BOOL)isSecondarySourceFilter;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNBinaryGradientStateNode *)gradientState
    isSecondarySourceFilter:(BOOL)isSecondarySourceFilter;
- (instancetype)initWithGradientImages:(NSArray<MPSNNImageNode *> *)gradientImages
    forwardFilter:(MPSNNFilterNode *)filter isSecondarySourceFilter:(BOOL)isSecondarySourceFilter;
@property (nonatomic) float primaryScale;
@property (nonatomic) float secondaryScale;
@property (nonatomic) float bias;
@property (nonatomic) NSUInteger secondaryStrideInPixelsX;
@property (nonatomic) NSUInteger secondaryStrideInPixelsY;
@property (nonatomic) NSUInteger secondaryStrideInFeatureChannels;
@property (nonatomic) float minimumValue;
@property (nonatomic) float maximumValue;
@property (nonatomic, readonly) BOOL isSecondarySourceFilter;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNAdditionGradientNode : MPSNNArithmeticGradientNode
@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNBinaryArithmeticNode : MPSNNFilterNode

+ (instancetype)nodeWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes;
+ (instancetype)nodeWithLeftSource:(MPSNNImageNode *)left rightSource:(MPSNNImageNode *)right;
- (instancetype)initWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes;
- (instancetype)initWithLeftSource:(MPSNNImageNode *)left rightSource:(MPSNNImageNode *)right;
- (Class)gradientClass;
- (MPSNNGradientFilterNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)gradientImages
    NS_UNAVAILABLE;
- (NSArray<MPSNNGradientFilterNode *> *)gradientFiltersWithSources:(NSArray<MPSNNImageNode *> *)gradientImages
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));
@property (nonatomic) float primaryScale;
@property (nonatomic) float secondaryScale;
@property (nonatomic) float bias;
@property (nonatomic) NSUInteger primaryStrideInPixelsX;
@property (nonatomic) NSUInteger primaryStrideInPixelsY;
@property (nonatomic) NSUInteger primaryStrideInFeatureChannels;
@property (nonatomic) NSUInteger secondaryStrideInPixelsX;
@property (nonatomic) NSUInteger secondaryStrideInPixelsY;
@property (nonatomic) NSUInteger secondaryStrideInFeatureChannels;
@property (nonatomic) float minimumValue;
@property (nonatomic) float maximumValue;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNAdditionNode : MPSNNBinaryArithmeticNode
@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNBinaryGradientStateNode : MPSNNStateNode
@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNArithmeticGradientStateNode : MPSNNBinaryGradientStateNode
@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNScaleNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode outputSize:(MTLSize)size;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode
    transformProvider:(id<MPSImageTransformProvider> _Nullable)transformProvider outputSize:(MTLSize)size;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode outputSize:(MTLSize)size;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode
    transformProvider:(id<MPSImageTransformProvider> _Nullable)transformProvider outputSize:(MTLSize)size;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNBilinearScaleNode : MPSNNScaleNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNComparisonNode : MPSNNBinaryArithmeticNode

@property (nonatomic) MPSNNComparisonType comparisonType;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNConcatenationGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)gradientSourceNode
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)gradientSourceNode
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNConcatenationNode : MPSNNFilterNode

+ (instancetype)nodeWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes;
- (instancetype)initWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes;
- (MPSNNGradientFilterNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)gradientImages
    NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNDivisionNode : MPSNNBinaryArithmeticNode
@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSNNForwardLossNode : MPSNNFilterNode

@property (nonatomic, readonly) MPSCNNLossType lossType;
@property (nonatomic, readonly) MPSCNNReductionType reductionType;
@property (nonatomic, readonly) NSUInteger numberOfClasses;
@property (nonatomic, readonly) BOOL reduceAcrossBatch
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
@property (nonatomic, readonly) float weight;
@property (nonatomic, readonly) float labelSmoothing;
@property (nonatomic, readonly) float epsilon;
@property (nonatomic, readonly) float delta;
@property (nonatomic, retain, nullable) id<MPSNNLossCallback> propertyCallBack;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source labels:(MPSNNImageNode *)labels
    weights:(MPSNNImageNode *)weights lossDescriptor:(MPSCNNLossDescriptor *)descriptor;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source labels:(MPSNNImageNode *)labels
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor;
+ (instancetype)nodeWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor;
- (instancetype)initWithSource:(MPSNNImageNode *)source labels:(MPSNNImageNode *)labels
    weights:(MPSNNImageNode * _Nullable)weights lossDescriptor:(MPSCNNLossDescriptor *)descriptor;
- (instancetype)initWithSource:(MPSNNImageNode *)source labels:(MPSNNImageNode *)labels
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor;
- (instancetype)initWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor;
- (MPSNNLossGradientNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)sourceGradient;
- (NSArray<MPSNNLossGradientNode *> *)gradientFiltersWithSources:(NSArray<MPSNNImageNode *> *)sourceGradient;
- (MPSNNLossGradientNode *)gradientFilterWithSource:(MPSNNImageNode *)sourceGradient;
- (NSArray<MPSNNLossGradientNode *> *)gradientFiltersWithSource:(MPSNNImageNode *)sourceGradient;

@end

API_AVAILABLE(macos(10.15.0), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSNNGramMatrixCalculationGradientNode : MPSNNGradientFilterNode

@property (nonatomic, readonly) float alpha;
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    alpha:(float)alpha;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    alpha:(float)alpha;

@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSNNGramMatrixCalculationNode : MPSNNFilterNode

@property (nonatomic, readonly) float alpha;
@property (nonatomic, retain, nullable) id<MPSNNGramMatrixCallback> propertyCallBack;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode alpha:(float)alpha;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode alpha:(float)alpha;

@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNImageNode : NSObject

- (instancetype)initWithHandle:(NSObject<MPSHandle> * _Nullable)handle NS_DESIGNATED_INITIALIZER;
+ (instancetype)nodeWithHandle:(NSObject<MPSHandle> * _Nullable)handle;
+ (instancetype)exportedNodeWithHandle:(NSObject<MPSHandle> * _Nullable)handle;
- (instancetype)init NS_UNAVAILABLE;
@property (nonatomic, retain, nullable) id<MPSHandle> handle;
@property (nonatomic) MPSImageFeatureChannelFormat format;
@property (nonatomic, retain) id<MPSImageAllocator> imageAllocator;
@property (nonatomic) BOOL exportFromGraph;
@property (nonatomic) BOOL synchronizeResource
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));
@property (nonatomic) BOOL stopGradient API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0));

@end

API_AVAILABLE(macos(10.15.0), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSNNInitialGradientNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source;
- (instancetype)initWithSource:(MPSNNImageNode *)source;
- (MPSNNGradientFilterNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)gradientImages
    NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNLabelsNode : MPSNNStateNode
@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNLanczosScaleNode : MPSNNScaleNode
@end

API_AVAILABLE(macos(10.15.0), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSNNLossGradientNode : MPSNNGradientFilterNode

@property (nonatomic, readonly) MPSCNNLossType lossType;
@property (nonatomic, readonly) MPSCNNReductionType reductionType;
@property (nonatomic, readonly) NSUInteger numberOfClasses;
@property (nonatomic, readonly) BOOL reduceAcrossBatch
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
@property (nonatomic, readonly) float weight;
@property (nonatomic, readonly) float labelSmoothing;
@property (nonatomic, readonly) float epsilon;
@property (nonatomic, readonly) float delta;
@property (nonatomic, readonly) BOOL isLabelsGradientFilter;
@property (nonatomic, retain, nullable) id<MPSNNLossCallback> propertyCallBack;
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage labels:(MPSNNImageNode *)labels weights:(MPSNNImageNode *)weights
    gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter;
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage labels:(MPSNNImageNode *)labels
    gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter;
+ (instancetype)nodeWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes
    gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage labels:(MPSNNImageNode *)labels
    weights:(MPSNNImageNode * _Nullable)weights gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage labels:(MPSNNImageNode *)labels
    gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter;
- (instancetype)initWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes
    gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter;
- (MPSNNGradientFilterNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)gradientImages
    NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSNNMultiaryGradientStateNode : MPSNNStateNode
@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNMultiplicationGradientNode : MPSNNArithmeticGradientNode
@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNMultiplicationNode : MPSNNBinaryArithmeticNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNPadGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;

@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNPadNode : MPSNNFilterNode

@property (nonatomic) float fillValue;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source paddingSizeBefore:(MPSImageCoordinate)paddingSizeBefore
    paddingSizeAfter:(MPSImageCoordinate)paddingSizeAfter edgeMode:(MPSImageEdgeMode)edgeMode;
- (instancetype)initWithSource:(MPSNNImageNode *)source paddingSizeBefore:(MPSImageCoordinate)paddingSizeBefore
    paddingSizeAfter:(MPSImageCoordinate)paddingSizeAfter edgeMode:(MPSImageEdgeMode)edgeMode;

@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNUnaryReductionNode : MPSNNFilterNode

@property (nonatomic) MTLRegion clipRectSource;
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode;
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode;

@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionColumnMaxNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionColumnMeanNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionColumnMinNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionColumnSumNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionFeatureChannelsArgumentMaxNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionFeatureChannelsArgumentMinNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionFeatureChannelsMaxNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionFeatureChannelsMeanNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionFeatureChannelsMinNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionFeatureChannelsSumNode : MPSNNUnaryReductionNode

@property (nonatomic) float weight;

@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionRowMaxNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionRowMeanNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionRowMinNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionRowSumNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionSpatialMeanGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;

@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReductionSpatialMeanNode : MPSNNUnaryReductionNode
@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReshapeGradientNode : MPSNNGradientFilterNode

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;
- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState;

@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReshapeNode : MPSNNFilterNode

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source resultWidth:(NSUInteger)resultWidth
    resultHeight:(NSUInteger)resultHeight resultFeatureChannels:(NSUInteger)resultFeatureChannels;
- (instancetype)initWithSource:(MPSNNImageNode *)source resultWidth:(NSUInteger)resultWidth
    resultHeight:(NSUInteger)resultHeight resultFeatureChannels:(NSUInteger)resultFeatureChannels;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNSubtractionGradientNode : MPSNNArithmeticGradientNode
@end

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNSubtractionNode : MPSNNBinaryArithmeticNode
@end

NS_ASSUME_NONNULL_END

#endif
