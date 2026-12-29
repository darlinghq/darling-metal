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
        verifyClass(@"MPSCNNBatchNormalization", @"MPSCNNKernel", @[
            @"-numberOfFeatureChannels",
            @"-epsilon",
            @"-setEpsilon:",
            @"-dataSource",
            @"-initWithDevice:dataSource:",
            @"-initWithDevice:dataSource:fusedNeuronDescriptor:",
            @"-initWithDevice:",
            @"-initWithCoder:device:",
            @"-encodeToCommandBuffer:sourceImage:batchNormalizationState:destinationImage:",
            @"-encodeBatchToCommandBuffer:sourceImages:batchNormalizationState:destinationImages:",
            @"-encodeToCommandBuffer:sourceImage:destinationState:destinationImage:",
            @"-encodeToCommandBuffer:sourceImage:destinationState:destinationStateIsTemporary:",
            @"-encodeBatchToCommandBuffer:sourceImages:destinationStates:destinationImages:",
            @"-encodeBatchToCommandBuffer:sourceImages:destinationStates:destinationStateIsTemporary:",
            @"-resultStateForSourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateForCommandBuffer:sourceImage:sourceStates:destinationImage:",
            @"-reloadDataSource:",
            @"-reloadGammaAndBetaFromDataSource",
            @"-reloadMeanAndVarianceFromDataSource",
            @"-reloadGammaAndBetaWithCommandBuffer:gammaAndBetaState:",
            @"-reloadMeanAndVarianceWithCommandBuffer:meanAndVarianceState:",
        ]);
        {
        Protocol *protocol = NSProtocolFromString(@"MPSCNNBatchNormalizationDataSource");
        if (!protocol) return 1;
        if (!protocol_getMethodDescription(protocol, @selector(numberOfFeatureChannels), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(gamma), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(beta), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(mean), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(variance), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(load), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(purge), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(label), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(updateGammaAndBetaWithCommandBuffer:batchNormalizationState:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(updateMeanAndVarianceWithCommandBuffer:batchNormalizationState:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(updateGammaAndBetaWithBatchNormalizationState:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(updateMeanAndVarianceWithBatchNormalizationState:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(epsilon), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(encodeWithCoder:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(initWithCoder:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(supportsSecureCoding), NO, NO).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(copyWithZone:device:), NO, YES).name) ++failures;
        }
        verifyClass(@"MPSCNNBatchNormalizationGradient", @"MPSCNNGradientKernel", @[
            @"-initWithDevice:fusedNeuronDescriptor:",
            @"-initWithCoder:device:",
            @"-encodeToCommandBuffer:sourceGradient:sourceImage:batchNormalizationState:destinationGradient:",
            @"-encodeBatchToCommandBuffer:sourceGradients:sourceImages:batchNormalizationState:destinationGradients:",
            @"-encodeToCommandBuffer:sourceGradient:sourceImage:batchNormalizationState:",
            @"-encodeBatchToCommandBuffer:sourceGradients:sourceImages:batchNormalizationState:",
            @"-encodeToCommandBuffer:primaryImage:secondaryImage:destinationImage:",
            @"-encodeBatchToCommandBuffer:primaryImages:secondaryImages:destinationImages:",
            @"-encodeToCommandBuffer:primaryImage:secondaryImage:",
            @"-encodeBatchToCommandBuffer:primaryImages:secondaryImages:",
        ]);
        verifyClass(@"MPSCNNBatchNormalizationState", @"MPSNNGradientState", @[
            @"-batchNormalization",
            @"-initWithResource:",
            @"+temporaryStateWithCommandBuffer:bufferSize:",
            @"+temporaryStateWithCommandBuffer:textureDescriptor:",
            @"-reset",
            @"-gamma",
            @"-beta",
            @"-mean",
            @"-variance",
            @"-gradientForGamma",
            @"-gradientForBeta",
        ]);
        verifyClass(@"MPSCNNBatchNormalizationStatistics", @"MPSCNNKernel", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
            @"-encodeBatchToCommandBuffer:sourceImages:batchNormalizationState:",
            @"-encodeBatchToCommandBuffer:sourceImages:destinationImages:",
            @"-encodeToCommandBuffer:sourceImage:destinationImage:",
            @"-encodeToCommandBuffer:sourceImage:",
            @"-encodeBatchToCommandBuffer:sourceImages:",
        ]);
        verifyClass(@"MPSCNNBatchNormalizationStatisticsGradient", @"MPSCNNGradientKernel", @[
            @"-initWithDevice:fusedNeuronDescriptor:",
            @"-initWithCoder:device:",
            @"-encodeBatchToCommandBuffer:sourceGradients:sourceImages:batchNormalizationState:",
            @"-encodeToCommandBuffer:sourceGradient:sourceImage:gradientState:",
            @"-encodeToCommandBuffer:sourceGradient:sourceImage:gradientState:destinationGradient:",
            @"-encodeBatchToCommandBuffer:sourceGradients:sourceImages:gradientStates:",
            @"-encodeBatchToCommandBuffer:sourceGradients:sourceImages:gradientStates:destinationGradients:",
        ]);
        verifyClass(@"MPSCNNNormalizationMeanAndVarianceState", @"MPSState", @[
            @"-mean",
            @"-variance",
            @"-initWithMean:variance:",
            @"+temporaryStateWithCommandBuffer:numberOfFeatureChannels:",
        ]);
        verifyClass(@"MPSCNNDropout", @"MPSCNNKernel", @[
            @"-keepProbability",
            @"-seed",
            @"-maskStrideInPixels",
            @"-initWithDevice:",
            @"-initWithCoder:device:",
            @"-initWithDevice:keepProbability:seed:maskStrideInPixels:",
            @"-resultStateForSourceImage:sourceStates:destinationImage:",
            @"-resultStateBatchForSourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateForCommandBuffer:sourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateBatchForCommandBuffer:sourceImage:sourceStates:destinationImage:",
        ]);
        verifyClass(@"MPSCNNDropoutGradient", @"MPSCNNGradientKernel", @[
            @"-keepProbability",
            @"-seed",
            @"-maskStrideInPixels",
            @"-initWithDevice:",
            @"-initWithCoder:device:",
            @"-initWithDevice:keepProbability:seed:maskStrideInPixels:",
        ]);
        verifyClass(@"MPSCNNDropoutGradientState", @"MPSNNGradientState", @[
            @"-init",
            @"-maskData",
        ]);
        verifyClass(@"MPSCNNGroupNormalization", @"MPSCNNKernel", @[
            @"-epsilon",
            @"-setEpsilon:",
            @"-dataSource",
            @"-initWithDevice:dataSource:",
            @"-initWithDevice:",
            @"-initWithCoder:device:",
            @"-reloadGammaAndBetaFromDataSource",
            @"-reloadGammaAndBetaWithCommandBuffer:gammaAndBetaState:",
            @"-resultStateForSourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateForCommandBuffer:sourceImage:sourceStates:destinationImage:",
        ]);
        {
        Protocol *protocol = NSProtocolFromString(@"MPSCNNGroupNormalizationDataSource");
        if (!protocol) return 1;
        if (!protocol_getMethodDescription(protocol, @selector(gamma), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(beta), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(numberOfFeatureChannels), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(numberOfGroups), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(setNumberOfGroups:), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(label), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(updateGammaAndBetaWithCommandBuffer:groupNormalizationStateBatch:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(updateGammaAndBetaWithGroupNormalizationStateBatch:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(epsilon), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(encodeWithCoder:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(initWithCoder:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(supportsSecureCoding), NO, NO).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(copyWithZone:device:), NO, YES).name) ++failures;
        }
        verifyClass(@"MPSCNNGroupNormalizationGradient", @"MPSCNNGradientKernel", @[
        ]);
        verifyClass(@"MPSCNNGroupNormalizationGradientState", @"MPSNNGradientState", @[
            @"-groupNormalization",
            @"-gamma",
            @"-beta",
            @"-gradientForGamma",
            @"-gradientForBeta",
            @"+temporaryStateWithCommandBuffer:textureDescriptor:",
            @"+temporaryStateWithCommandBuffer:",
            @"+temporaryStateWithCommandBuffer:bufferSize:",
            @"-initWithDevice:textureDescriptor:",
            @"-initWithResource:",
            @"-initWithDevice:bufferSize:",
        ]);
        verifyClass(@"MPSCNNInstanceNormalization", @"MPSCNNKernel", @[
            @"-epsilon",
            @"-setEpsilon:",
            @"-dataSource",
            @"-initWithDevice:dataSource:",
            @"-initWithDevice:",
            @"-initWithCoder:device:",
            @"-reloadDataSource:",
            @"-reloadGammaAndBetaFromDataSource",
            @"-reloadGammaAndBetaWithCommandBuffer:gammaAndBetaState:",
            @"-resultStateForSourceImage:sourceStates:destinationImage:",
            @"-temporaryResultStateForCommandBuffer:sourceImage:sourceStates:destinationImage:",
        ]);
        {
        Protocol *protocol = NSProtocolFromString(@"MPSCNNInstanceNormalizationDataSource");
        if (!protocol) return 1;
        if (!protocol_getMethodDescription(protocol, @selector(gamma), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(beta), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(numberOfFeatureChannels), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(label), YES, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(updateGammaAndBetaWithCommandBuffer:instanceNormalizationStateBatch:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(updateGammaAndBetaWithInstanceNormalizationStateBatch:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(epsilon), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(encodeWithCoder:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(initWithCoder:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(supportsSecureCoding), NO, NO).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(copyWithZone:device:), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(load), NO, YES).name) ++failures;
        if (!protocol_getMethodDescription(protocol, @selector(purge), NO, YES).name) ++failures;
        }
        verifyClass(@"MPSCNNInstanceNormalizationGradient", @"MPSCNNGradientKernel", @[
        ]);
        verifyClass(@"MPSCNNInstanceNormalizationGradientState", @"MPSNNGradientState", @[
            @"-instanceNormalization",
            @"-gamma",
            @"-beta",
            @"-gradientForGamma",
            @"-gradientForBeta",
            @"+temporaryStateWithCommandBuffer:textureDescriptor:",
            @"+temporaryStateWithCommandBuffer:",
            @"+temporaryStateWithCommandBuffer:bufferSize:",
            @"-initWithDevice:textureDescriptor:",
            @"-initWithResource:",
            @"-initWithDevice:bufferSize:",
        ]);
        verifyClass(@"MPSCNNAdd", @"MPSCNNArithmetic", @[
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNAddGradient", @"MPSCNNArithmeticGradient", @[
            @"-initWithDevice:isSecondarySourceFilter:",
        ]);
        verifyClass(@"MPSCNNArithmetic", @"MPSCNNBinaryKernel", @[
            @"-primaryScale",
            @"-setPrimaryScale:",
            @"-secondaryScale",
            @"-setSecondaryScale:",
            @"-bias",
            @"-setBias:",
            @"-primaryStrideInFeatureChannels",
            @"-setPrimaryStrideInFeatureChannels:",
            @"-secondaryStrideInFeatureChannels",
            @"-setSecondaryStrideInFeatureChannels:",
            @"-minimumValue",
            @"-setMinimumValue:",
            @"-maximumValue",
            @"-setMaximumValue:",
            @"-initWithDevice:",
            @"-encodeToCommandBuffer:primaryImage:secondaryImage:destinationState:destinationImage:",
            @"-encodeBatchToCommandBuffer:primaryImages:secondaryImages:destinationStates:destinationImages:",
        ]);
        verifyClass(@"MPSCNNArithmeticGradient", @"MPSCNNGradientKernel", @[
            @"-primaryScale",
            @"-setPrimaryScale:",
            @"-secondaryScale",
            @"-setSecondaryScale:",
            @"-bias",
            @"-setBias:",
            @"-secondaryStrideInFeatureChannels",
            @"-setSecondaryStrideInFeatureChannels:",
            @"-minimumValue",
            @"-setMinimumValue:",
            @"-maximumValue",
            @"-setMaximumValue:",
            @"-isSecondarySourceFilter",
            @"-initWithDevice:",
            @"-initWithDevice:isSecondarySourceFilter:",
        ]);
        verifyClass(@"MPSCNNArithmeticGradientState", @"MPSNNBinaryGradientState", @[
            @"-init",
        ]);
        verifyClass(@"MPSCNNDivide", @"MPSCNNArithmetic", @[
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNMultiply", @"MPSCNNArithmetic", @[
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNMultiplyGradient", @"MPSCNNArithmeticGradient", @[
            @"-initWithDevice:isSecondarySourceFilter:",
        ]);
        verifyClass(@"MPSCNNSubtract", @"MPSCNNArithmetic", @[
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNSubtractGradient", @"MPSCNNArithmeticGradient", @[
            @"-initWithDevice:isSecondarySourceFilter:",
        ]);
        verifyClass(@"MPSNNCompare", @"MPSCNNArithmetic", @[
            @"-comparisonType",
            @"-setComparisonType:",
            @"-threshold",
            @"-setThreshold:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNCrossChannelNormalization", @"MPSCNNKernel", @[
            @"-alpha",
            @"-setAlpha:",
            @"-beta",
            @"-setBeta:",
            @"-delta",
            @"-setDelta:",
            @"-kernelSize",
            @"-initWithDevice:kernelSize:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNCrossChannelNormalizationGradient", @"MPSCNNGradientKernel", @[
            @"-alpha",
            @"-setAlpha:",
            @"-beta",
            @"-setBeta:",
            @"-delta",
            @"-setDelta:",
            @"-kernelSize",
            @"-initWithDevice:kernelSize:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNLocalContrastNormalization", @"MPSCNNKernel", @[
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
            @"-initWithDevice:kernelWidth:kernelHeight:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNLocalContrastNormalizationGradient", @"MPSCNNGradientKernel", @[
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
            @"-initWithDevice:kernelWidth:kernelHeight:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNSpatialNormalization", @"MPSCNNKernel", @[
            @"-alpha",
            @"-setAlpha:",
            @"-beta",
            @"-setBeta:",
            @"-delta",
            @"-setDelta:",
            @"-initWithDevice:kernelWidth:kernelHeight:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSCNNSpatialNormalizationGradient", @"MPSCNNGradientKernel", @[
            @"-alpha",
            @"-setAlpha:",
            @"-beta",
            @"-setBeta:",
            @"-delta",
            @"-setDelta:",
            @"-initWithDevice:kernelWidth:kernelHeight:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNNormalizationGammaAndBetaState", @"MPSState", @[
            @"-gamma",
            @"-beta",
            @"-initWithGamma:beta:",
            @"+temporaryStateWithCommandBuffer:numberOfFeatureChannels:",
        ]);
        verifyClass(@"MPSCNNLogSoftMax", @"MPSCNNKernel", @[
        ]);
        verifyClass(@"MPSCNNLogSoftMaxGradient", @"MPSCNNGradientKernel", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSCNNSoftMax", @"MPSCNNKernel", @[
        ]);
        verifyClass(@"MPSCNNSoftMaxGradient", @"MPSCNNGradientKernel", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNGridSample", @"MPSCNNBinaryKernel", @[
            @"-useGridValueAsInputCoordinate",
            @"-setUseGridValueAsInputCoordinate:",
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNLocalCorrelation", @"MPSNNReduceBinary", @[
            @"-windowInX",
            @"-setWindowInX:",
            @"-windowInY",
            @"-setWindowInY:",
            @"-strideInX",
            @"-setStrideInX:",
            @"-strideInY",
            @"-setStrideInY:",
            @"-initWithDevice:",
            @"-initWithDevice:windowInX:windowInY:strideInX:strideInY:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceBinary", @"MPSCNNBinaryKernel", @[
            @"-primarySourceClipRect",
            @"-setPrimarySourceClipRect:",
            @"-secondarySourceClipRect",
            @"-setSecondarySourceClipRect:",
            @"-primaryOffset",
            @"-setPrimaryOffset:",
            @"-secondaryOffset",
            @"-setSecondaryOffset:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSNNReduceColumnMax", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceColumnMean", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceColumnMin", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceColumnSum", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceFeatureChannelsAndWeightsMean", @"MPSNNReduceBinary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceFeatureChannelsAndWeightsSum", @"MPSNNReduceBinary", @[
            @"-doWeightedSumByNonZeroWeights",
            @"-initWithDevice:",
            @"-initWithDevice:doWeightedSumByNonZeroWeights:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceFeatureChannelsArgumentMax", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceFeatureChannelsArgumentMin", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceFeatureChannelsMax", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceFeatureChannelsMean", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceFeatureChannelsMin", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceFeatureChannelsSum", @"MPSNNReduceUnary", @[
            @"-weight",
            @"-setWeight:",
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceRowMax", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceRowMean", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceRowMin", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceRowSum", @"MPSNNReduceUnary", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReduceUnary", @"MPSCNNKernel", @[
            @"-clipRectSource",
            @"-setClipRectSource:",
            @"-offset",
            @"-setOffset:",
            @"-initWithDevice:",
        ]);
        verifyClass(@"MPSNNPad", @"MPSCNNKernel", @[
            @"-paddingSizeBefore",
            @"-setPaddingSizeBefore:",
            @"-paddingSizeAfter",
            @"-setPaddingSizeAfter:",
            @"-fillValue",
            @"-setFillValue:",
            @"-initWithDevice:",
            @"-initWithDevice:paddingSizeBefore:paddingSizeAfter:",
            @"-initWithDevice:paddingSizeBefore:paddingSizeAfter:fillValueArray:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNPadGradient", @"MPSCNNGradientKernel", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNReshape", @"MPSCNNKernel", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
            @"-encodeToCommandBuffer:sourceImage:reshapedWidth:reshapedHeight:reshapedFeatureChannels:",
            @"-encodeToCommandBuffer:sourceImage:destinationState:destinationStateIsTemporary:reshapedWidth:reshapedHeight:reshapedFeatureChannels:",
            @"-encodeBatchToCommandBuffer:sourceImages:reshapedWidth:reshapedHeight:reshapedFeatureChannels:",
            @"-encodeBatchToCommandBuffer:sourceImages:destinationStates:destinationStateIsTemporary:reshapedWidth:reshapedHeight:reshapedFeatureChannels:",
        ]);
        verifyClass(@"MPSNNReshapeGradient", @"MPSCNNGradientKernel", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNCropAndResizeBilinear", @"MPSCNNKernel", @[
            @"-resizeWidth",
            @"-resizeHeight",
            @"-numberOfRegions",
            @"-regions",
            @"-initWithDevice:",
            @"-initWithDevice:resizeWidth:resizeHeight:numberOfRegions:regions:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNResizeBilinear", @"MPSCNNKernel", @[
            @"-resizeWidth",
            @"-resizeHeight",
            @"-alignCorners",
            @"-initWithDevice:",
            @"-initWithDevice:resizeWidth:resizeHeight:alignCorners:",
            @"-initWithCoder:device:",
        ]);
        verifyClass(@"MPSNNSlice", @"MPSCNNKernel", @[
            @"-initWithDevice:",
            @"-initWithCoder:device:",
        ]);
        if (!failures) puts("PASS CNN2 class, protocol and selector inventory");
        return failures ? 1 : 0;
    }
}
