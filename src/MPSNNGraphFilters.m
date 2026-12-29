// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSNNGraphInternal.h"
#import "MPSCNNLossInternal.h"

#if __OBJC2__
#include <float.h>

#pragma clang diagnostic ignored "-Wobjc-designated-initializers"

#define GRAPH_NUMERIC(type, property, conversion) \
- (type)property { return [self.mpsSettings[@#property] conversion]; }
#define GRAPH_NUMERIC_DEFAULT(type, property, conversion, fallback) \
- (type)property { NSNumber *value = self.mpsSettings[@#property]; return value ? [value conversion] : fallback; }
#define GRAPH_NUMERIC_SETTER(type, property, setter) \
- (void)setter:(type)value { self.mpsSettings[@#property] = @(value); }
#define GRAPH_STRUCT_SETTER(type, property, setter) \
- (void)setter:(type)value { self.mpsSettings[@#property] = [NSValue valueWithBytes:&value objCType:@encode(type)]; }

@interface MPSNNLabelsNode (MPSGraphLabels)
- (instancetype)initWithHandle:(NSObject<MPSHandle> *)handle;
@end

static Class neuronNodeClass(MPSCNNNeuronType type) {
    switch (type) {
        case MPSCNNNeuronTypeNone: return [MPSCNNNeuronNode class];
        case MPSCNNNeuronTypeAbsolute: return [MPSCNNNeuronAbsoluteNode class];
        case MPSCNNNeuronTypeELU: return [MPSCNNNeuronELUNode class];
        case MPSCNNNeuronTypeExponential: return [MPSCNNNeuronExponentialNode class];
        case MPSCNNNeuronTypeGeLU: return [MPSCNNNeuronGeLUNode class];
        case MPSCNNNeuronTypeHardSigmoid: return [MPSCNNNeuronHardSigmoidNode class];
        case MPSCNNNeuronTypeLinear: return [MPSCNNNeuronLinearNode class];
        case MPSCNNNeuronTypeLogarithm: return [MPSCNNNeuronLogarithmNode class];
        case MPSCNNNeuronTypePReLU: return [MPSCNNNeuronPReLUNode class];
        case MPSCNNNeuronTypePower: return [MPSCNNNeuronPowerNode class];
        case MPSCNNNeuronTypeReLUN: return [MPSCNNNeuronReLUNNode class];
        case MPSCNNNeuronTypeReLU: return [MPSCNNNeuronReLUNode class];
        case MPSCNNNeuronTypeSigmoid: return [MPSCNNNeuronSigmoidNode class];
        case MPSCNNNeuronTypeSoftPlus: return [MPSCNNNeuronSoftPlusNode class];
        case MPSCNNNeuronTypeSoftSign: return [MPSCNNNeuronSoftSignNode class];
        case MPSCNNNeuronTypeTanH: return [MPSCNNNeuronTanHNode class];
        default: return Nil;
    }
}
#else
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#endif

@implementation MPSCNNBatchNormalizationGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:nil];
}
#endif
@end

@implementation MPSCNNBatchNormalizationNode
#if __OBJC2__
GRAPH_NUMERIC(MPSCNNBatchNormalizationFlags, flags, unsignedIntegerValue)

GRAPH_NUMERIC_SETTER(MPSCNNBatchNormalizationFlags, flags, setFlags)

GRAPH_NUMERIC_DEFAULT(MPSNNTrainingStyle, trainingStyle, unsignedIntegerValue, MPSNNTrainingStyleUpdateDeviceGPU)

GRAPH_NUMERIC_SETTER(MPSNNTrainingStyle, trainingStyle, setTrainingStyle)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNBatchNormalizationDataSource>)dataSource {
    return [[[self alloc] initWithSource:source dataSource:dataSource] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNBatchNormalizationDataSource>)dataSource {
    return [self mpsInitWithImages:@[source] states:nil settings:@{@"dataSource": dataSource}];
}
#endif
@end

@implementation MPSCNNBinaryConvolutionNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    scaleValue:(float)scaleValue type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags {
    return [[[self alloc] initWithSource:sourceNode weights:weights scaleValue:scaleValue type:type flags:flags] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    scaleValue:(float)scaleValue type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{
        @"weights": weights,
        @"scaleValue": @(scaleValue),
        @"type": @(type),
        @"flags": @(flags)
    }];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    outputBiasTerms:(const float * _Nullable)outputBiasTerms
    outputScaleTerms:(const float * _Nullable)outputScaleTerms
    inputBiasTerms:(const float * _Nullable)inputBiasTerms
    inputScaleTerms:(const float * _Nullable)inputScaleTerms type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags {
    return [[[self alloc] initWithSource:sourceNode weights:weights outputBiasTerms:outputBiasTerms outputScaleTerms:outputScaleTerms inputBiasTerms:inputBiasTerms inputScaleTerms:inputScaleTerms type:type flags:flags] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights
    outputBiasTerms:(const float * _Nullable)outputBiasTerms
    outputScaleTerms:(const float * _Nullable)outputScaleTerms
    inputBiasTerms:(const float * _Nullable)inputBiasTerms
    inputScaleTerms:(const float * _Nullable)inputScaleTerms type:(MPSCNNBinaryConvolutionType)type
    flags:(MPSCNNBinaryConvolutionFlags)flags {
    MPSCNNConvolutionDescriptor *descriptor = [weights descriptor];
    CNNRequire(descriptor != nil, @"Binary convolution arrays need a weights descriptor");
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{
        @"weights": weights,
        @"outputBiasTerms": (outputBiasTerms ? [NSData dataWithBytes:outputBiasTerms length:MPSCheckedMultiply(descriptor.outputFeatureChannels, sizeof(float))] : (id)[NSNull null]),
        @"outputScaleTerms": (outputScaleTerms ? [NSData dataWithBytes:outputScaleTerms length:MPSCheckedMultiply(descriptor.outputFeatureChannels, sizeof(float))] : (id)[NSNull null]),
        @"inputBiasTerms": (inputBiasTerms ? [NSData dataWithBytes:inputBiasTerms length:MPSCheckedMultiply(descriptor.inputFeatureChannels, sizeof(float))] : (id)[NSNull null]),
        @"inputScaleTerms": (inputScaleTerms ? [NSData dataWithBytes:inputScaleTerms length:MPSCheckedMultiply(descriptor.inputFeatureChannels, sizeof(float))] : (id)[NSNull null]),
        @"type": @(type),
        @"flags": @(flags)
    }];
}
#endif
@end

@implementation MPSCNNBinaryFullyConnectedNode
@end

@implementation MPSCNNConvolutionGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage
    convolutionGradientState:(MPSCNNConvolutionGradientStateNode *)gradientState
    weights:(id<MPSCNNConvolutionDataSource> _Nullable)weights {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage convolutionGradientState:gradientState weights:weights] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage
    convolutionGradientState:(MPSCNNConvolutionGradientStateNode *)gradientState
    weights:(id<MPSCNNConvolutionDataSource> _Nullable)weights {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{@"weights": (weights ?: (id)[NSNull null])}];
}
#endif
@end

@implementation MPSCNNConvolutionNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(MPSNNTrainingStyle, trainingStyle, unsignedIntegerValue, MPSNNTrainingStyleUpdateDeviceGPU)

GRAPH_NUMERIC_SETTER(MPSNNTrainingStyle, trainingStyle, setTrainingStyle)

GRAPH_NUMERIC_DEFAULT(MPSNNConvolutionAccumulatorPrecisionOption, accumulatorPrecision, unsignedIntegerValue, MPSNNConvolutionAccumulatorPrecisionOptionFloat)

GRAPH_NUMERIC_SETTER(MPSNNConvolutionAccumulatorPrecisionOption, accumulatorPrecision, setAccumulatorPrecision)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights {
    return [[[self alloc] initWithSource:sourceNode weights:weights] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode weights:(id<MPSCNNConvolutionDataSource>)weights {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"weights": weights}];
}

- (MPSCNNConvolutionGradientStateNode *)convolutionGradientState {
    return (MPSCNNConvolutionGradientStateNode *)self.resultState;
}
#endif
@end

@implementation MPSCNNConvolutionTransposeGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage
    convolutionTransposeGradientState:(MPSCNNConvolutionTransposeGradientStateNode *)gradientState
    weights:(id<MPSCNNConvolutionDataSource> _Nullable)weights {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage convolutionTransposeGradientState:gradientState weights:weights] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage
    convolutionTransposeGradientState:(MPSCNNConvolutionTransposeGradientStateNode *)gradientState
    weights:(id<MPSCNNConvolutionDataSource> _Nullable)weights {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{@"weights": (weights ?: (id)[NSNull null])}];
}
#endif
@end

@implementation MPSCNNConvolutionTransposeNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode
    convolutionGradientState:(MPSCNNConvolutionGradientStateNode * _Nullable)convolutionGradientState
    weights:(id<MPSCNNConvolutionDataSource>)weights {
    return [[[self alloc] initWithSource:sourceNode convolutionGradientState:convolutionGradientState weights:weights] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode
    convolutionGradientState:(MPSCNNConvolutionGradientStateNode * _Nullable)convolutionGradientState
    weights:(id<MPSCNNConvolutionDataSource>)weights {
    return [self mpsInitWithImages:@[sourceNode] states:convolutionGradientState ? @[convolutionGradientState] : nil settings:@{@"weights": weights}];
}
#endif
@end

@implementation MPSCNNCrossChannelNormalizationGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelSize:(NSUInteger)kernelSize {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState kernelSize:kernelSize] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelSize:(NSUInteger)kernelSize {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{@"kernelSize": @(kernelSize)}];
}

GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelSize, unsignedIntegerValue, 3)
#endif
@end

@implementation MPSCNNCrossChannelNormalizationNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelSizeInFeatureChannels, unsignedIntegerValue, 3)

GRAPH_NUMERIC_SETTER(NSUInteger, kernelSizeInFeatureChannels, setKernelSizeInFeatureChannels)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize {
    return [[[self alloc] initWithSource:sourceNode kernelSize:kernelSize] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"kernelSizeInFeatureChannels": @(kernelSize)}];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self initWithSource:sourceNode kernelSize:3];
}
#endif
@end

@implementation MPSCNNDilatedPoolingMaxGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight
    strideInPixelsX:(NSUInteger)strideInPixelsX strideInPixelsY:(NSUInteger)strideInPixelsY
    dilationRateX:(NSUInteger)dilationRateX dilationRateY:(NSUInteger)dilationRateY {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState kernelWidth:kernelWidth kernelHeight:kernelHeight strideInPixelsX:strideInPixelsX strideInPixelsY:strideInPixelsY dilationRateX:dilationRateX dilationRateY:dilationRateY] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight
    strideInPixelsX:(NSUInteger)strideInPixelsX strideInPixelsY:(NSUInteger)strideInPixelsY
    dilationRateX:(NSUInteger)dilationRateX dilationRateY:(NSUInteger)dilationRateY {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{
        @"kernelWidth": @(kernelWidth),
        @"kernelHeight": @(kernelHeight),
        @"strideInPixelsX": @(strideInPixelsX),
        @"strideInPixelsY": @(strideInPixelsY),
        @"dilationRateX": @(dilationRateX),
        @"dilationRateY": @(dilationRateY)
    }];
}

GRAPH_NUMERIC_DEFAULT(NSUInteger, dilationRateX, unsignedIntegerValue, 1)

GRAPH_NUMERIC_DEFAULT(NSUInteger, dilationRateY, unsignedIntegerValue, 1)
#endif
@end

@implementation MPSCNNDilatedPoolingMaxNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(NSUInteger, dilationRateX, unsignedIntegerValue, 1)

GRAPH_NUMERIC_DEFAULT(NSUInteger, dilationRateY, unsignedIntegerValue, 1)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size {
    return [[[self alloc] initWithSource:sourceNode filterSize:size] autorelease];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size
    stride:(NSUInteger)stride dilationRate:(NSUInteger)dilationRate {
    return [[[self alloc] initWithSource:sourceNode filterSize:size stride:stride dilationRate:dilationRate] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY dilationRateX:(NSUInteger)dilationRateX
    dilationRateY:(NSUInteger)dilationRateY {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{
        @"kernelWidth": @(kernelWidth),
        @"kernelHeight": @(kernelHeight),
        @"strideInPixelsX": @(strideInPixelsX),
        @"strideInPixelsY": @(strideInPixelsY),
        @"dilationRateX": @(dilationRateX),
        @"dilationRateY": @(dilationRateY)
    }];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size
    stride:(NSUInteger)stride dilationRate:(NSUInteger)dilationRate {
    return [self initWithSource:sourceNode kernelWidth:size kernelHeight:size
        strideInPixelsX:stride strideInPixelsY:stride
        dilationRateX:dilationRate dilationRateY:dilationRate];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size {
    return [self initWithSource:sourceNode kernelWidth:size kernelHeight:size
        strideInPixelsX:size strideInPixelsY:size
        dilationRateX:size dilationRateY:size];
}
#endif
@end

@implementation MPSCNNDropoutGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    keepProbability:(float)keepProbability seed:(NSUInteger)seed maskStrideInPixels:(MTLSize)maskStrideInPixels {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState keepProbability:keepProbability seed:seed maskStrideInPixels:maskStrideInPixels] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    keepProbability:(float)keepProbability seed:(NSUInteger)seed maskStrideInPixels:(MTLSize)maskStrideInPixels {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{
        @"keepProbability": @(keepProbability),
        @"seed": @(seed),
        @"maskStrideInPixels": [NSValue valueWithBytes:&maskStrideInPixels objCType:@encode(MTLSize)]
    }];
}

GRAPH_NUMERIC(float, keepProbability, floatValue)

GRAPH_NUMERIC(NSUInteger, seed, unsignedIntegerValue)

- (MTLSize)maskStrideInPixels {
    NSValue *stored = self.mpsSettings[@"maskStrideInPixels"];
    MTLSize value = MTLSizeMake(1, 1, 1);
    [stored getValue:&value];
    return value;
}
#endif
@end

@implementation MPSCNNDropoutNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source {
    return [[[self alloc] initWithSource:source] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source {
    // Measured on macOS 27.3: keep half, unit stride, and a seed of its own for every node.
    return [self initWithSource:source keepProbability:0.5f seed:arc4random() maskStrideInPixels:MTLSizeMake(1, 1, 1)];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source keepProbability:(float)keepProbability {
    return [[[self alloc] initWithSource:source keepProbability:keepProbability] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source keepProbability:(float)keepProbability {
    // As above, a new seed and unit stride.
    return [self initWithSource:source keepProbability:keepProbability seed:arc4random() maskStrideInPixels:MTLSizeMake(1, 1, 1)];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source keepProbability:(float)keepProbability
    seed:(NSUInteger)seed maskStrideInPixels:(MTLSize)maskStrideInPixels {
    return [[[self alloc] initWithSource:source keepProbability:keepProbability seed:seed maskStrideInPixels:maskStrideInPixels] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source keepProbability:(float)keepProbability
    seed:(NSUInteger)seed maskStrideInPixels:(MTLSize)maskStrideInPixels {
    return [self mpsInitWithImages:@[source] states:nil settings:@{
        @"keepProbability": @(keepProbability),
        @"seed": @(seed),
        @"maskStrideInPixels": [NSValue valueWithBytes:&maskStrideInPixels objCType:@encode(MTLSize)]
    }];
}

GRAPH_NUMERIC(float, keepProbability, floatValue)

GRAPH_NUMERIC(NSUInteger, seed, unsignedIntegerValue)

- (MTLSize)maskStrideInPixels {
    NSValue *stored = self.mpsSettings[@"maskStrideInPixels"];
    MTLSize value = MTLSizeMake(1, 1, 1);
    [stored getValue:&value];
    return value;
}
#endif
@end

@implementation MPSCNNFullyConnectedGradientNode
@end

@implementation MPSCNNFullyConnectedNode
@end

@implementation MPSCNNGroupNormalizationGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:nil];
}
#endif
@end

@implementation MPSCNNGroupNormalizationNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(MPSNNTrainingStyle, trainingStyle, unsignedIntegerValue, MPSNNTrainingStyleUpdateDeviceGPU)

GRAPH_NUMERIC_SETTER(MPSNNTrainingStyle, trainingStyle, setTrainingStyle)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNGroupNormalizationDataSource>)dataSource {
    return [[[self alloc] initWithSource:source dataSource:dataSource] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNGroupNormalizationDataSource>)dataSource {
    return [self mpsInitWithImages:@[source] states:nil settings:@{@"dataSource": dataSource}];
}
#endif
@end

@implementation MPSCNNInstanceNormalizationGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:nil];
}
#endif
@end

@implementation MPSCNNInstanceNormalizationNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(MPSNNTrainingStyle, trainingStyle, unsignedIntegerValue, MPSNNTrainingStyleUpdateDeviceGPU)

GRAPH_NUMERIC_SETTER(MPSNNTrainingStyle, trainingStyle, setTrainingStyle)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNInstanceNormalizationDataSource>)dataSource {
    return [[[self alloc] initWithSource:source dataSource:dataSource] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source
    dataSource:(id<MPSCNNInstanceNormalizationDataSource>)dataSource {
    return [self mpsInitWithImages:@[source] states:nil settings:@{@"dataSource": dataSource}];
}
#endif
@end

@implementation MPSCNNLocalContrastNormalizationGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState kernelWidth:kernelWidth kernelHeight:kernelHeight] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{@"kernelWidth": @(kernelWidth), @"kernelHeight": @(kernelHeight)}];
}

GRAPH_NUMERIC_DEFAULT(float, alpha, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, alpha, setAlpha)

GRAPH_NUMERIC_DEFAULT(float, beta, floatValue, 0.5f)

GRAPH_NUMERIC_SETTER(float, beta, setBeta)

GRAPH_NUMERIC_DEFAULT(float, delta, floatValue, 0x1p-10f)

GRAPH_NUMERIC_SETTER(float, delta, setDelta)

GRAPH_NUMERIC_DEFAULT(float, p0, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, p0, setP0)

GRAPH_NUMERIC(float, pm, floatValue)

GRAPH_NUMERIC_SETTER(float, pm, setPm)

GRAPH_NUMERIC_DEFAULT(float, ps, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, ps, setPs)

GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelWidth, unsignedIntegerValue, 3)

GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelHeight, unsignedIntegerValue, 3)
#endif
@end

@implementation MPSCNNLocalContrastNormalizationNode
#if __OBJC2__
GRAPH_NUMERIC(float, pm, floatValue)

GRAPH_NUMERIC_SETTER(float, pm, setPm)

GRAPH_NUMERIC_DEFAULT(float, ps, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, ps, setPs)

GRAPH_NUMERIC_DEFAULT(float, p0, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, p0, setP0)

GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelWidth, unsignedIntegerValue, 3)

GRAPH_NUMERIC_SETTER(NSUInteger, kernelWidth, setKernelWidth)

GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelHeight, unsignedIntegerValue, 3)

GRAPH_NUMERIC_SETTER(NSUInteger, kernelHeight, setKernelHeight)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize {
    return [[[self alloc] initWithSource:sourceNode kernelSize:kernelSize] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"kernelWidth": @(kernelSize), @"kernelHeight": @(kernelSize)}];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self initWithSource:sourceNode kernelSize:3];
}
#endif
@end

@implementation MPSCNNLogSoftMaxGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:nil];
}
#endif
@end

@implementation MPSCNNLogSoftMaxNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:nil];
}
#endif
@end

@implementation MPSCNNLossNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source lossDescriptor:(MPSCNNLossDescriptor *)descriptor {
    return [[[self alloc] initWithSource:source lossDescriptor:descriptor] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source lossDescriptor:(MPSCNNLossDescriptor *)descriptor {
    MPSNNLabelsNode *labels = [[[MPSNNLabelsNode alloc] initWithHandle:nil] autorelease];
    return [self mpsInitWithImages:@[source] states:@[labels] settings:@{@"descriptor": CNNLossSnapshot(descriptor)}];
}

- (MPSNNLabelsNode *)inputLabels {
    return (MPSNNLabelsNode *)self.mpsInputStates.firstObject;
}
#endif
@end

@implementation MPSCNNNeuronAbsoluteNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeAbsolute]}];
}
#endif
@end

@implementation MPSCNNNeuronELUNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a {
    return [[[self alloc] initWithSource:sourceNode a:a] autorelease];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeELU]}];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeELU a:a]}];
}
#endif
@end

@implementation MPSCNNNeuronExponentialNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c {
    return [[[self alloc] initWithSource:sourceNode a:a b:b c:c] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeExponential a:a b:b c:c]}];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeExponential]}];
}
#endif
@end

@implementation MPSCNNNeuronGeLUNode
#if __OBJC2__
- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeGeLU]}];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}
#endif
@end

@implementation MPSCNNNeuronGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    descriptor:(MPSNNNeuronDescriptor *)descriptor {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState descriptor:descriptor] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    descriptor:(MPSNNNeuronDescriptor *)descriptor {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{@"descriptor": [[descriptor copy] autorelease]}];
}

- (MPSNNNeuronDescriptor *)descriptor {
    return self.mpsSettings[@"descriptor"];
}
#endif
@end

@implementation MPSCNNNeuronHardSigmoidNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b {
    return [[[self alloc] initWithSource:sourceNode a:a b:b] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeHardSigmoid a:a b:b]}];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeHardSigmoid]}];
}
#endif
@end

@implementation MPSCNNNeuronLinearNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b {
    return [[[self alloc] initWithSource:sourceNode a:a b:b] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeLinear a:a b:b]}];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeLinear]}];
}
#endif
@end

@implementation MPSCNNNeuronLogarithmNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c {
    return [[[self alloc] initWithSource:sourceNode a:a b:b c:c] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeLogarithm a:a b:b c:c]}];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeLogarithm]}];
}
#endif
@end

@implementation MPSCNNNeuronNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode descriptor:(MPSNNNeuronDescriptor *)descriptor {
    Class concrete = neuronNodeClass(descriptor.neuronType);
    CNNRequire(concrete != Nil, @"Unknown neuron type");
    return [[[concrete alloc] mpsInitWithImages:@[sourceNode] states:nil
        settings:@{@"descriptor": [[descriptor copy] autorelease]}] autorelease];
}

- (float)a {
    return [(MPSNNNeuronDescriptor *)self.mpsSettings[@"descriptor"] a];
}

- (float)b {
    return [(MPSNNNeuronDescriptor *)self.mpsSettings[@"descriptor"] b];
}

- (float)c {
    return [(MPSNNNeuronDescriptor *)self.mpsSettings[@"descriptor"] c];
}
#endif
@end

@implementation MPSCNNNeuronPReLUNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode aData:(NSData *)aData {
    return [[[self alloc] initWithSource:sourceNode aData:aData] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode aData:(NSData *)aData {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronPReLUDescriptorWithData:aData noCopy:false]}];
}
#endif
@end

@implementation MPSCNNNeuronPowerNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c {
    return [[[self alloc] initWithSource:sourceNode a:a b:b c:c] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b c:(float)c {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypePower a:a b:b c:c]}];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypePower]}];
}
#endif
@end

@implementation MPSCNNNeuronReLUNNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b {
    return [[[self alloc] initWithSource:sourceNode a:a b:b] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeReLUN a:a b:b]}];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeReLUN]}];
}
#endif
@end

@implementation MPSCNNNeuronReLUNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a {
    return [[[self alloc] initWithSource:sourceNode a:a] autorelease];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeReLU]}];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeReLU a:a]}];
}
#endif
@end

@implementation MPSCNNNeuronSigmoidNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeSigmoid]}];
}
#endif
@end

@implementation MPSCNNNeuronSoftPlusNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b {
    return [[[self alloc] initWithSource:sourceNode a:a b:b] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeSoftPlus a:a b:b]}];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeSoftPlus]}];
}
#endif
@end

@implementation MPSCNNNeuronSoftSignNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeSoftSign]}];
}
#endif
@end

@implementation MPSCNNNeuronTanHNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b {
    return [[[self alloc] initWithSource:sourceNode a:a b:b] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode a:(float)a b:(float)b {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeTanH a:a b:b]}];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"descriptor": [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeTanH]}];
}
#endif
@end

@implementation MPSCNNNormalizationNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(float, alpha, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, alpha, setAlpha)

GRAPH_NUMERIC_DEFAULT(float, beta, floatValue, 5)

GRAPH_NUMERIC_SETTER(float, beta, setBeta)

GRAPH_NUMERIC_DEFAULT(float, delta, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, delta, setDelta)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:nil];
}
#endif
@end

@implementation MPSCNNPoolingAverageGradientNode
@end

@implementation MPSCNNPoolingAverageNode
@end

@implementation MPSCNNPoolingGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight
    strideInPixelsX:(NSUInteger)strideInPixelsX strideInPixelsY:(NSUInteger)strideInPixelsY
    paddingPolicy:(id<MPSNNPadding> _Nullable)paddingPolicy {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState kernelWidth:kernelWidth kernelHeight:kernelHeight strideInPixelsX:strideInPixelsX strideInPixelsY:strideInPixelsY paddingPolicy:paddingPolicy] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelWidth:(NSUInteger)kernelWidth kernelHeight:(NSUInteger)kernelHeight
    strideInPixelsX:(NSUInteger)strideInPixelsX strideInPixelsY:(NSUInteger)strideInPixelsY
    paddingPolicy:(id<MPSNNPadding> _Nullable)paddingPolicy {
    self = [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{
        @"kernelWidth": @(kernelWidth),
        @"kernelHeight": @(kernelHeight),
        @"strideInPixelsX": @(strideInPixelsX),
        @"strideInPixelsY": @(strideInPixelsY)
    }];
    self.paddingPolicy = paddingPolicy;
    return self;
}

GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelWidth, unsignedIntegerValue, 3)

GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelHeight, unsignedIntegerValue, 3)

GRAPH_NUMERIC_DEFAULT(NSUInteger, strideInPixelsX, unsignedIntegerValue, 1)

GRAPH_NUMERIC_DEFAULT(NSUInteger, strideInPixelsY, unsignedIntegerValue, 1)
#endif
@end

@implementation MPSCNNPoolingL2NormGradientNode
@end

@implementation MPSCNNPoolingL2NormNode
@end

@implementation MPSCNNPoolingMaxGradientNode
@end

@implementation MPSCNNPoolingMaxNode
@end

@implementation MPSCNNPoolingNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelWidth, unsignedIntegerValue, 3)

GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelHeight, unsignedIntegerValue, 3)

GRAPH_NUMERIC_DEFAULT(NSUInteger, strideInPixelsX, unsignedIntegerValue, 1)

GRAPH_NUMERIC_DEFAULT(NSUInteger, strideInPixelsY, unsignedIntegerValue, 1)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size {
    return [[[self alloc] initWithSource:sourceNode filterSize:size] autorelease];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size
    stride:(NSUInteger)stride {
    return [[[self alloc] initWithSource:sourceNode filterSize:size stride:stride] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{
        @"kernelWidth": @(kernelWidth),
        @"kernelHeight": @(kernelHeight),
        @"strideInPixelsX": @(strideInPixelsX),
        @"strideInPixelsY": @(strideInPixelsY)
    }];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size
    stride:(NSUInteger)stride {
    return [self initWithSource:sourceNode kernelWidth:size kernelHeight:size
        strideInPixelsX:stride strideInPixelsY:stride];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode filterSize:(NSUInteger)size {
    return [self initWithSource:sourceNode kernelWidth:size kernelHeight:size
        strideInPixelsX:size strideInPixelsY:size];
}
#endif
@end

@implementation MPSCNNSoftMaxGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:nil];
}
#endif
@end

@implementation MPSCNNSoftMaxNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:nil];
}
#endif
@end

@implementation MPSCNNSpatialNormalizationGradientNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelWidth, unsignedIntegerValue, 3)

GRAPH_NUMERIC_SETTER(NSUInteger, kernelWidth, setKernelWidth)

GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelHeight, unsignedIntegerValue, 3)

GRAPH_NUMERIC_SETTER(NSUInteger, kernelHeight, setKernelHeight)

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelSize:(NSUInteger)kernelSize {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState kernelSize:kernelSize] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    kernelSize:(NSUInteger)kernelSize {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{@"kernelWidth": @(kernelSize), @"kernelHeight": @(kernelSize)}];
}

GRAPH_NUMERIC_DEFAULT(float, alpha, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, alpha, setAlpha)

GRAPH_NUMERIC_DEFAULT(float, beta, floatValue, 5)

GRAPH_NUMERIC_SETTER(float, beta, setBeta)

GRAPH_NUMERIC_DEFAULT(float, delta, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, delta, setDelta)
#endif
@end

@implementation MPSCNNSpatialNormalizationNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelWidth, unsignedIntegerValue, 3)

GRAPH_NUMERIC_SETTER(NSUInteger, kernelWidth, setKernelWidth)

GRAPH_NUMERIC_DEFAULT(NSUInteger, kernelHeight, unsignedIntegerValue, 3)

GRAPH_NUMERIC_SETTER(NSUInteger, kernelHeight, setKernelHeight)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize {
    return [[[self alloc] initWithSource:sourceNode kernelSize:kernelSize] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode kernelSize:(NSUInteger)kernelSize {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"kernelWidth": @(kernelSize), @"kernelHeight": @(kernelSize)}];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self initWithSource:sourceNode kernelSize:3];
}
#endif
@end

@implementation MPSCNNUpsamplingBilinearGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    scaleFactorX:(double)scaleFactorX scaleFactorY:(double)scaleFactorY {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState scaleFactorX:scaleFactorX scaleFactorY:scaleFactorY] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    scaleFactorX:(double)scaleFactorX scaleFactorY:(double)scaleFactorY {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{@"scaleFactorX": @(scaleFactorX), @"scaleFactorY": @(scaleFactorY)}];
}

GRAPH_NUMERIC_DEFAULT(double, scaleFactorX, doubleValue, 1)

GRAPH_NUMERIC_DEFAULT(double, scaleFactorY, doubleValue, 1)
#endif
@end

@implementation MPSCNNUpsamplingBilinearNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY {
    return [[[self alloc] initWithSource:sourceNode integerScaleFactorX:integerScaleFactorX integerScaleFactorY:integerScaleFactorY] autorelease];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY alignCorners:(BOOL)alignCorners {
    return [[[self alloc] initWithSource:sourceNode integerScaleFactorX:integerScaleFactorX integerScaleFactorY:integerScaleFactorY alignCorners:alignCorners] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{
        @"scaleFactorX": @(integerScaleFactorX),
        @"scaleFactorY": @(integerScaleFactorY)
    }];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY alignCorners:(BOOL)alignCorners {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{
        @"scaleFactorX": @(integerScaleFactorX),
        @"scaleFactorY": @(integerScaleFactorY),
        @"alignCorners": @(alignCorners)
    }];
}

GRAPH_NUMERIC_DEFAULT(double, scaleFactorX, doubleValue, 1)

GRAPH_NUMERIC_DEFAULT(double, scaleFactorY, doubleValue, 1)

GRAPH_NUMERIC(BOOL, alignCorners, boolValue)
#endif
@end

@implementation MPSCNNUpsamplingNearestGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    scaleFactorX:(double)scaleFactorX scaleFactorY:(double)scaleFactorY {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState scaleFactorX:scaleFactorX scaleFactorY:scaleFactorY] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    scaleFactorX:(double)scaleFactorX scaleFactorY:(double)scaleFactorY {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{@"scaleFactorX": @(scaleFactorX), @"scaleFactorY": @(scaleFactorY)}];
}

GRAPH_NUMERIC_DEFAULT(double, scaleFactorX, doubleValue, 1)

GRAPH_NUMERIC_DEFAULT(double, scaleFactorY, doubleValue, 1)
#endif
@end

@implementation MPSCNNUpsamplingNearestNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY {
    return [[[self alloc] initWithSource:sourceNode integerScaleFactorX:integerScaleFactorX integerScaleFactorY:integerScaleFactorY] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode integerScaleFactorX:(NSUInteger)integerScaleFactorX
    integerScaleFactorY:(NSUInteger)integerScaleFactorY {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{
        @"scaleFactorX": @(integerScaleFactorX),
        @"scaleFactorY": @(integerScaleFactorY)
    }];
}

GRAPH_NUMERIC_DEFAULT(double, scaleFactorX, doubleValue, 1)

GRAPH_NUMERIC_DEFAULT(double, scaleFactorY, doubleValue, 1)
#endif
@end

@implementation MPSCNNYOLOLossNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source lossDescriptor:(MPSCNNYOLOLossDescriptor *)descriptor {
    return [[[self alloc] initWithSource:source lossDescriptor:descriptor] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source lossDescriptor:(MPSCNNYOLOLossDescriptor *)descriptor {
    MPSNNLabelsNode *labels = [[[MPSNNLabelsNode alloc] initWithHandle:nil] autorelease];
    return [self mpsInitWithImages:@[source] states:@[labels] settings:@{@"descriptor": descriptor}];
}

- (MPSNNLabelsNode *)inputLabels {
    return (MPSNNLabelsNode *)self.mpsInputStates.firstObject;
}
#endif
@end

@implementation MPSNNAdditionGradientNode
@end

@implementation MPSNNAdditionNode
@end

@implementation MPSNNArithmeticGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNBinaryGradientStateNode *)gradientState
    isSecondarySourceFilter:(BOOL)isSecondarySourceFilter {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState isSecondarySourceFilter:isSecondarySourceFilter] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNBinaryGradientStateNode *)gradientState
    isSecondarySourceFilter:(BOOL)isSecondarySourceFilter {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{@"isSecondarySourceFilter": @(isSecondarySourceFilter)}];
}

- (instancetype)initWithGradientImages:(NSArray<MPSNNImageNode *> *)gradientImages
    forwardFilter:(MPSNNFilterNode *)filter isSecondarySourceFilter:(BOOL)isSecondarySourceFilter {
    CNNRequire(gradientImages.count == 1 && filter.mpsInputs.count == 2, @"Arithmetic gradient requires a binary forward filter");
    return [self initWithSourceGradient:gradientImages[0] sourceImage:filter.mpsInputs[isSecondarySourceFilter ? 0 : 1]
        gradientState:(MPSNNBinaryGradientStateNode *)filter.resultState isSecondarySourceFilter:isSecondarySourceFilter];
}

GRAPH_NUMERIC_DEFAULT(float, primaryScale, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, primaryScale, setPrimaryScale)

GRAPH_NUMERIC_DEFAULT(float, secondaryScale, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, secondaryScale, setSecondaryScale)

GRAPH_NUMERIC(float, bias, floatValue)

GRAPH_NUMERIC_SETTER(float, bias, setBias)

GRAPH_NUMERIC_DEFAULT(NSUInteger, secondaryStrideInPixelsX, unsignedIntegerValue, 1)

GRAPH_NUMERIC_SETTER(NSUInteger, secondaryStrideInPixelsX, setSecondaryStrideInPixelsX)

GRAPH_NUMERIC_DEFAULT(NSUInteger, secondaryStrideInPixelsY, unsignedIntegerValue, 1)

GRAPH_NUMERIC_SETTER(NSUInteger, secondaryStrideInPixelsY, setSecondaryStrideInPixelsY)

GRAPH_NUMERIC_DEFAULT(NSUInteger, secondaryStrideInFeatureChannels, unsignedIntegerValue, 1)

GRAPH_NUMERIC_SETTER(NSUInteger, secondaryStrideInFeatureChannels, setSecondaryStrideInFeatureChannels)

GRAPH_NUMERIC_DEFAULT(float, minimumValue, floatValue, -FLT_MAX)

GRAPH_NUMERIC_SETTER(float, minimumValue, setMinimumValue)

GRAPH_NUMERIC_DEFAULT(float, maximumValue, floatValue, FLT_MAX)

GRAPH_NUMERIC_SETTER(float, maximumValue, setMaximumValue)

GRAPH_NUMERIC(BOOL, isSecondarySourceFilter, boolValue)
#endif
@end

@implementation MPSNNBilinearScaleNode
@end

@implementation MPSNNBinaryArithmeticNode
#if __OBJC2__
+ (instancetype)nodeWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes {
    return [[[self alloc] initWithSources:sourceNodes] autorelease];
}

+ (instancetype)nodeWithLeftSource:(MPSNNImageNode *)left rightSource:(MPSNNImageNode *)right {
    return [[[self alloc] initWithLeftSource:left rightSource:right] autorelease];
}

- (instancetype)initWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes {
    CNNRequire(sourceNodes.count == 2, @"Arithmetic nodes require two source images");
    return [self mpsInitWithImages:sourceNodes states:nil settings:nil];
}

- (instancetype)initWithLeftSource:(MPSNNImageNode *)left rightSource:(MPSNNImageNode *)right {
    CNNRequire(left && right, @"Arithmetic nodes require two source images");
    return [self mpsInitWithImages:@[left, right] states:nil settings:nil];
}

- (Class)gradientClass {
    return MPSNNGradientClass(self.class);
}

GRAPH_NUMERIC_DEFAULT(float, primaryScale, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, primaryScale, setPrimaryScale)

GRAPH_NUMERIC_DEFAULT(float, secondaryScale, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, secondaryScale, setSecondaryScale)

GRAPH_NUMERIC(float, bias, floatValue)

GRAPH_NUMERIC_SETTER(float, bias, setBias)

GRAPH_NUMERIC_DEFAULT(NSUInteger, primaryStrideInPixelsX, unsignedIntegerValue, 1)

GRAPH_NUMERIC_SETTER(NSUInteger, primaryStrideInPixelsX, setPrimaryStrideInPixelsX)

GRAPH_NUMERIC_DEFAULT(NSUInteger, primaryStrideInPixelsY, unsignedIntegerValue, 1)

GRAPH_NUMERIC_SETTER(NSUInteger, primaryStrideInPixelsY, setPrimaryStrideInPixelsY)

GRAPH_NUMERIC_DEFAULT(NSUInteger, primaryStrideInFeatureChannels, unsignedIntegerValue, 1)

GRAPH_NUMERIC_SETTER(NSUInteger, primaryStrideInFeatureChannels, setPrimaryStrideInFeatureChannels)

GRAPH_NUMERIC_DEFAULT(NSUInteger, secondaryStrideInPixelsX, unsignedIntegerValue, 1)

GRAPH_NUMERIC_SETTER(NSUInteger, secondaryStrideInPixelsX, setSecondaryStrideInPixelsX)

GRAPH_NUMERIC_DEFAULT(NSUInteger, secondaryStrideInPixelsY, unsignedIntegerValue, 1)

GRAPH_NUMERIC_SETTER(NSUInteger, secondaryStrideInPixelsY, setSecondaryStrideInPixelsY)

GRAPH_NUMERIC_DEFAULT(NSUInteger, secondaryStrideInFeatureChannels, unsignedIntegerValue, 1)

GRAPH_NUMERIC_SETTER(NSUInteger, secondaryStrideInFeatureChannels, setSecondaryStrideInFeatureChannels)

GRAPH_NUMERIC_DEFAULT(float, minimumValue, floatValue, -FLT_MAX)

GRAPH_NUMERIC_SETTER(float, minimumValue, setMinimumValue)

GRAPH_NUMERIC_DEFAULT(float, maximumValue, floatValue, FLT_MAX)

GRAPH_NUMERIC_SETTER(float, maximumValue, setMaximumValue)
#endif
@end

@implementation MPSNNComparisonNode
#if __OBJC2__
GRAPH_NUMERIC(MPSNNComparisonType, comparisonType, unsignedIntegerValue)

GRAPH_NUMERIC_SETTER(MPSNNComparisonType, comparisonType, setComparisonType)
#endif
@end

@implementation MPSNNConcatenationGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)gradientSourceNode
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [[[self alloc] initWithSourceGradient:gradientSourceNode sourceImage:sourceImage gradientState:gradientState] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)gradientSourceNode
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [self mpsInitWithImages:@[gradientSourceNode, sourceImage] states:@[gradientState] settings:nil];
}
#endif
@end

@implementation MPSNNConcatenationNode
#if __OBJC2__
+ (instancetype)nodeWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes {
    return [[[self alloc] initWithSources:sourceNodes] autorelease];
}

- (instancetype)initWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes {
    return [self mpsInitWithImages:sourceNodes states:nil settings:nil];
}
#endif
@end

@implementation MPSNNDivisionNode
@end

@implementation MPSNNForwardLossNode
#if __OBJC2__
- (MPSCNNLossType)lossType {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] lossType];
}

- (MPSCNNReductionType)reductionType {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] reductionType];
}

- (NSUInteger)numberOfClasses {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] numberOfClasses];
}

- (BOOL)reduceAcrossBatch {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] reduceAcrossBatch];
}

- (float)weight {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] weight];
}

- (float)labelSmoothing {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] labelSmoothing];
}

- (float)epsilon {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] epsilon];
}

- (float)delta {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] delta];
}

- (id<MPSNNLossCallback>)propertyCallBack {
    return self.mpsSettings[@"propertyCallBack"];
}

- (void)setPropertyCallBack:(id<MPSNNLossCallback>)value {
    if (value) self.mpsSettings[@"propertyCallBack"] = value;
    else [self.mpsSettings removeObjectForKey:@"propertyCallBack"];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source labels:(MPSNNImageNode *)labels
    weights:(MPSNNImageNode *)weights lossDescriptor:(MPSCNNLossDescriptor *)descriptor {
    return [[[self alloc] initWithSource:source labels:labels weights:weights lossDescriptor:descriptor] autorelease];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source labels:(MPSNNImageNode *)labels
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor {
    return [[[self alloc] initWithSource:source labels:labels lossDescriptor:descriptor] autorelease];
}

+ (instancetype)nodeWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor {
    return [[[self alloc] initWithSources:sourceNodes lossDescriptor:descriptor] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source labels:(MPSNNImageNode *)labels
    weights:(MPSNNImageNode * _Nullable)weights lossDescriptor:(MPSCNNLossDescriptor *)descriptor {
    return [self mpsInitWithImages:weights ? @[source, labels, weights] : @[source, labels] states:nil settings:@{@"descriptor": CNNLossSnapshot(descriptor)}];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source labels:(MPSNNImageNode *)labels
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor {
    return [self mpsInitWithImages:@[source, labels] states:nil settings:@{@"descriptor": CNNLossSnapshot(descriptor)}];
}

- (instancetype)initWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor {
    CNNRequire(sourceNodes.count == 2 || sourceNodes.count == 3, @"Wrong number of loss node inputs");
    return [self mpsInitWithImages:sourceNodes states:nil settings:@{@"descriptor": CNNLossSnapshot(descriptor)}];
}
- (MPSNNLossGradientNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)sources {
    return [self gradientFiltersWithSources:sources].firstObject;
}

- (NSArray<MPSNNLossGradientNode *> *)gradientFiltersWithSources:(NSArray<MPSNNImageNode *> *)sources {
    return (id)[super gradientFiltersWithSources:sources];
}

- (MPSNNLossGradientNode *)gradientFilterWithSource:(MPSNNImageNode *)source {
    return [self gradientFilterWithSources:@[source]];
}

- (NSArray<MPSNNLossGradientNode *> *)gradientFiltersWithSource:(MPSNNImageNode *)source {
    return [self gradientFiltersWithSources:@[source]];
}

#endif
@end

@implementation MPSNNGramMatrixCalculationGradientNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(float, alpha, floatValue, 1)

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:nil];
}

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    alpha:(float)alpha {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState alpha:alpha] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState
    alpha:(float)alpha {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:@{@"alpha": @(alpha)}];
}
#endif
@end

@implementation MPSNNGramMatrixCalculationNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(float, alpha, floatValue, 1)

- (id<MPSNNGramMatrixCallback>)propertyCallBack {
    return self.mpsSettings[@"propertyCallBack"];
}

- (void)setPropertyCallBack:(id<MPSNNGramMatrixCallback>)value {
    if (value) self.mpsSettings[@"propertyCallBack"] = value;
    else [self.mpsSettings removeObjectForKey:@"propertyCallBack"];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:nil];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode alpha:(float)alpha {
    return [[[self alloc] initWithSource:sourceNode alpha:alpha] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode alpha:(float)alpha {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{@"alpha": @(alpha)}];
}
#endif
@end

@implementation MPSNNInitialGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source {
    return [[[self alloc] initWithSource:source] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source {
    return [self mpsInitWithImages:@[source] states:nil settings:nil];
}
#endif
@end

@implementation MPSNNLanczosScaleNode
@end

@implementation MPSNNLossGradientNode
#if __OBJC2__
- (MPSCNNLossType)lossType {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] lossType];
}

- (MPSCNNReductionType)reductionType {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] reductionType];
}

- (NSUInteger)numberOfClasses {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] numberOfClasses];
}

- (BOOL)reduceAcrossBatch {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] reduceAcrossBatch];
}

- (float)weight {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] weight];
}

- (float)labelSmoothing {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] labelSmoothing];
}

- (float)epsilon {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] epsilon];
}

- (float)delta {
    return [(MPSCNNLossDescriptor *)self.mpsSettings[@"descriptor"] delta];
}

GRAPH_NUMERIC(BOOL, isLabelsGradientFilter, boolValue)

- (id<MPSNNLossCallback>)propertyCallBack {
    return self.mpsSettings[@"propertyCallBack"];
}

- (void)setPropertyCallBack:(id<MPSNNLossCallback>)value {
    if (value) self.mpsSettings[@"propertyCallBack"] = value;
    else [self.mpsSettings removeObjectForKey:@"propertyCallBack"];
}

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage labels:(MPSNNImageNode *)labels weights:(MPSNNImageNode *)weights
    gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage labels:labels weights:weights gradientState:gradientState lossDescriptor:descriptor isLabelsGradientFilter:isLabelsGradientFilter] autorelease];
}

+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage labels:(MPSNNImageNode *)labels
    gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage labels:labels gradientState:gradientState lossDescriptor:descriptor isLabelsGradientFilter:isLabelsGradientFilter] autorelease];
}

+ (instancetype)nodeWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes
    gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter {
    return [[[self alloc] initWithSources:sourceNodes gradientState:gradientState lossDescriptor:descriptor isLabelsGradientFilter:isLabelsGradientFilter] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage labels:(MPSNNImageNode *)labels
    weights:(MPSNNImageNode * _Nullable)weights gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter {
    return [self mpsInitWithImages:weights ? @[sourceGradient, sourceImage, labels, weights] : @[sourceGradient, sourceImage, labels] states:gradientState ? @[gradientState] : nil settings:@{
        @"descriptor": CNNLossSnapshot(descriptor),
        @"isLabelsGradientFilter": @(isLabelsGradientFilter)
    }];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage labels:(MPSNNImageNode *)labels
    gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage, labels] states:gradientState ? @[gradientState] : nil settings:@{
        @"descriptor": CNNLossSnapshot(descriptor),
        @"isLabelsGradientFilter": @(isLabelsGradientFilter)
    }];
}

- (instancetype)initWithSources:(NSArray<MPSNNImageNode *> *)sourceNodes
    gradientState:(MPSNNGradientStateNode * _Nullable)gradientState
    lossDescriptor:(MPSCNNLossDescriptor *)descriptor isLabelsGradientFilter:(BOOL)isLabelsGradientFilter {
    CNNRequire(sourceNodes.count == 3 || sourceNodes.count == 4, @"Wrong number of loss node inputs");
    return [self mpsInitWithImages:sourceNodes states:gradientState ? @[gradientState] : nil settings:@{
        @"descriptor": CNNLossSnapshot(descriptor),
        @"isLabelsGradientFilter": @(isLabelsGradientFilter)
    }];
}
#endif
@end

@implementation MPSNNMultiplicationGradientNode
@end

@implementation MPSNNMultiplicationNode
@end

@implementation MPSNNPadGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:nil];
}
#endif
@end

@implementation MPSNNPadNode
#if __OBJC2__
GRAPH_NUMERIC(float, fillValue, floatValue)

GRAPH_NUMERIC_SETTER(float, fillValue, setFillValue)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)source paddingSizeBefore:(MPSImageCoordinate)paddingSizeBefore
    paddingSizeAfter:(MPSImageCoordinate)paddingSizeAfter edgeMode:(MPSImageEdgeMode)edgeMode {
    return [[[self alloc] initWithSource:source paddingSizeBefore:paddingSizeBefore paddingSizeAfter:paddingSizeAfter edgeMode:edgeMode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source paddingSizeBefore:(MPSImageCoordinate)paddingSizeBefore
    paddingSizeAfter:(MPSImageCoordinate)paddingSizeAfter edgeMode:(MPSImageEdgeMode)edgeMode {
    return [self mpsInitWithImages:@[source] states:nil settings:@{
        @"paddingSizeBefore": [NSValue valueWithBytes:&paddingSizeBefore objCType:@encode(MPSImageCoordinate)],
        @"paddingSizeAfter": [NSValue valueWithBytes:&paddingSizeAfter objCType:@encode(MPSImageCoordinate)],
        @"edgeMode": @(edgeMode)
    }];
}
#endif
@end

@implementation MPSNNReductionColumnMaxNode
@end

@implementation MPSNNReductionColumnMeanNode
@end

@implementation MPSNNReductionColumnMinNode
@end

@implementation MPSNNReductionColumnSumNode
@end

@implementation MPSNNReductionFeatureChannelsArgumentMaxNode
@end

@implementation MPSNNReductionFeatureChannelsArgumentMinNode
@end

@implementation MPSNNReductionFeatureChannelsMaxNode
@end

@implementation MPSNNReductionFeatureChannelsMeanNode
@end

@implementation MPSNNReductionFeatureChannelsMinNode
@end

@implementation MPSNNReductionFeatureChannelsSumNode
#if __OBJC2__
GRAPH_NUMERIC_DEFAULT(float, weight, floatValue, 1)

GRAPH_NUMERIC_SETTER(float, weight, setWeight)
#endif
@end

@implementation MPSNNReductionRowMaxNode
@end

@implementation MPSNNReductionRowMeanNode
@end

@implementation MPSNNReductionRowMinNode
@end

@implementation MPSNNReductionRowSumNode
@end

@implementation MPSNNReductionSpatialMeanGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:nil];
}
#endif
@end

@implementation MPSNNReductionSpatialMeanNode
@end

@implementation MPSNNReshapeGradientNode
#if __OBJC2__
+ (instancetype)nodeWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [[[self alloc] initWithSourceGradient:sourceGradient sourceImage:sourceImage gradientState:gradientState] autorelease];
}

- (instancetype)initWithSourceGradient:(MPSNNImageNode *)sourceGradient
    sourceImage:(MPSNNImageNode *)sourceImage gradientState:(MPSNNGradientStateNode *)gradientState {
    return [self mpsInitWithImages:@[sourceGradient, sourceImage] states:@[gradientState] settings:nil];
}
#endif
@end

@implementation MPSNNReshapeNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)source resultWidth:(NSUInteger)resultWidth
    resultHeight:(NSUInteger)resultHeight resultFeatureChannels:(NSUInteger)resultFeatureChannels {
    return [[[self alloc] initWithSource:source resultWidth:resultWidth resultHeight:resultHeight resultFeatureChannels:resultFeatureChannels] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)source resultWidth:(NSUInteger)resultWidth
    resultHeight:(NSUInteger)resultHeight resultFeatureChannels:(NSUInteger)resultFeatureChannels {
    return [self mpsInitWithImages:@[source] states:nil settings:@{
        @"resultWidth": @(resultWidth),
        @"resultHeight": @(resultHeight),
        @"resultFeatureChannels": @(resultFeatureChannels)
    }];
}
#endif
@end

@implementation MPSNNScaleNode
#if __OBJC2__
+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode outputSize:(MTLSize)size {
    return [[[self alloc] initWithSource:sourceNode outputSize:size] autorelease];
}

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode
    transformProvider:(id<MPSImageTransformProvider> _Nullable)transformProvider outputSize:(MTLSize)size {
    return [[[self alloc] initWithSource:sourceNode transformProvider:transformProvider outputSize:size] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode outputSize:(MTLSize)size {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{
        @"outputSize": [NSValue valueWithBytes:&size objCType:@encode(MTLSize)]
    }];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode
    transformProvider:(id<MPSImageTransformProvider> _Nullable)transformProvider outputSize:(MTLSize)size {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:@{
        @"transformProvider": (transformProvider ?: (id)[NSNull null]),
        @"outputSize": [NSValue valueWithBytes:&size objCType:@encode(MTLSize)]
    }];
}
#endif
@end

@implementation MPSNNSubtractionGradientNode
@end

@implementation MPSNNSubtractionNode
@end

@implementation MPSNNUnaryReductionNode
#if __OBJC2__
- (MTLRegion)clipRectSource {
    NSValue *stored = self.mpsSettings[@"clipRectSource"];
    MTLRegion value = MPSRectNoClip;
    [stored getValue:&value];
    return value;
}

GRAPH_STRUCT_SETTER(MTLRegion, clipRectSource, setClipRectSource)

+ (instancetype)nodeWithSource:(MPSNNImageNode *)sourceNode {
    return [[[self alloc] initWithSource:sourceNode] autorelease];
}

- (instancetype)initWithSource:(MPSNNImageNode *)sourceNode {
    return [self mpsInitWithImages:@[sourceNode] states:nil settings:nil];
}
#endif
@end
