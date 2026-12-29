// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <objc/runtime.h>
#import <stdio.h>

static int failures;

static void verifyClass(NSString *name, NSString *parent, NSArray<NSString *> *members) {
    Class cls = NSClassFromString(name);
    if (!cls || class_getSuperclass(cls) != NSClassFromString(parent)) {
        fprintf(stderr, "Missing class or wrong superclass: %s\n", name.UTF8String);
        ++failures;
    }
#if __OBJC2__  // macOS has no 32-bit MetalPerformanceShaders, so only the classes exist there
    for (NSString *member in members) {
        SEL selector = NSSelectorFromString([member substringFromIndex:1]);
        BOOL present = [member characterAtIndex:0] == '+' ? [cls respondsToSelector:selector] :
            [cls instancesRespondToSelector:selector];
        if (!present) {
            fprintf(stderr, "Missing selector: %s %s\n", name.UTF8String, member.UTF8String);
            ++failures;
        }
    }
#endif
}

int main(void) {
    @autoreleasepool {
        verifyClass(@"MPSCNNLoss", @"MPSCNNKernel", @[
            @"-lossType",
            @"-reductionType",
            @"-weight",
            @"-labelSmoothing",
            @"-numberOfClasses",
            @"-epsilon",
            @"-delta",
            @"-reduceAcrossBatch",
            @"-initWithDevice:lossDescriptor:",
            @"-initWithCoder:device:",
            @"-encodeToCommandBuffer:sourceImage:labels:destinationImage:",
            @"-encodeToCommandBuffer:sourceImage:labels:",
            @"-encodeBatchToCommandBuffer:sourceImages:labels:destinationImages:",
            @"-encodeBatchToCommandBuffer:sourceImages:labels:",
        ]);
        verifyClass(@"MPSCNNLossDataDescriptor", @"NSObject", @[
            @"-layout",
            @"-size",
            @"-bytesPerRow",
            @"-setBytesPerRow:",
            @"-bytesPerImage",
            @"-setBytesPerImage:",
            @"+cnnLossDataDescriptorWithData:layout:size:",
        ]);
        verifyClass(@"MPSCNNLossDescriptor", @"NSObject", @[
            @"-lossType",
            @"-setLossType:",
            @"-reductionType",
            @"-setReductionType:",
            @"-reduceAcrossBatch",
            @"-setReduceAcrossBatch:",
            @"-weight",
            @"-setWeight:",
            @"-labelSmoothing",
            @"-setLabelSmoothing:",
            @"-numberOfClasses",
            @"-setNumberOfClasses:",
            @"-epsilon",
            @"-setEpsilon:",
            @"-delta",
            @"-setDelta:",
            @"+cnnLossDescriptorWithType:reductionType:",
        ]);
        verifyClass(@"MPSCNNLossLabels", @"MPSState", @[
            @"-initWithDevice:labelsDescriptor:",
            @"-initWithDevice:lossImageSize:labelsDescriptor:weightsDescriptor:",
            @"-initWithDevice:lossImageSize:labelsImage:weightsImage:",
            @"-lossImage",
            @"-labelsImage",
            @"-weightsImage",
        ]);
        verifyClass(@"MPSCNNYOLOLoss", @"MPSCNNKernel", @[
            @"-lossXY",
            @"-lossWH",
            @"-lossConfidence",
            @"-lossClasses",
            @"-scaleXY",
            @"-scaleWH",
            @"-scaleNoObject",
            @"-scaleObject",
            @"-scaleClass",
            @"-minIOUForObjectPresence",
            @"-maxIOUForObjectAbsence",
            @"-reductionType",
            @"-numberOfAnchorBoxes",
            @"-anchorBoxes",
            @"-reduceAcrossBatch",
            @"-initWithDevice:lossDescriptor:",
            @"-initWithCoder:device:",
            @"-encodeToCommandBuffer:sourceImage:labels:destinationImage:",
            @"-encodeToCommandBuffer:sourceImage:labels:",
            @"-encodeBatchToCommandBuffer:sourceImages:labels:destinationImages:",
            @"-encodeBatchToCommandBuffer:sourceImages:labels:",
        ]);
        verifyClass(@"MPSCNNYOLOLossDescriptor", @"NSObject", @[
            @"-XYLossDescriptor",
            @"-setXYLossDescriptor:",
            @"-WHLossDescriptor",
            @"-setWHLossDescriptor:",
            @"-confidenceLossDescriptor",
            @"-setConfidenceLossDescriptor:",
            @"-classesLossDescriptor",
            @"-setClassesLossDescriptor:",
            @"-reductionType",
            @"-setReductionType:",
            @"-reduceAcrossBatch",
            @"-setReduceAcrossBatch:",
            @"-rescore",
            @"-setRescore:",
            @"-scaleXY",
            @"-setScaleXY:",
            @"-scaleWH",
            @"-setScaleWH:",
            @"-scaleNoObject",
            @"-setScaleNoObject:",
            @"-scaleObject",
            @"-setScaleObject:",
            @"-scaleClass",
            @"-setScaleClass:",
            @"-minIOUForObjectPresence",
            @"-setMinIOUForObjectPresence:",
            @"-maxIOUForObjectAbsence",
            @"-setMaxIOUForObjectAbsence:",
            @"-numberOfAnchorBoxes",
            @"-setNumberOfAnchorBoxes:",
            @"-anchorBoxes",
            @"-setAnchorBoxes:",
            @"+cnnLossDescriptorWithXYLossType:WHLossType:confidenceLossType:classesLossType:reductionType:anchorBoxes:numberOfAnchorBoxes:",
        ]);
        verifyClass(@"MPSNNForwardLoss", @"MPSCNNKernel", @[
            @"-lossType",
            @"-reductionType",
            @"-reduceAcrossBatch",
            @"-numberOfClasses",
            @"-weight",
            @"-setWeight:",
            @"-labelSmoothing",
            @"-setLabelSmoothing:",
            @"-epsilon",
            @"-setEpsilon:",
            @"-delta",
            @"-setDelta:",
            @"-initWithDevice:lossDescriptor:",
            @"-initWithCoder:device:",
            @"-encodeBatchToCommandBuffer:sourceImages:labels:weights:destinationStates:destinationImages:",
            @"-encodeBatchToCommandBuffer:sourceImages:labels:weights:destinationStates:destinationStateIsTemporary:",
        ]);
        verifyClass(@"MPSNNInitialGradient", @"MPSCNNKernel", @[
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSNNLossGradient", @"MPSCNNBinaryKernel", @[
            @"-lossType",
            @"-reductionType",
            @"-reduceAcrossBatch",
            @"-numberOfClasses",
            @"-weight",
            @"-setWeight:",
            @"-labelSmoothing",
            @"-setLabelSmoothing:",
            @"-epsilon",
            @"-setEpsilon:",
            @"-delta",
            @"-setDelta:",
            @"-computeLabelGradients",
            @"-setComputeLabelGradients:",
            @"-initWithDevice:lossDescriptor:",
            @"-initWithCoder:device:",
            @"-encodeBatchToCommandBuffer:sourceGradients:sourceImages:labels:weights:sourceStates:",
            @"-encodeBatchToCommandBuffer:sourceGradients:sourceImages:labels:weights:sourceStates:destinationGradients:",
        ]);
        verifyClass(@"MPSNNBinaryGradientState", @"MPSState", @[
        ]);
        verifyClass(@"MPSNNGradientState", @"MPSState", @[
        ]);
        verifyClass(@"MPSNNMultiaryGradientState", @"MPSState", @[
        ]);
        verifyClass(@"MPSNNGraph", @"MPSKernel", @[
            @"-initWithDevice:resultImage:resultImageIsNeeded:",
            @"+graphWithDevice:resultImage:resultImageIsNeeded:",
            @"-initWithDevice:resultImages:resultsAreNeeded:",
            @"+graphWithDevice:resultImages:resultsAreNeeded:",
            @"-initWithDevice:resultImage:",
            @"+graphWithDevice:resultImage:",
            @"-initWithCoder:device:",
            @"-sourceImageHandles",
            @"-sourceStateHandles",
            @"-intermediateImageHandles",
            @"-resultStateHandles",
            @"-resultHandle",
            @"-outputStateIsTemporary",
            @"-setOutputStateIsTemporary:",
            @"-destinationImageAllocator",
            @"-setDestinationImageAllocator:",
            @"-format",
            @"-setFormat:",
            @"-resultImageIsNeeded",
            @"-reloadFromDataSources",
            @"-encodeToCommandBuffer:sourceImages:sourceStates:intermediateImages:destinationStates:",
            @"-encodeBatchToCommandBuffer:sourceImages:sourceStates:intermediateImages:destinationStates:",
            @"-encodeToCommandBuffer:sourceImages:",
            @"-encodeBatchToCommandBuffer:sourceImages:sourceStates:",
            @"-executeAsyncWithSourceImages:completionHandler:",
            @"-readCountForSourceImageAtIndex:",
            @"-readCountForSourceStateAtIndex:",
        ]);
        verifyClass(@"MPSCNNBatchNormalizationGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:",
            @"-initWithSourceGradient:sourceImage:gradientState:",
        ]);
        verifyClass(@"MPSCNNBatchNormalizationNode", @"MPSNNFilterNode", @[
            @"-flags",
            @"-setFlags:",
            @"-trainingStyle",
            @"-setTrainingStyle:",
            @"+nodeWithSource:dataSource:",
            @"-initWithSource:dataSource:",
        ]);
        verifyClass(@"MPSCNNBinaryConvolutionNode", @"MPSCNNConvolutionNode", @[
            @"+nodeWithSource:weights:scaleValue:type:flags:",
            @"-initWithSource:weights:scaleValue:type:flags:",
            @"+nodeWithSource:weights:outputBiasTerms:outputScaleTerms:inputBiasTerms:inputScaleTerms:type:flags:",
            @"-initWithSource:weights:outputBiasTerms:outputScaleTerms:inputBiasTerms:inputScaleTerms:type:flags:",
        ]);
        verifyClass(@"MPSCNNBinaryFullyConnectedNode", @"MPSCNNBinaryConvolutionNode", @[
            @"+nodeWithSource:weights:scaleValue:type:flags:",
            @"-initWithSource:weights:scaleValue:type:flags:",
            @"+nodeWithSource:weights:outputBiasTerms:outputScaleTerms:inputBiasTerms:inputScaleTerms:type:flags:",
            @"-initWithSource:weights:outputBiasTerms:outputScaleTerms:inputBiasTerms:inputScaleTerms:type:flags:",
        ]);
        verifyClass(@"MPSCNNConvolutionGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:convolutionGradientState:weights:",
            @"-initWithSourceGradient:sourceImage:convolutionGradientState:weights:",
        ]);
        verifyClass(@"MPSCNNConvolutionGradientStateNode", @"MPSNNGradientStateNode", @[
        ]);
        verifyClass(@"MPSCNNConvolutionNode", @"MPSNNFilterNode", @[
            @"-trainingStyle",
            @"-setTrainingStyle:",
            @"-accumulatorPrecision",
            @"-setAccumulatorPrecision:",
            @"+nodeWithSource:weights:",
            @"-initWithSource:weights:",
            @"-convolutionGradientState",
        ]);
        verifyClass(@"MPSCNNConvolutionTransposeGradientNode", @"MPSCNNConvolutionGradientNode", @[
            @"+nodeWithSourceGradient:sourceImage:convolutionTransposeGradientState:weights:",
            @"-initWithSourceGradient:sourceImage:convolutionTransposeGradientState:weights:",
        ]);
        verifyClass(@"MPSCNNConvolutionTransposeGradientStateNode", @"MPSCNNConvolutionGradientStateNode", @[
        ]);
        verifyClass(@"MPSCNNConvolutionTransposeNode", @"MPSCNNConvolutionNode", @[
            @"+nodeWithSource:convolutionGradientState:weights:",
            @"-initWithSource:convolutionGradientState:weights:",
        ]);
        verifyClass(@"MPSCNNCrossChannelNormalizationGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:kernelSize:",
            @"-initWithSourceGradient:sourceImage:gradientState:kernelSize:",
            @"-kernelSize",
        ]);
        verifyClass(@"MPSCNNCrossChannelNormalizationNode", @"MPSCNNNormalizationNode", @[
            @"-kernelSizeInFeatureChannels",
            @"-setKernelSizeInFeatureChannels:",
            @"+nodeWithSource:kernelSize:",
            @"-initWithSource:kernelSize:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNDilatedPoolingMaxGradientNode", @"MPSCNNPoolingGradientNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:dilationRateX:dilationRateY:",
            @"-initWithSourceGradient:sourceImage:gradientState:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:dilationRateX:dilationRateY:",
            @"-dilationRateX",
            @"-dilationRateY",
        ]);
        verifyClass(@"MPSCNNDilatedPoolingMaxNode", @"MPSNNFilterNode", @[
            @"-dilationRateX",
            @"-dilationRateY",
            @"+nodeWithSource:filterSize:",
            @"+nodeWithSource:filterSize:stride:dilationRate:",
            @"-initWithSource:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:dilationRateX:dilationRateY:",
            @"-initWithSource:filterSize:stride:dilationRate:",
            @"-initWithSource:filterSize:",
        ]);
        verifyClass(@"MPSCNNDropoutGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:keepProbability:seed:maskStrideInPixels:",
            @"-initWithSourceGradient:sourceImage:gradientState:keepProbability:seed:maskStrideInPixels:",
            @"-keepProbability",
            @"-seed",
            @"-maskStrideInPixels",
        ]);
        verifyClass(@"MPSCNNDropoutNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:",
            @"-initWithSource:",
            @"+nodeWithSource:keepProbability:",
            @"-initWithSource:keepProbability:",
            @"+nodeWithSource:keepProbability:seed:maskStrideInPixels:",
            @"-initWithSource:keepProbability:seed:maskStrideInPixels:",
            @"-keepProbability",
            @"-seed",
            @"-maskStrideInPixels",
        ]);
        verifyClass(@"MPSCNNFullyConnectedGradientNode", @"MPSCNNConvolutionGradientNode", @[
            @"+nodeWithSourceGradient:sourceImage:convolutionGradientState:weights:",
            @"-initWithSourceGradient:sourceImage:convolutionGradientState:weights:",
        ]);
        verifyClass(@"MPSCNNFullyConnectedNode", @"MPSCNNConvolutionNode", @[
            @"+nodeWithSource:weights:",
            @"-initWithSource:weights:",
        ]);
        verifyClass(@"MPSCNNGroupNormalizationGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:",
            @"-initWithSourceGradient:sourceImage:gradientState:",
        ]);
        verifyClass(@"MPSCNNGroupNormalizationNode", @"MPSNNFilterNode", @[
            @"-trainingStyle",
            @"-setTrainingStyle:",
            @"+nodeWithSource:dataSource:",
            @"-initWithSource:dataSource:",
        ]);
        verifyClass(@"MPSCNNInstanceNormalizationGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:",
            @"-initWithSourceGradient:sourceImage:gradientState:",
        ]);
        verifyClass(@"MPSCNNInstanceNormalizationNode", @"MPSNNFilterNode", @[
            @"-trainingStyle",
            @"-setTrainingStyle:",
            @"+nodeWithSource:dataSource:",
            @"-initWithSource:dataSource:",
        ]);
        verifyClass(@"MPSCNNLocalContrastNormalizationGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:kernelWidth:kernelHeight:",
            @"-initWithSourceGradient:sourceImage:gradientState:kernelWidth:kernelHeight:",
            @"-alpha",
            @"-setAlpha:",
            @"-beta",
            @"-setBeta:",
            @"-delta",
            @"-setDelta:",
            @"-p0",
            @"-setP0:",
            @"-pm",
            @"-setPm:",
            @"-ps",
            @"-setPs:",
            @"-kernelWidth",
            @"-kernelHeight",
        ]);
        verifyClass(@"MPSCNNLocalContrastNormalizationNode", @"MPSCNNNormalizationNode", @[
            @"-pm",
            @"-setPm:",
            @"-ps",
            @"-setPs:",
            @"-p0",
            @"-setP0:",
            @"-kernelWidth",
            @"-setKernelWidth:",
            @"-kernelHeight",
            @"-setKernelHeight:",
            @"+nodeWithSource:kernelSize:",
            @"-initWithSource:kernelSize:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNLogSoftMaxGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:",
            @"-initWithSourceGradient:sourceImage:gradientState:",
        ]);
        verifyClass(@"MPSCNNLogSoftMaxNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNLossNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:lossDescriptor:",
            @"-initWithSource:lossDescriptor:",
            @"-inputLabels",
        ]);
        verifyClass(@"MPSCNNNeuronAbsoluteNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronELUNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:a:",
            @"+nodeWithSource:",
            @"-initWithSource:",
            @"-initWithSource:a:",
        ]);
        verifyClass(@"MPSCNNNeuronExponentialNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:a:b:c:",
            @"-initWithSource:a:b:c:",
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronGeLUNode", @"MPSCNNNeuronNode", @[
            @"-initWithSource:",
            @"+nodeWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:descriptor:",
            @"-initWithSourceGradient:sourceImage:gradientState:descriptor:",
            @"-descriptor",
        ]);
        verifyClass(@"MPSCNNNeuronHardSigmoidNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:a:b:",
            @"-initWithSource:a:b:",
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronLinearNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:a:b:",
            @"-initWithSource:a:b:",
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronLogarithmNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:a:b:c:",
            @"-initWithSource:a:b:c:",
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:descriptor:",
            @"-a",
            @"-b",
            @"-c",
        ]);
        verifyClass(@"MPSCNNNeuronPReLUNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:aData:",
            @"-initWithSource:aData:",
        ]);
        verifyClass(@"MPSCNNNeuronPowerNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:a:b:c:",
            @"-initWithSource:a:b:c:",
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronReLUNNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:a:b:",
            @"-initWithSource:a:b:",
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronReLUNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:a:",
            @"+nodeWithSource:",
            @"-initWithSource:",
            @"-initWithSource:a:",
        ]);
        verifyClass(@"MPSCNNNeuronSigmoidNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronSoftPlusNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:a:b:",
            @"-initWithSource:a:b:",
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronSoftSignNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNeuronTanHNode", @"MPSCNNNeuronNode", @[
            @"+nodeWithSource:a:b:",
            @"-initWithSource:a:b:",
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNNormalizationNode", @"MPSNNFilterNode", @[
            @"-alpha",
            @"-setAlpha:",
            @"-beta",
            @"-setBeta:",
            @"-delta",
            @"-setDelta:",
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNPoolingAverageGradientNode", @"MPSCNNPoolingGradientNode", @[
        ]);
        verifyClass(@"MPSCNNPoolingAverageNode", @"MPSCNNPoolingNode", @[
        ]);
        verifyClass(@"MPSCNNPoolingGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:paddingPolicy:",
            @"-initWithSourceGradient:sourceImage:gradientState:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:paddingPolicy:",
            @"-kernelWidth",
            @"-kernelHeight",
            @"-strideInPixelsX",
            @"-strideInPixelsY",
        ]);
        verifyClass(@"MPSCNNPoolingL2NormGradientNode", @"MPSCNNPoolingGradientNode", @[
        ]);
        verifyClass(@"MPSCNNPoolingL2NormNode", @"MPSCNNPoolingNode", @[
        ]);
        verifyClass(@"MPSCNNPoolingMaxGradientNode", @"MPSCNNPoolingGradientNode", @[
        ]);
        verifyClass(@"MPSCNNPoolingMaxNode", @"MPSCNNPoolingNode", @[
        ]);
        verifyClass(@"MPSCNNPoolingNode", @"MPSNNFilterNode", @[
            @"-kernelWidth",
            @"-kernelHeight",
            @"-strideInPixelsX",
            @"-strideInPixelsY",
            @"+nodeWithSource:filterSize:",
            @"+nodeWithSource:filterSize:stride:",
            @"-initWithSource:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:",
            @"-initWithSource:filterSize:stride:",
            @"-initWithSource:filterSize:",
        ]);
        verifyClass(@"MPSCNNSoftMaxGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:",
            @"-initWithSourceGradient:sourceImage:gradientState:",
        ]);
        verifyClass(@"MPSCNNSoftMaxNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNSpatialNormalizationGradientNode", @"MPSNNGradientFilterNode", @[
            @"-kernelWidth",
            @"-setKernelWidth:",
            @"-kernelHeight",
            @"-setKernelHeight:",
            @"+nodeWithSourceGradient:sourceImage:gradientState:kernelSize:",
            @"-initWithSourceGradient:sourceImage:gradientState:kernelSize:",
            @"-alpha",
            @"-setAlpha:",
            @"-beta",
            @"-setBeta:",
            @"-delta",
            @"-setDelta:",
        ]);
        verifyClass(@"MPSCNNSpatialNormalizationNode", @"MPSCNNNormalizationNode", @[
            @"-kernelWidth",
            @"-setKernelWidth:",
            @"-kernelHeight",
            @"-setKernelHeight:",
            @"+nodeWithSource:kernelSize:",
            @"-initWithSource:kernelSize:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSCNNUpsamplingBilinearGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:scaleFactorX:scaleFactorY:",
            @"-initWithSourceGradient:sourceImage:gradientState:scaleFactorX:scaleFactorY:",
            @"-scaleFactorX",
            @"-scaleFactorY",
        ]);
        verifyClass(@"MPSCNNUpsamplingBilinearNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:integerScaleFactorX:integerScaleFactorY:",
            @"+nodeWithSource:integerScaleFactorX:integerScaleFactorY:alignCorners:",
            @"-initWithSource:integerScaleFactorX:integerScaleFactorY:",
            @"-initWithSource:integerScaleFactorX:integerScaleFactorY:alignCorners:",
            @"-scaleFactorX",
            @"-scaleFactorY",
            @"-alignCorners",
        ]);
        verifyClass(@"MPSCNNUpsamplingNearestGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:scaleFactorX:scaleFactorY:",
            @"-initWithSourceGradient:sourceImage:gradientState:scaleFactorX:scaleFactorY:",
            @"-scaleFactorX",
            @"-scaleFactorY",
        ]);
        verifyClass(@"MPSCNNUpsamplingNearestNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:integerScaleFactorX:integerScaleFactorY:",
            @"-initWithSource:integerScaleFactorX:integerScaleFactorY:",
            @"-scaleFactorX",
            @"-scaleFactorY",
        ]);
        verifyClass(@"MPSCNNYOLOLossNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:lossDescriptor:",
            @"-initWithSource:lossDescriptor:",
            @"-inputLabels",
        ]);
        {
        Protocol *protocol = NSProtocolFromString(@"MPSHandle");
        if (!protocol) return 1;
        if (!protocol_getMethodDescription(protocol, @selector(label), YES, YES).name) ++failures;
        }
        {
        Protocol *protocol = NSProtocolFromString(@"MPSImageTransformProvider");
        if (!protocol) return 1;
        if (!protocol_getMethodDescription(protocol, @selector(transformForSourceImage:handle:), YES, YES).name) ++failures;
        }
        verifyClass(@"MPSNNAdditionGradientNode", @"MPSNNArithmeticGradientNode", @[
        ]);
        verifyClass(@"MPSNNAdditionNode", @"MPSNNBinaryArithmeticNode", @[
        ]);
        verifyClass(@"MPSNNArithmeticGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:isSecondarySourceFilter:",
            @"-initWithSourceGradient:sourceImage:gradientState:isSecondarySourceFilter:",
            @"-initWithGradientImages:forwardFilter:isSecondarySourceFilter:",
            @"-primaryScale",
            @"-setPrimaryScale:",
            @"-secondaryScale",
            @"-setSecondaryScale:",
            @"-bias",
            @"-setBias:",
            @"-secondaryStrideInPixelsX",
            @"-setSecondaryStrideInPixelsX:",
            @"-secondaryStrideInPixelsY",
            @"-setSecondaryStrideInPixelsY:",
            @"-secondaryStrideInFeatureChannels",
            @"-setSecondaryStrideInFeatureChannels:",
            @"-minimumValue",
            @"-setMinimumValue:",
            @"-maximumValue",
            @"-setMaximumValue:",
            @"-isSecondarySourceFilter",
        ]);
        verifyClass(@"MPSNNArithmeticGradientStateNode", @"MPSNNBinaryGradientStateNode", @[
        ]);
        verifyClass(@"MPSNNBilinearScaleNode", @"MPSNNScaleNode", @[
        ]);
        verifyClass(@"MPSNNBinaryArithmeticNode", @"MPSNNFilterNode", @[
            @"+nodeWithSources:",
            @"+nodeWithLeftSource:rightSource:",
            @"-initWithSources:",
            @"-initWithLeftSource:rightSource:",
            @"-gradientClass",
            @"-gradientFiltersWithSources:",
            @"-primaryScale",
            @"-setPrimaryScale:",
            @"-secondaryScale",
            @"-setSecondaryScale:",
            @"-bias",
            @"-setBias:",
            @"-primaryStrideInPixelsX",
            @"-setPrimaryStrideInPixelsX:",
            @"-primaryStrideInPixelsY",
            @"-setPrimaryStrideInPixelsY:",
            @"-primaryStrideInFeatureChannels",
            @"-setPrimaryStrideInFeatureChannels:",
            @"-secondaryStrideInPixelsX",
            @"-setSecondaryStrideInPixelsX:",
            @"-secondaryStrideInPixelsY",
            @"-setSecondaryStrideInPixelsY:",
            @"-secondaryStrideInFeatureChannels",
            @"-setSecondaryStrideInFeatureChannels:",
            @"-minimumValue",
            @"-setMinimumValue:",
            @"-maximumValue",
            @"-setMaximumValue:",
        ]);
        verifyClass(@"MPSNNBinaryGradientStateNode", @"MPSNNStateNode", @[
        ]);
        verifyClass(@"MPSNNComparisonNode", @"MPSNNBinaryArithmeticNode", @[
            @"-comparisonType",
            @"-setComparisonType:",
        ]);
        verifyClass(@"MPSNNConcatenationGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:",
            @"-initWithSourceGradient:sourceImage:gradientState:",
        ]);
        verifyClass(@"MPSNNConcatenationNode", @"MPSNNFilterNode", @[
            @"+nodeWithSources:",
            @"-initWithSources:",
        ]);
        verifyClass(@"MPSNNDivisionNode", @"MPSNNBinaryArithmeticNode", @[
        ]);
        verifyClass(@"MPSNNFilterNode", @"NSObject", @[
            @"-resultImage",
            @"-resultState",
            @"-resultStates",
            @"-paddingPolicy",
            @"-setPaddingPolicy:",
            @"-label",
            @"-setLabel:",
            @"-gradientFilterWithSource:",
            @"-gradientFilterWithSources:",
            @"-gradientFiltersWithSources:",
            @"-gradientFiltersWithSource:",
            @"-trainingGraphWithSourceGradient:nodeHandler:",
        ]);
        verifyClass(@"MPSNNForwardLossNode", @"MPSNNFilterNode", @[
            @"-lossType",
            @"-reductionType",
            @"-numberOfClasses",
            @"-reduceAcrossBatch",
            @"-weight",
            @"-labelSmoothing",
            @"-epsilon",
            @"-delta",
            @"-propertyCallBack",
            @"-setPropertyCallBack:",
            @"+nodeWithSource:labels:weights:lossDescriptor:",
            @"+nodeWithSource:labels:lossDescriptor:",
            @"+nodeWithSources:lossDescriptor:",
            @"-initWithSource:labels:weights:lossDescriptor:",
            @"-initWithSource:labels:lossDescriptor:",
            @"-initWithSources:lossDescriptor:",
            @"-gradientFilterWithSources:",
            @"-gradientFiltersWithSources:",
            @"-gradientFilterWithSource:",
            @"-gradientFiltersWithSource:",
        ]);
        verifyClass(@"MPSNNGradientFilterNode", @"MPSNNFilterNode", @[
        ]);
        verifyClass(@"MPSNNGradientStateNode", @"MPSNNStateNode", @[
        ]);
        verifyClass(@"MPSNNGramMatrixCalculationGradientNode", @"MPSNNGradientFilterNode", @[
            @"-alpha",
            @"+nodeWithSourceGradient:sourceImage:gradientState:",
            @"-initWithSourceGradient:sourceImage:gradientState:",
            @"+nodeWithSourceGradient:sourceImage:gradientState:alpha:",
            @"-initWithSourceGradient:sourceImage:gradientState:alpha:",
        ]);
        verifyClass(@"MPSNNGramMatrixCalculationNode", @"MPSNNFilterNode", @[
            @"-alpha",
            @"-propertyCallBack",
            @"-setPropertyCallBack:",
            @"+nodeWithSource:",
            @"-initWithSource:",
            @"+nodeWithSource:alpha:",
            @"-initWithSource:alpha:",
        ]);
        {
        Protocol *protocol = NSProtocolFromString(@"MPSNNGramMatrixCallback");
        if (!protocol) return 1;
        if (!protocol_getMethodDescription(protocol, @selector(alphaForSourceImage:destinationImage:), YES, YES).name) ++failures;
        }
        verifyClass(@"MPSNNImageNode", @"NSObject", @[
            @"-initWithHandle:",
            @"+nodeWithHandle:",
            @"+exportedNodeWithHandle:",
            @"-handle",
            @"-setHandle:",
            @"-format",
            @"-setFormat:",
            @"-imageAllocator",
            @"-setImageAllocator:",
            @"-exportFromGraph",
            @"-setExportFromGraph:",
            @"-synchronizeResource",
            @"-setSynchronizeResource:",
            @"-stopGradient",
            @"-setStopGradient:",
        ]);
        verifyClass(@"MPSNNInitialGradientNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSNNLabelsNode", @"MPSNNStateNode", @[
        ]);
        verifyClass(@"MPSNNLanczosScaleNode", @"MPSNNScaleNode", @[
        ]);
        {
        Protocol *protocol = NSProtocolFromString(@"MPSNNLossCallback");
        if (!protocol) return 1;
        if (!protocol_getMethodDescription(protocol, @selector(scalarWeightForSourceImage:destinationImage:), YES, YES).name) ++failures;
        }
        verifyClass(@"MPSNNLossGradientNode", @"MPSNNGradientFilterNode", @[
            @"-lossType",
            @"-reductionType",
            @"-numberOfClasses",
            @"-reduceAcrossBatch",
            @"-weight",
            @"-labelSmoothing",
            @"-epsilon",
            @"-delta",
            @"-isLabelsGradientFilter",
            @"-propertyCallBack",
            @"-setPropertyCallBack:",
            @"+nodeWithSourceGradient:sourceImage:labels:weights:gradientState:lossDescriptor:isLabelsGradientFilter:",
            @"+nodeWithSourceGradient:sourceImage:labels:gradientState:lossDescriptor:isLabelsGradientFilter:",
            @"+nodeWithSources:gradientState:lossDescriptor:isLabelsGradientFilter:",
            @"-initWithSourceGradient:sourceImage:labels:weights:gradientState:lossDescriptor:isLabelsGradientFilter:",
            @"-initWithSourceGradient:sourceImage:labels:gradientState:lossDescriptor:isLabelsGradientFilter:",
            @"-initWithSources:gradientState:lossDescriptor:isLabelsGradientFilter:",
        ]);
        verifyClass(@"MPSNNMultiaryGradientStateNode", @"MPSNNStateNode", @[
        ]);
        verifyClass(@"MPSNNMultiplicationGradientNode", @"MPSNNArithmeticGradientNode", @[
        ]);
        verifyClass(@"MPSNNMultiplicationNode", @"MPSNNBinaryArithmeticNode", @[
        ]);
        verifyClass(@"MPSNNPadGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:",
            @"-initWithSourceGradient:sourceImage:gradientState:",
        ]);
        verifyClass(@"MPSNNPadNode", @"MPSNNFilterNode", @[
            @"-fillValue",
            @"-setFillValue:",
            @"+nodeWithSource:paddingSizeBefore:paddingSizeAfter:edgeMode:",
            @"-initWithSource:paddingSizeBefore:paddingSizeAfter:edgeMode:",
        ]);
        verifyClass(@"MPSNNReductionColumnMaxNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionColumnMeanNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionColumnMinNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionColumnSumNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionFeatureChannelsArgumentMaxNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionFeatureChannelsArgumentMinNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionFeatureChannelsMaxNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionFeatureChannelsMeanNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionFeatureChannelsMinNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionFeatureChannelsSumNode", @"MPSNNUnaryReductionNode", @[
            @"-weight",
            @"-setWeight:",
        ]);
        verifyClass(@"MPSNNReductionRowMaxNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionRowMeanNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionRowMinNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionRowSumNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReductionSpatialMeanGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:",
            @"-initWithSourceGradient:sourceImage:gradientState:",
        ]);
        verifyClass(@"MPSNNReductionSpatialMeanNode", @"MPSNNUnaryReductionNode", @[
        ]);
        verifyClass(@"MPSNNReshapeGradientNode", @"MPSNNGradientFilterNode", @[
            @"+nodeWithSourceGradient:sourceImage:gradientState:",
            @"-initWithSourceGradient:sourceImage:gradientState:",
        ]);
        verifyClass(@"MPSNNReshapeNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:resultWidth:resultHeight:resultFeatureChannels:",
            @"-initWithSource:resultWidth:resultHeight:resultFeatureChannels:",
        ]);
        verifyClass(@"MPSNNScaleNode", @"MPSNNFilterNode", @[
            @"+nodeWithSource:outputSize:",
            @"+nodeWithSource:transformProvider:outputSize:",
            @"-initWithSource:outputSize:",
            @"-initWithSource:transformProvider:outputSize:",
        ]);
        verifyClass(@"MPSNNStateNode", @"NSObject", @[
            @"-handle",
            @"-setHandle:",
            @"-exportFromGraph",
            @"-setExportFromGraph:",
            @"-synchronizeResource",
            @"-setSynchronizeResource:",
        ]);
        verifyClass(@"MPSNNSubtractionGradientNode", @"MPSNNArithmeticGradientNode", @[
        ]);
        verifyClass(@"MPSNNSubtractionNode", @"MPSNNBinaryArithmeticNode", @[
        ]);
        {
        Protocol *protocol = NSProtocolFromString(@"MPSNNTrainableNode");
        if (!protocol) return 1;
        if (!protocol_getMethodDescription(protocol, @selector(trainingStyle), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(setTrainingStyle:), YES, YES).name) ++failures;
        }
        verifyClass(@"MPSNNUnaryReductionNode", @"MPSNNFilterNode", @[
            @"-clipRectSource",
            @"-setClipRectSource:",
            @"+nodeWithSource:",
            @"-initWithSource:",
        ]);
        verifyClass(@"MPSNNOptimizer", @"MPSKernel", @[
            @"-learningRate",
            @"-gradientRescale",
            @"-applyGradientClipping",
            @"-setApplyGradientClipping:",
            @"-gradientClipMax",
            @"-gradientClipMin",
            @"-regularizationScale",
            @"-regularizationType",
            @"-setLearningRate:",
        ]);
        verifyClass(@"MPSNNOptimizerAdam", @"MPSNNOptimizer", @[
            @"-beta1",
            @"-beta2",
            @"-epsilon",
            @"-timeStep",
            @"-setTimeStep:",
            @"-initWithDevice:learningRate:",
            @"-initWithDevice:beta1:beta2:epsilon:timeStep:optimizerDescriptor:",
            @"-encodeToCommandBuffer:inputGradientVector:inputValuesVector:inputMomentumVector:inputVelocityVector:resultValuesVector:",
            @"-encodeToCommandBuffer:inputGradientMatrix:inputValuesMatrix:inputMomentumMatrix:inputVelocityMatrix:resultValuesMatrix:",
            @"-encodeToCommandBuffer:inputGradientVector:inputValuesVector:inputMomentumVector:inputVelocityVector:maximumVelocityVector:resultValuesVector:",
            @"-encodeToCommandBuffer:inputGradientMatrix:inputValuesMatrix:inputMomentumMatrix:inputVelocityMatrix:maximumVelocityMatrix:resultValuesMatrix:",
            @"-encodeToCommandBuffer:convolutionGradientState:convolutionSourceState:inputMomentumVectors:inputVelocityVectors:resultState:",
            @"-encodeToCommandBuffer:convolutionGradientState:convolutionSourceState:inputMomentumVectors:inputVelocityVectors:maximumVelocityVectors:resultState:",
            @"-encodeToCommandBuffer:batchNormalizationState:inputMomentumVectors:inputVelocityVectors:resultState:",
            @"-encodeToCommandBuffer:batchNormalizationState:inputMomentumVectors:inputVelocityVectors:maximumVelocityVectors:resultState:",
            @"-encodeToCommandBuffer:batchNormalizationGradientState:batchNormalizationSourceState:inputMomentumVectors:inputVelocityVectors:resultState:",
            @"-encodeToCommandBuffer:batchNormalizationGradientState:batchNormalizationSourceState:inputMomentumVectors:inputVelocityVectors:maximumVelocityVectors:resultState:",
        ]);
        verifyClass(@"MPSNNOptimizerDescriptor", @"NSObject", @[
            @"-learningRate",
            @"-setLearningRate:",
            @"-gradientRescale",
            @"-setGradientRescale:",
            @"-applyGradientClipping",
            @"-setApplyGradientClipping:",
            @"-gradientClipMax",
            @"-setGradientClipMax:",
            @"-gradientClipMin",
            @"-setGradientClipMin:",
            @"-regularizationScale",
            @"-setRegularizationScale:",
            @"-regularizationType",
            @"-setRegularizationType:",
            @"-initWithLearningRate:gradientRescale:regularizationType:regularizationScale:",
            @"-initWithLearningRate:gradientRescale:applyGradientClipping:gradientClipMax:gradientClipMin:regularizationType:regularizationScale:",
            @"+optimizerDescriptorWithLearningRate:gradientRescale:regularizationType:regularizationScale:",
            @"+optimizerDescriptorWithLearningRate:gradientRescale:applyGradientClipping:gradientClipMax:gradientClipMin:regularizationType:regularizationScale:",
        ]);
        verifyClass(@"MPSNNOptimizerRMSProp", @"MPSNNOptimizer", @[
            @"-decay",
            @"-epsilon",
            @"-initWithDevice:learningRate:",
            @"-initWithDevice:decay:epsilon:optimizerDescriptor:",
            @"-encodeToCommandBuffer:inputGradientVector:inputValuesVector:inputSumOfSquaresVector:resultValuesVector:",
            @"-encodeToCommandBuffer:inputGradientMatrix:inputValuesMatrix:inputSumOfSquaresMatrix:resultValuesMatrix:",
            @"-encodeToCommandBuffer:convolutionGradientState:convolutionSourceState:inputSumOfSquaresVectors:resultState:",
            @"-encodeToCommandBuffer:batchNormalizationState:inputSumOfSquaresVectors:resultState:",
            @"-encodeToCommandBuffer:batchNormalizationGradientState:batchNormalizationSourceState:inputSumOfSquaresVectors:resultState:",
        ]);
        verifyClass(@"MPSNNOptimizerStochasticGradientDescent", @"MPSNNOptimizer", @[
            @"-momentumScale",
            @"-useNesterovMomentum",
            @"-useNestrovMomentum",
            @"-initWithDevice:learningRate:",
            @"-initWithDevice:momentumScale:useNesterovMomentum:optimizerDescriptor:",
            @"-initWithDevice:momentumScale:useNestrovMomentum:optimizerDescriptor:",
            @"-encodeToCommandBuffer:inputGradientVector:inputValuesVector:inputMomentumVector:resultValuesVector:",
            @"-encodeToCommandBuffer:inputGradientMatrix:inputValuesMatrix:inputMomentumMatrix:resultValuesMatrix:",
            @"-encodeToCommandBuffer:convolutionGradientState:convolutionSourceState:inputMomentumVectors:resultState:",
            @"-encodeToCommandBuffer:batchNormalizationState:inputMomentumVectors:resultState:",
            @"-encodeToCommandBuffer:batchNormalizationGradientState:batchNormalizationSourceState:inputMomentumVectors:resultState:",
        ]);
        if (!failures) puts("PASS neural graph class, protocol and selector inventory");
        return failures ? 1 : 0;
    }
}
