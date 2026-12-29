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
#if !__OBJC2__
    return; // macOS has no 32-bit MetalPerformanceShaders, so only the names exist here
#endif
    for (NSString *member in members) {
        SEL selector = NSSelectorFromString([member substringFromIndex:1]);
        BOOL present = [member characterAtIndex:0] == '+' ? [cls respondsToSelector:selector] :
            [cls instancesRespondToSelector:selector];
        if (!present) {
            fprintf(stderr, "Missing selector: %s %s\n", name.UTF8String, member.UTF8String);
            ++failures;
        }
    }
}

int main(void) {
    @autoreleasepool {
        verifyClass(@"MPSCNNBinaryConvolution", @"MPSCNNKernel", @[
            @"-inputFeatureChannels",
            @"-outputFeatureChannels",
            @"-initWithDevice:convolutionData:scaleValue:type:flags:",
            @"-initWithDevice:convolutionData:outputBiasTerms:outputScaleTerms:inputBiasTerms:inputScaleTerms:type:flags:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNBinaryFullyConnected", @"MPSCNNBinaryConvolution", @[
            @"-initWithDevice:convolutionData:scaleValue:type:flags:",
            @"-initWithDevice:convolutionData:outputBiasTerms:outputScaleTerms:inputBiasTerms:inputScaleTerms:type:flags:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNConvolution", @"MPSCNNKernel", @[
            @"-inputFeatureChannels",
            @"-outputFeatureChannels",
            @"-groups",
            @"-dataSource",
            @"-subPixelScaleFactor",
            @"-neuron",
            @"-neuronType",
            @"-neuronParameterA",
            @"-neuronParameterB",
            @"-neuronParameterC",
            @"-fusedNeuronDescriptor",
            @"-channelMultiplier",
            @"-accumulatorPrecisionOption",
            @"-setAccumulatorPrecisionOption:",
            @"-initWithDevice:weights:",
            @"-initWithDevice:convolutionDescriptor:kernelWeights:biasTerms:flags:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
            @"-resultStateForSourceImage:sourceStates:destinationImage:",
            @"-resultStateBatchForSourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateForCommandBuffer:sourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateBatchForCommandBuffer:sourceImage:sourceStates:destinationImage:",
            @"-reloadWeightsAndBiasesFromDataSource",
            @"-reloadWeightsAndBiasesWithDataSource:",
            @"-reloadWeightsAndBiasesWithCommandBuffer:state:",
            @"-exportWeightsAndBiasesWithCommandBuffer:resultStateCanBeTemporary:",
        ]);
        Protocol *protocol = NSProtocolFromString(@"MPSCNNConvolutionDataSource");
        if (!protocol) return 1;
        if (!protocol_getMethodDescription(protocol, @selector(dataType), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(descriptor), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(weights), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(biasTerms), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(load), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(purge), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(label), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(rangesForUInt8Kernel), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(lookupTableForUInt8Kernel), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(weightsQuantizationType), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(updateWithCommandBuffer:gradientState:sourceState:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(updateWithGradientState:sourceState:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(copyWithZone:device:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(weightsLayout), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(kernelWeightsDataType), NO, YES).name) ++failures;
        verifyClass(@"MPSCNNConvolutionDescriptor", @"NSObject", @[
            @"-kernelWidth",
            @"-setKernelWidth:",
            @"-kernelHeight",
            @"-setKernelHeight:",
            @"-inputFeatureChannels",
            @"-setInputFeatureChannels:",
            @"-outputFeatureChannels",
            @"-setOutputFeatureChannels:",
            @"-strideInPixelsX",
            @"-setStrideInPixelsX:",
            @"-strideInPixelsY",
            @"-setStrideInPixelsY:",
            @"-groups",
            @"-setGroups:",
            @"-dilationRateX",
            @"-setDilationRateX:",
            @"-dilationRateY",
            @"-setDilationRateY:",
            @"-fusedNeuronDescriptor",
            @"-setFusedNeuronDescriptor:",
            @"-neuron",
            @"-setNeuron:",
            @"+supportsSecureCoding",
            @"-encodeWithCoder:",
            @"-initWithCoder:",
            @"+cnnConvolutionDescriptorWithKernelWidth:kernelHeight:inputFeatureChannels:outputFeatureChannels:neuronFilter:",
            @"+cnnConvolutionDescriptorWithKernelWidth:kernelHeight:inputFeatureChannels:outputFeatureChannels:",
            @"-setBatchNormalizationParametersForInferenceWithMean:variance:gamma:beta:epsilon:",
            @"-setNeuronType:parameterA:parameterB:",
            @"-neuronType",
            @"-neuronParameterA",
            @"-neuronParameterB",
            @"-setNeuronToPReLUWithParametersA:",
        ]);
        verifyClass(@"MPSCNNConvolutionGradient", @"MPSCNNGradientKernel", @[
            @"-sourceGradientFeatureChannels",
            @"-sourceImageFeatureChannels",
            @"-groups",
            @"-channelMultiplier",
            @"-dataSource",
            @"-gradientOption",
            @"-setGradientOption:",
            @"-serializeWeightsAndBiases",
            @"-setSerializeWeightsAndBiases:",
            @"-initWithDevice:weights:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
            @"-reloadWeightsAndBiasesFromDataSource",
            @"-reloadWeightsAndBiasesWithCommandBuffer:state:",
        ]);
        verifyClass(@"MPSCNNConvolutionGradientState", @"MPSNNGradientState", @[
            @"-gradientForWeights",
            @"-gradientForBiases",
            @"-convolution",
            @"-gradientForWeightsLayout",
        ]);
        verifyClass(@"MPSCNNConvolutionTranspose", @"MPSCNNKernel", @[
            @"-inputFeatureChannels",
            @"-outputFeatureChannels",
            @"-kernelOffsetX",
            @"-setKernelOffsetX:",
            @"-kernelOffsetY",
            @"-setKernelOffsetY:",
            @"-groups",
            @"-accumulatorPrecisionOption",
            @"-setAccumulatorPrecisionOption:",
            @"-dataSource",
            @"-initWithDevice:weights:",
            @"-initWithDevice:",
            @"-initWithCoder:device:",
            @"-encodeToCommandBuffer:sourceImage:convolutionGradientState:",
            @"-encodeBatchToCommandBuffer:sourceImages:convolutionGradientStates:",
            @"-encodeToCommandBuffer:sourceImage:convolutionGradientState:destinationImage:",
            @"-encodeBatchToCommandBuffer:sourceImages:convolutionGradientStates:destinationImages:",
            @"-resultStateForSourceImage:sourceStates:destinationImage:",
            @"-resultStateBatchForSourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateForCommandBuffer:sourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateBatchForCommandBuffer:sourceImage:sourceStates:destinationImage:",
            @"-reloadWeightsAndBiasesFromDataSource",
            @"-reloadWeightsAndBiasesWithCommandBuffer:state:",
            @"-exportWeightsAndBiasesWithCommandBuffer:resultStateCanBeTemporary:",
            @"-encodeToCommandBuffer:sourceImage:convolutionGradientState:destinationState:destinationStateIsTemporary:",
            @"-encodeBatchToCommandBuffer:sourceImages:convolutionGradientStates:destinationStates:destinationStateIsTemporary:",
        ]);
        verifyClass(@"MPSCNNConvolutionTransposeGradient", @"MPSCNNGradientKernel", @[
            @"-sourceGradientFeatureChannels",
            @"-sourceImageFeatureChannels",
            @"-groups",
            @"-dataSource",
            @"-gradientOption",
            @"-setGradientOption:",
            @"-initWithDevice:weights:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
            @"-reloadWeightsAndBiasesFromDataSource",
            @"-reloadWeightsAndBiasesWithCommandBuffer:state:",
        ]);
        verifyClass(@"MPSCNNConvolutionTransposeGradientState", @"MPSCNNConvolutionGradientState", @[
            @"-convolutionTranspose",
        ]);
        verifyClass(@"MPSCNNConvolutionWeightsAndBiasesState", @"MPSState", @[
            @"-weights",
            @"-biases",
            @"-weightsOffset",
            @"-biasesOffset",
            @"-initWithWeights:biases:",
            @"-initWithDevice:cnnConvolutionDescriptor:",
            @"+temporaryCNNConvolutionWeightsAndBiasesStateWithCommandBuffer:cnnConvolutionDescriptor:",
            @"-initWithWeights:weightsOffset:biases:biasesOffset:cnnConvolutionDescriptor:",
        ]);
        verifyClass(@"MPSCNNDepthWiseConvolutionDescriptor", @"MPSCNNConvolutionDescriptor", @[
            @"-channelMultiplier",
        ]);
        verifyClass(@"MPSCNNFullyConnected", @"MPSCNNConvolution", @[
            @"-initWithDevice:weights:",
            @"-initWithDevice:convolutionDescriptor:kernelWeights:biasTerms:flags:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNFullyConnectedGradient", @"MPSCNNConvolutionGradient", @[
            @"-initWithDevice:weights:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNSubPixelConvolutionDescriptor", @"MPSCNNConvolutionDescriptor", @[
            @"-subPixelScaleFactor",
            @"-setSubPixelScaleFactor:",
        ]);
        verifyClass(@"MPSNNGramMatrixCalculation", @"MPSCNNKernel", @[
            @"-alpha",
            @"-setAlpha:",
            @"-initWithCoder:device:",
            @"-initWithDevice:alpha:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSNNGramMatrixCalculationGradient", @"MPSCNNGradientKernel", @[
            @"-alpha",
            @"-setAlpha:",
            @"-initWithCoder:device:",
            @"-initWithDevice:alpha:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNBinaryKernel", @"MPSKernel", @[
            @"-initWithDevice:",
            @"-primaryOffset",
            @"-setPrimaryOffset:",
            @"-secondaryOffset",
            @"-setSecondaryOffset:",
            @"-clipRect",
            @"-setClipRect:",
            @"-destinationFeatureChannelOffset",
            @"-setDestinationFeatureChannelOffset:",
            @"-primarySourceFeatureChannelOffset",
            @"-setPrimarySourceFeatureChannelOffset:",
            @"-secondarySourceFeatureChannelOffset",
            @"-setSecondarySourceFeatureChannelOffset:",
            @"-primarySourceFeatureChannelMaxCount",
            @"-setPrimarySourceFeatureChannelMaxCount:",
            @"-secondarySourceFeatureChannelMaxCount",
            @"-setSecondarySourceFeatureChannelMaxCount:",
            @"-primaryEdgeMode",
            @"-setPrimaryEdgeMode:",
            @"-secondaryEdgeMode",
            @"-setSecondaryEdgeMode:",
            @"-primaryKernelWidth",
            @"-primaryKernelHeight",
            @"-secondaryKernelWidth",
            @"-secondaryKernelHeight",
            @"-primaryStrideInPixelsX",
            @"-setPrimaryStrideInPixelsX:",
            @"-primaryStrideInPixelsY",
            @"-setPrimaryStrideInPixelsY:",
            @"-secondaryStrideInPixelsX",
            @"-setSecondaryStrideInPixelsX:",
            @"-secondaryStrideInPixelsY",
            @"-setSecondaryStrideInPixelsY:",
            @"-primaryDilationRateX",
            @"-primaryDilationRateY",
            @"-secondaryDilationRateX",
            @"-secondaryDilationRateY",
            @"-isBackwards",
            @"-isStateModified",
            @"-padding",
            @"-setPadding:",
            @"-destinationImageAllocator",
            @"-setDestinationImageAllocator:",
            @"-initWithCoder:device:",
            @"-encodeToCommandBuffer:primaryImage:secondaryImage:destinationImage:",
            @"-encodeBatchToCommandBuffer:primaryImages:secondaryImages:destinationImages:",
            @"-encodeToCommandBuffer:primaryImage:secondaryImage:",
            @"-encodeBatchToCommandBuffer:primaryImages:secondaryImages:",
            @"-encodeToCommandBuffer:primaryImage:secondaryImage:destinationState:destinationStateIsTemporary:",
            @"-encodeBatchToCommandBuffer:primaryImages:secondaryImages:destinationStates:destinationStateIsTemporary:",
            @"-resultStateForPrimaryImage:secondaryImage:sourceStates:destinationImage:",
            @"-resultStateBatchForPrimaryImage:secondaryImage:sourceStates:destinationImage:",
            @"-temporaryResultStateForCommandBuffer:primaryImage:secondaryImage:sourceStates:destinationImage:",
            @"-temporaryResultStateBatchForCommandBuffer:primaryImage:secondaryImage:sourceStates:destinationImage:",
            @"-isResultStateReusedAcrossBatch",
            @"-appendBatchBarrier",
            @"-destinationImageDescriptorForSourceImages:sourceStates:",
            @"-encodingStorageSizeForPrimaryImage:secondaryImage:sourceStates:destinationImage:",
            @"-batchEncodingStorageSizeForPrimaryImage:secondaryImage:sourceStates:destinationImage:",
        ]);
        verifyClass(@"MPSCNNGradientKernel", @"MPSCNNBinaryKernel", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
            @"-kernelOffsetX",
            @"-setKernelOffsetX:",
            @"-kernelOffsetY",
            @"-setKernelOffsetY:",
            @"-encodeToCommandBuffer:sourceGradient:sourceImage:gradientState:",
            @"-encodeToCommandBuffer:sourceGradient:sourceImage:gradientState:destinationGradient:",
            @"-encodeBatchToCommandBuffer:sourceGradients:sourceImages:gradientStates:",
            @"-encodeBatchToCommandBuffer:sourceGradients:sourceImages:gradientStates:destinationGradients:",
        ]);
        verifyClass(@"MPSCNNKernel", @"MPSKernel", @[
            @"-initWithDevice:",
            @"-offset",
            @"-setOffset:",
            @"-clipRect",
            @"-setClipRect:",
            @"-destinationFeatureChannelOffset",
            @"-setDestinationFeatureChannelOffset:",
            @"-sourceFeatureChannelOffset",
            @"-setSourceFeatureChannelOffset:",
            @"-sourceFeatureChannelMaxCount",
            @"-setSourceFeatureChannelMaxCount:",
            @"-edgeMode",
            @"-setEdgeMode:",
            @"-kernelWidth",
            @"-kernelHeight",
            @"-strideInPixelsX",
            @"-strideInPixelsY",
            @"-dilationRateX",
            @"-dilationRateY",
            @"-isBackwards",
            @"-isStateModified",
            @"-padding",
            @"-setPadding:",
            @"-destinationImageAllocator",
            @"-setDestinationImageAllocator:",
            @"-initWithCoder:device:",
            @"-encodeToCommandBuffer:sourceImage:destinationImage:",
            @"-encodeToCommandBuffer:sourceImage:destinationState:destinationImage:",
            @"-encodeBatchToCommandBuffer:sourceImages:destinationImages:",
            @"-encodeBatchToCommandBuffer:sourceImages:destinationStates:destinationImages:",
            @"-encodeToCommandBuffer:sourceImage:",
            @"-encodeToCommandBuffer:sourceImage:destinationState:destinationStateIsTemporary:",
            @"-encodeBatchToCommandBuffer:sourceImages:",
            @"-encodeBatchToCommandBuffer:sourceImages:destinationStates:destinationStateIsTemporary:",
            @"-resultStateForSourceImage:sourceStates:destinationImage:",
            @"-resultStateBatchForSourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateForCommandBuffer:sourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateBatchForCommandBuffer:sourceImage:sourceStates:destinationImage:",
            @"-isResultStateReusedAcrossBatch",
            @"-appendBatchBarrier",
            @"-destinationImageDescriptorForSourceImages:sourceStates:",
            @"-encodingStorageSizeForSourceImage:sourceStates:destinationImage:",
            @"-batchEncodingStorageSizeForSourceImage:sourceStates:destinationImage:",
        ]);
        verifyClass(@"MPSCNNMultiaryKernel", @"MPSKernel", @[
            @"-initWithDevice:sourceCount:",
            @"-initWithDevice:",
            @"-sourceCount",
            @"-clipRect",
            @"-setClipRect:",
            @"-destinationFeatureChannelOffset",
            @"-setDestinationFeatureChannelOffset:",
            @"-isBackwards",
            @"-isStateModified",
            @"-padding",
            @"-setPadding:",
            @"-destinationImageAllocator",
            @"-setDestinationImageAllocator:",
            @"-offsetAtIndex:",
            @"-setOffset:atIndex:",
            @"-sourceFeatureChannelOffsetAtIndex:",
            @"-setSourceFeatureChannelOffset:atIndex:",
            @"-sourceFeatureChannelMaxCountAtIndex:",
            @"-setSourceFeatureChannelMaxCount:atIndex:",
            @"-edgeModeAtIndex:",
            @"-setEdgeMode:atIndex:",
            @"-kernelWidthAtIndex:",
            @"-setKernelWidth:atIndex:",
            @"-kernelHeightAtIndex:",
            @"-setKernelHeight:atIndex:",
            @"-strideInPixelsXatIndex:",
            @"-setStrideInPixelsX:atIndex:",
            @"-strideInPixelsYatIndex:",
            @"-setStrideInPixelsY:atIndex:",
            @"-dilationRateXatIndex:",
            @"-setDilationRateX:atIndex:",
            @"-dilationRateYatIndex:",
            @"-setDilationRateY:atIndex:",
            @"-initWithCoder:device:",
            @"-encodeToCommandBuffer:sourceImages:destinationImage:",
            @"-encodeBatchToCommandBuffer:sourceImages:destinationImages:",
            @"-encodeToCommandBuffer:sourceImages:",
            @"-encodeBatchToCommandBuffer:sourceImages:",
            @"-encodeToCommandBuffer:sourceImages:destinationState:destinationStateIsTemporary:",
            @"-encodeBatchToCommandBuffer:sourceImages:destinationStates:destinationStateIsTemporary:",
            @"-isResultStateReusedAcrossBatch",
            @"-appendBatchBarrier",
            @"-resultStateForSourceImages:sourceStates:destinationImage:",
            @"-resultStateBatchForSourceImages:sourceStates:destinationImage:",
            @"-temporaryResultStateForCommandBuffer:sourceImages:sourceStates:destinationImage:",
            @"-temporaryResultStateBatchForCommandBuffer:sourceImages:sourceStates:destinationImage:",
            @"-destinationImageDescriptorForSourceImages:sourceStates:",
        ]);
        verifyClass(@"MPSCNNNeuron", @"MPSCNNKernel", @[
            @"-neuronType",
            @"-a",
            @"-b",
            @"-c",
            @"-data",
            @"-initWithDevice:",
            @"-initWithDevice:neuronDescriptor:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNNeuronAbsolute", @"MPSCNNNeuron", @[
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronELU", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronExponential", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:b:c:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronGradient", @"MPSCNNGradientKernel", @[
            @"-neuronType",
            @"-a",
            @"-b",
            @"-c",
            @"-data",
            @"-initWithDevice:",
            @"-initWithDevice:neuronDescriptor:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNNeuronHardSigmoid", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:b:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronLinear", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:b:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronLogarithm", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:b:c:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronPReLU", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:count:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronPower", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:b:c:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronReLU", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronReLUN", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:b:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronSigmoid", @"MPSCNNNeuron", @[
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronSoftPlus", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:b:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronSoftSign", @"MPSCNNNeuron", @[
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNNeuronTanH", @"MPSCNNNeuron", @[
            @"-initWithDevice:a:b:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSNNNeuronDescriptor", @"NSObject", @[
            @"-neuronType",
            @"-setNeuronType:",
            @"-a",
            @"-setA:",
            @"-b",
            @"-setB:",
            @"-c",
            @"-setC:",
            @"-data",
            @"-setData:",
            @"-init",
            @"+cnnNeuronDescriptorWithType:",
            @"+cnnNeuronDescriptorWithType:a:",
            @"+cnnNeuronDescriptorWithType:a:b:",
            @"+cnnNeuronDescriptorWithType:a:b:c:",
            @"+cnnNeuronPReLUDescriptorWithData:noCopy:",
        ]);
        verifyClass(@"MPSCNNDilatedPoolingMax", @"MPSCNNPooling", @[
            @"-dilationRateX",
            @"-dilationRateY",
            @"-initWithDevice:kernelWidth:kernelHeight:dilationRateX:dilationRateY:strideInPixelsX:strideInPixelsY:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNDilatedPoolingMaxGradient", @"MPSCNNPoolingGradient", @[
            @"-initWithDevice:kernelWidth:kernelHeight:dilationRateX:dilationRateY:strideInPixelsX:strideInPixelsY:",
            @"-initWithDevice:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNPooling", @"MPSCNNKernel", @[
            @"-initWithDevice:kernelWidth:kernelHeight:",
            @"-initWithDevice:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNPoolingAverage", @"MPSCNNPooling", @[
            @"-zeroPadSizeX",
            @"-setZeroPadSizeX:",
            @"-zeroPadSizeY",
            @"-setZeroPadSizeY:",
            @"-initWithDevice:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNPoolingAverageGradient", @"MPSCNNPoolingGradient", @[
            @"-zeroPadSizeX",
            @"-setZeroPadSizeX:",
            @"-zeroPadSizeY",
            @"-setZeroPadSizeY:",
            @"-initWithDevice:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNPoolingGradient", @"MPSCNNGradientKernel", @[
            @"-sourceSize",
            @"-setSourceSize:",
            @"-initWithDevice:kernelWidth:kernelHeight:",
            @"-initWithDevice:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:",
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNPoolingL2Norm", @"MPSCNNPooling", @[
            @"-initWithDevice:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNPoolingL2NormGradient", @"MPSCNNPoolingGradient", @[
            @"-initWithDevice:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNPoolingMax", @"MPSCNNPooling", @[
            @"-initWithDevice:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNPoolingMaxGradient", @"MPSCNNPoolingGradient", @[
            @"-initWithDevice:kernelWidth:kernelHeight:strideInPixelsX:strideInPixelsY:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNUpsampling", @"MPSCNNKernel", @[
            @"-scaleFactorX",
            @"-scaleFactorY",
            @"-alignCorners",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNUpsamplingBilinear", @"MPSCNNUpsampling", @[
            @"-initWithDevice:integerScaleFactorX:integerScaleFactorY:",
            @"-initWithDevice:integerScaleFactorX:integerScaleFactorY:alignCorners:",
        ]);
        verifyClass(@"MPSCNNUpsamplingBilinearGradient", @"MPSCNNUpsamplingGradient", @[
            @"-initWithDevice:integerScaleFactorX:integerScaleFactorY:",
        ]);
        verifyClass(@"MPSCNNUpsamplingGradient", @"MPSCNNGradientKernel", @[
            @"-scaleFactorX",
            @"-scaleFactorY",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNUpsamplingNearest", @"MPSCNNUpsampling", @[
            @"-initWithDevice:integerScaleFactorX:integerScaleFactorY:",
        ]);
        verifyClass(@"MPSCNNUpsamplingNearestGradient", @"MPSCNNUpsamplingGradient", @[
            @"-initWithDevice:integerScaleFactorX:integerScaleFactorY:",
        ]);
        if (!failures) puts("PASS CNN class, protocol and selector inventory");
        return failures ? 1 : 0;
    }
}
