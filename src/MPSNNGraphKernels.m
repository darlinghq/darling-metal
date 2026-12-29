// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSNNGraphInternal.h"
#import "MPSCNNConvolutionInternal.h"

#if __OBJC2__
static NSString *withoutNode(Class node) {
    NSString *name = NSStringFromClass(node);
    return [name hasSuffix:@"Node"] ? [name substringToIndex:name.length - 4] : name;
}

Class MPSNNGradientClass(Class node) {
    if (!node)
        return Nil;
    if ([node isSubclassOfClass:[MPSCNNNeuronNode class]])
        return [MPSCNNNeuronGradientNode class];
    if (node == [MPSNNForwardLossNode class])
        return [MPSNNLossGradientNode class];
    if (node == [MPSNNConcatenationNode class])
        return [MPSNNConcatenationGradientNode class];
    if (node == [MPSNNDivisionNode class] || node == [MPSNNComparisonNode class] ||
        [node isSubclassOfClass:[MPSNNGradientFilterNode class]])
        return Nil;
    return NSClassFromString([withoutNode(node) stringByAppendingString:@"GradientNode"]);
}

Class MPSNNResultStateClass(Class node) {
    if ([node isSubclassOfClass:[MPSCNNBinaryConvolutionNode class]])
        return Nil;
    if ([node isSubclassOfClass:[MPSCNNConvolutionTransposeNode class]])
        return [MPSCNNConvolutionTransposeGradientStateNode class];
    if ([node isSubclassOfClass:[MPSCNNConvolutionNode class]])
        return [MPSCNNConvolutionGradientStateNode class];
    if ([node isSubclassOfClass:[MPSNNBinaryArithmeticNode class]])
        return [MPSNNArithmeticGradientStateNode class];
    return MPSNNGradientClass(node) ? [MPSNNGradientStateNode class] : Nil;
}

NSArray *MPSNNMakeGradients(MPSNNFilterNode *node, MPSNNImageNode *gradient) {
    Class cls = MPSNNGradientClass(node.class);
    if (!cls)
        return nil;
    MPSNNStateNode *state = node.resultState;
    NSArray *sources = node.mpsInputs;
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:sources.count];
    NSUInteger count = [node isKindOfClass:[MPSNNForwardLossNode class]] ? 2 : sources.count;
    for (NSUInteger i = 0; i < count; ++i) {
        NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithDictionary:node.mpsSettings];
        NSArray *images = @[gradient, sources[i]];
        if ([node isKindOfClass:[MPSCNNConvolutionNode class]])
            [settings removeObjectForKey:@"weights"];
        if ([node isKindOfClass:[MPSNNBinaryArithmeticNode class]]) {
            settings[@"isSecondarySourceFilter"] = @(i == 1);
            images = @[gradient, sources[1 - i]];
        }
        if ([node isKindOfClass:[MPSNNConcatenationNode class]])
            settings[@"sourceIndex"] = @(i);
        if ([node isKindOfClass:[MPSNNForwardLossNode class]]) {
            settings[@"isLabelsGradientFilter"] = @(i == 1);
            images = [@[gradient] arrayByAddingObjectsFromArray:sources];
        }
        if ([node isKindOfClass:[MPSCNNSoftMaxNode class]] || [node isKindOfClass:[MPSCNNLogSoftMaxNode class]])
            images = @[gradient, node.resultImage];
        MPSNNGradientFilterNode *backward = [[[cls alloc] mpsInitWithImages:images states:state ? @[state] : nil
            settings:settings] autorelease];
        [result addObject:backward];
    }
    return result;
}

static Class kernelClass(Class node) {
    if ([node isSubclassOfClass:[MPSCNNNeuronNode class]])
        return [MPSCNNNeuron class];
    if (node == [MPSNNAdditionNode class]) return [MPSCNNAdd class];
    if (node == [MPSNNSubtractionNode class]) return [MPSCNNSubtract class];
    if (node == [MPSNNMultiplicationNode class]) return [MPSCNNMultiply class];
    if (node == [MPSNNDivisionNode class]) return [MPSCNNDivide class];
    if (node == [MPSNNComparisonNode class]) return [MPSNNCompare class];
    if (node == [MPSNNAdditionGradientNode class]) return [MPSCNNAddGradient class];
    if (node == [MPSNNSubtractionGradientNode class]) return [MPSCNNSubtractGradient class];
    if (node == [MPSNNMultiplicationGradientNode class]) return [MPSCNNMultiplyGradient class];
    if (node == [MPSNNConcatenationNode class] || node == [MPSNNConcatenationGradientNode class])
        return [MPSNNSlice class];
    if (node == [MPSNNReductionSpatialMeanNode class])
        return [MPSNNReduceRowMean class];
    if (node == [MPSNNReductionSpatialMeanGradientNode class])
        return [MPSCNNAdd class];
    if (node == [MPSNNBilinearScaleNode class]) return [MPSImageBilinearScale class];
    if (node == [MPSNNLanczosScaleNode class]) return [MPSImageLanczosScale class];
    NSString *name = withoutNode(node);
    if ([name hasPrefix:@"MPSNNReduction"])
        name = [@"MPSNNReduce" stringByAppendingString:[name substringFromIndex:14]];
    return NSClassFromString(name);
}

static const float *terms(NSDictionary *settings, NSString *name) {
    NSData *value = settings[name];
    return [value isKindOfClass:[NSData class]] ? value.bytes : NULL;
}

static void bindSettings(MPSKernel *kernel, NSDictionary *settings, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        id value = settings[key];
        if (value)
            [kernel setValue:value forKey:key];
    }
}

MPSKernel *MPSNNMakeKernel(MPSNNFilterNode *node, id<MTLDevice> device, MPSKernel *sharedForward) {
    Class cls = kernelClass(node.class);
    NSDictionary *s = node.mpsSettings;
    MPSKernel *kernel = nil;
    CNNRequire(cls != Nil, [NSString stringWithFormat:@"%@ has no Metal kernel", node.class]);

    if (sharedForward) {
        kernel = CNNNewConvolutionGradientWithForwardKernel(cls, device, sharedForward);
    } else if ([node isKindOfClass:[MPSCNNBinaryConvolutionNode class]]) {
        if (s[@"scaleValue"]) {
            kernel = [[cls alloc] initWithDevice:device convolutionData:s[@"weights"] scaleValue:[s[@"scaleValue"] floatValue]
                type:[s[@"type"] unsignedIntegerValue] flags:[s[@"flags"] unsignedIntegerValue]];
        } else {
            kernel = [[cls alloc] initWithDevice:device convolutionData:s[@"weights"] outputBiasTerms:terms(s, @"outputBiasTerms")
                outputScaleTerms:terms(s, @"outputScaleTerms") inputBiasTerms:terms(s, @"inputBiasTerms")
                inputScaleTerms:terms(s, @"inputScaleTerms") type:[s[@"type"] unsignedIntegerValue]
                flags:[s[@"flags"] unsignedIntegerValue]];
        }
    } else if ([node isKindOfClass:[MPSCNNConvolutionNode class]] || [node isKindOfClass:[MPSCNNConvolutionGradientNode class]]) {
        id weights = s[@"weights"];
        if (!weights || weights == [NSNull null])
            weights = [node.mpsInputStates.firstObject mpsProducer].mpsSettings[@"weights"];
        kernel = [[cls alloc] initWithDevice:device weights:weights];
        if (s[@"accumulatorPrecision"] && [kernel respondsToSelector:@selector(setAccumulatorPrecisionOption:)])
            [(MPSCNNConvolution *)kernel setAccumulatorPrecisionOption:[s[@"accumulatorPrecision"] unsignedIntegerValue]];
    } else if ([node isKindOfClass:[MPSCNNNeuronNode class]] || [node isKindOfClass:[MPSCNNNeuronGradientNode class]]) {
        kernel = [[cls alloc] initWithDevice:device neuronDescriptor:s[@"descriptor"]];
    } else if ([cls isSubclassOfClass:[MPSCNNPooling class]] || [cls isSubclassOfClass:[MPSCNNPoolingGradient class]]) {
        NSUInteger w = [s[@"kernelWidth"] unsignedIntegerValue], h = [s[@"kernelHeight"] unsignedIntegerValue];
        NSUInteger sx = [s[@"strideInPixelsX"] unsignedIntegerValue], sy = [s[@"strideInPixelsY"] unsignedIntegerValue];
        if (s[@"dilationRateX"]) {
            kernel = [[cls alloc] initWithDevice:device kernelWidth:w kernelHeight:h
                dilationRateX:[s[@"dilationRateX"] unsignedIntegerValue] dilationRateY:[s[@"dilationRateY"] unsignedIntegerValue]
                strideInPixelsX:sx strideInPixelsY:sy];
        } else {
            kernel = [[cls alloc] initWithDevice:device kernelWidth:w kernelHeight:h strideInPixelsX:sx strideInPixelsY:sy];
        }
    } else if ([cls isSubclassOfClass:[MPSCNNUpsampling class]]) {
        NSUInteger x = [s[@"scaleFactorX"] unsignedIntegerValue], y = [s[@"scaleFactorY"] unsignedIntegerValue];
        if (cls == [MPSCNNUpsamplingBilinear class])
            kernel = [[cls alloc] initWithDevice:device integerScaleFactorX:x integerScaleFactorY:y alignCorners:[s[@"alignCorners"] boolValue]];
        else
            kernel = [[cls alloc] initWithDevice:device integerScaleFactorX:x integerScaleFactorY:y];
    } else if ([cls isSubclassOfClass:[MPSCNNUpsamplingGradient class]]) {
        NSUInteger x = [s[@"scaleFactorX"] unsignedIntegerValue], y = [s[@"scaleFactorY"] unsignedIntegerValue];
        kernel = [[cls alloc] initWithDevice:device integerScaleFactorX:x integerScaleFactorY:y];
    } else if (cls == [MPSCNNDropout class] || cls == [MPSCNNDropoutGradient class]) {
        MTLSize stride = MTLSizeMake(1, 1, 1);
        [s[@"maskStrideInPixels"] getValue:&stride];
        kernel = [[cls alloc] initWithDevice:device keepProbability:[s[@"keepProbability"] floatValue]
            seed:[s[@"seed"] unsignedIntegerValue] maskStrideInPixels:stride];
    } else if (cls == [MPSCNNCrossChannelNormalization class] || cls == [MPSCNNCrossChannelNormalizationGradient class]) {
        NSUInteger size = [(s[@"kernelSizeInFeatureChannels"] ?: s[@"kernelSize"]) unsignedIntegerValue];
        kernel = [[cls alloc] initWithDevice:device kernelSize:size];
        bindSettings(kernel, s, @[@"alpha", @"beta", @"delta"]);
    } else if ([node isKindOfClass:[MPSCNNNormalizationNode class]] ||
        cls == [MPSCNNSpatialNormalizationGradient class] || cls == [MPSCNNLocalContrastNormalizationGradient class]) {
        kernel = [[cls alloc] initWithDevice:device kernelWidth:[s[@"kernelWidth"] unsignedIntegerValue]
            kernelHeight:[s[@"kernelHeight"] unsignedIntegerValue]];
        bindSettings(kernel, s, @[@"alpha", @"beta", @"delta", @"p0", @"pm", @"ps"]);
        if (cls == [MPSCNNLocalContrastNormalization class]) {
            if (!s[@"alpha"]) [(MPSCNNLocalContrastNormalization *)kernel setAlpha:1];
        }
    } else if (cls == [MPSCNNBatchNormalization class] || cls == [MPSCNNGroupNormalization class] || cls == [MPSCNNInstanceNormalization class]) {
        kernel = [[cls alloc] initWithDevice:device dataSource:s[@"dataSource"]];
    } else if (cls == [MPSCNNBatchNormalizationGradient class]) {
        kernel = [[cls alloc] initWithDevice:device fusedNeuronDescriptor:nil];
    } else if ([cls isSubclassOfClass:[MPSCNNArithmeticGradient class]]) {
        kernel = [[cls alloc] initWithDevice:device isSecondarySourceFilter:[s[@"isSecondarySourceFilter"] boolValue]];
        bindSettings(kernel, s, @[@"primaryScale", @"secondaryScale", @"bias", @"secondaryStrideInPixelsX",
            @"secondaryStrideInPixelsY", @"secondaryStrideInFeatureChannels", @"minimumValue", @"maximumValue"]);
    } else if ([cls isSubclassOfClass:[MPSCNNArithmetic class]]) {
        kernel = [[cls alloc] initWithDevice:device];
        if (node.class != [MPSNNReductionSpatialMeanGradientNode class]) {
            bindSettings(kernel, s, @[@"primaryScale", @"secondaryScale", @"bias", @"primaryStrideInPixelsX",
                @"primaryStrideInPixelsY", @"primaryStrideInFeatureChannels", @"secondaryStrideInPixelsX",
                @"secondaryStrideInPixelsY", @"secondaryStrideInFeatureChannels", @"minimumValue", @"maximumValue",
                @"comparisonType"]);
        }
    } else if (cls == [MPSNNPad class]) {
        MPSImageCoordinate before = {0}, after = {0};
        [s[@"paddingSizeBefore"] getValue:&before];
        [s[@"paddingSizeAfter"] getValue:&after];
        MPSNNPad *pad = [[cls alloc] initWithDevice:device paddingSizeBefore:before paddingSizeAfter:after];
        pad.edgeMode = [s[@"edgeMode"] unsignedIntegerValue];
        pad.fillValue = [s[@"fillValue"] floatValue];
        kernel = pad;
    } else if (cls == [MPSNNGramMatrixCalculation class] || cls == [MPSNNGramMatrixCalculationGradient class]) {
        float alpha = s[@"alpha"] ? [s[@"alpha"] floatValue] : 1;
        kernel = [[cls alloc] initWithDevice:device alpha:alpha];
    } else if (s[@"descriptor"] && (cls == [MPSCNNLoss class] || cls == [MPSCNNYOLOLoss class] ||
        cls == [MPSNNForwardLoss class] || cls == [MPSNNLossGradient class])) {
        kernel = [[cls alloc] initWithDevice:device lossDescriptor:s[@"descriptor"]];
        if (cls == [MPSNNLossGradient class])
            [(MPSNNLossGradient *)kernel setComputeLabelGradients:[s[@"isLabelsGradientFilter"] boolValue]];
    } else {
        kernel = [[cls alloc] initWithDevice:device];
        if ([cls isSubclassOfClass:[MPSNNReduceUnary class]])
            bindSettings(kernel, s, s[@"weight"] ? @[@"clipRectSource", @"weight"] : @[@"clipRectSource"]);
    }
    if (!kernel)
        return nil;
    kernel.label = node.label ?: node.resultImage.handle.label;
    if (node.paddingPolicy && [kernel respondsToSelector:@selector(setPadding:)])
        [(id<MPSCNNInternal>)kernel setPadding:node.paddingPolicy];
    return [kernel autorelease];
}
#endif
