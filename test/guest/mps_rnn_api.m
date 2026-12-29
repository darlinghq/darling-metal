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
        (void)[MPSRNNDescriptor class];
        verifyClass(@"MPSGRUDescriptor", @"MPSRNNDescriptor", @[
            @"+createGRUDescriptorWithInputFeatureChannels:outputFeatureChannels:",
            @"-flipOutputGates",
            @"-gatePnormValue",
            @"-inputGateInputWeights",
            @"-inputGateRecurrentWeights",
            @"-outputGateInputGateWeights",
            @"-outputGateInputWeights",
            @"-outputGateRecurrentWeights",
            @"-recurrentGateInputWeights",
            @"-recurrentGateRecurrentWeights",
            @"-setFlipOutputGates:",
            @"-setGatePnormValue:",
            @"-setInputGateInputWeights:",
            @"-setInputGateRecurrentWeights:",
            @"-setOutputGateInputGateWeights:",
            @"-setOutputGateInputWeights:",
            @"-setOutputGateRecurrentWeights:",
            @"-setRecurrentGateInputWeights:",
            @"-setRecurrentGateRecurrentWeights:",
        ]);
        verifyClass(@"MPSLSTMDescriptor", @"MPSRNNDescriptor", @[
            @"+createLSTMDescriptorWithInputFeatureChannels:outputFeatureChannels:",
            @"-cellGateInputWeights",
            @"-cellGateMemoryWeights",
            @"-cellGateRecurrentWeights",
            @"-cellToOutputNeuronParamA",
            @"-cellToOutputNeuronParamB",
            @"-cellToOutputNeuronParamC",
            @"-cellToOutputNeuronType",
            @"-forgetGateInputWeights",
            @"-forgetGateMemoryWeights",
            @"-forgetGateRecurrentWeights",
            @"-inputGateInputWeights",
            @"-inputGateMemoryWeights",
            @"-inputGateRecurrentWeights",
            @"-memoryWeightsAreDiagonal",
            @"-outputGateInputWeights",
            @"-outputGateMemoryWeights",
            @"-outputGateRecurrentWeights",
            @"-setCellGateInputWeights:",
            @"-setCellGateMemoryWeights:",
            @"-setCellGateRecurrentWeights:",
            @"-setCellToOutputNeuronParamA:",
            @"-setCellToOutputNeuronParamB:",
            @"-setCellToOutputNeuronParamC:",
            @"-setCellToOutputNeuronType:",
            @"-setForgetGateInputWeights:",
            @"-setForgetGateMemoryWeights:",
            @"-setForgetGateRecurrentWeights:",
            @"-setInputGateInputWeights:",
            @"-setInputGateMemoryWeights:",
            @"-setInputGateRecurrentWeights:",
            @"-setMemoryWeightsAreDiagonal:",
            @"-setOutputGateInputWeights:",
            @"-setOutputGateMemoryWeights:",
            @"-setOutputGateRecurrentWeights:",
        ]);
        verifyClass(@"MPSRNNDescriptor", @"NSObject", @[
            @"-inputFeatureChannels",
            @"-layerSequenceDirection",
            @"-outputFeatureChannels",
            @"-setInputFeatureChannels:",
            @"-setLayerSequenceDirection:",
            @"-setOutputFeatureChannels:",
            @"-setUseFloat32Weights:",
            @"-setUseLayerInputUnitTransformMode:",
            @"-useFloat32Weights",
            @"-useLayerInputUnitTransformMode",
        ]);
        verifyClass(@"MPSRNNImageInferenceLayer", @"MPSCNNKernel", @[
            @"-bidirectionalCombineMode",
            @"-copyWithZone:device:",
            @"-encodeBidirectionalSequenceToCommandBuffer:sourceSequence:destinationForwardImages:destinationBackwardImages:",
            @"-encodeSequenceToCommandBuffer:sourceImages:destinationImages:recurrentInputState:recurrentOutputStates:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
            @"-initWithDevice:rnnDescriptor:",
            @"-initWithDevice:rnnDescriptors:",
            @"-inputFeatureChannels",
            @"-numberOfLayers",
            @"-outputFeatureChannels",
            @"-recurrentOutputIsTemporary",
            @"-setBidirectionalCombineMode:",
            @"-setRecurrentOutputIsTemporary:",
            @"-setStoreAllIntermediateStates:",
            @"-storeAllIntermediateStates",
        ]);
        verifyClass(@"MPSRNNMatrixInferenceLayer", @"MPSKernel", @[
            @"-bidirectionalCombineMode",
            @"-copyWithZone:device:",
            @"-encodeBidirectionalSequenceToCommandBuffer:sourceSequence:destinationForwardMatrices:destinationBackwardMatrices:",
            @"-encodeSequenceToCommandBuffer:sourceMatrices:destinationMatrices:recurrentInputState:recurrentOutputStates:",
            @"-encodeSequenceToCommandBuffer:sourceMatrices:sourceOffsets:destinationMatrices:destinationOffsets:recurrentInputState:recurrentOutputStates:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
            @"-initWithDevice:rnnDescriptor:",
            @"-initWithDevice:rnnDescriptors:",
            @"-inputFeatureChannels",
            @"-numberOfLayers",
            @"-outputFeatureChannels",
            @"-recurrentOutputIsTemporary",
            @"-setBidirectionalCombineMode:",
            @"-setRecurrentOutputIsTemporary:",
            @"-setStoreAllIntermediateStates:",
            @"-storeAllIntermediateStates",
        ]);
        verifyClass(@"MPSRNNMatrixTrainingLayer", @"MPSKernel", @[
            @"-accumulateWeightGradients",
            @"-copyWithZone:device:",
            @"-createTemporaryWeightGradientMatrices:dataType:commandBuffer:",
            @"-createWeightGradientMatrices:dataType:",
            @"-createWeightMatrices:",
            @"-encodeCopyWeightsToCommandBuffer:weights:matrixId:matrix:copyFromWeightsToMatrix:matrixOffset:",
            @"-encodeForwardSequenceToCommandBuffer:sourceMatrices:destinationMatrices:trainingStates:weights:",
            @"-encodeForwardSequenceToCommandBuffer:sourceMatrices:sourceOffsets:destinationMatrices:destinationOffsets:trainingStates:recurrentInputState:recurrentOutputStates:weights:",
            @"-encodeGradientSequenceToCommandBuffer:forwardSources:forwardSourceOffsets:sourceGradients:sourceGradientOffsets:destinationGradients:destinationOffsets:weightGradients:trainingStates:recurrentInputState:recurrentOutputStates:weights:",
            @"-encodeGradientSequenceToCommandBuffer:forwardSources:sourceGradients:destinationGradients:weightGradients:trainingStates:weights:",
            @"-initWithCoder:device:",
            @"-initWithDevice:",
            @"-initWithDevice:rnnDescriptor:trainableWeights:",
            @"-inputFeatureChannels",
            @"-outputFeatureChannels",
            @"-recurrentOutputIsTemporary",
            @"-setAccumulateWeightGradients:",
            @"-setRecurrentOutputIsTemporary:",
            @"-setStoreAllIntermediateStates:",
            @"-setTrainingStateIsTemporary:",
            @"-storeAllIntermediateStates",
            @"-trainingStateIsTemporary",
        ]);
        verifyClass(@"MPSRNNMatrixTrainingState", @"MPSState", @[]);
        verifyClass(@"MPSRNNRecurrentImageState", @"MPSState", @[
            @"-getMemoryCellImageForLayerIndex:",
            @"-getRecurrentOutputImageForLayerIndex:",
        ]);
        verifyClass(@"MPSRNNRecurrentMatrixState", @"MPSState", @[
            @"-getMemoryCellMatrixForLayerIndex:",
            @"-getRecurrentOutputMatrixForLayerIndex:",
        ]);
        verifyClass(@"MPSRNNSingleGateDescriptor", @"MPSRNNDescriptor", @[
            @"+createRNNSingleGateDescriptorWithInputFeatureChannels:outputFeatureChannels:",
            @"-inputWeights",
            @"-recurrentWeights",
            @"-setInputWeights:",
            @"-setRecurrentWeights:",
        ]);
        if (failures) return 1;
        puts("PASS recurrent classes, superclasses and selectors");
    }
    return 0;
}
