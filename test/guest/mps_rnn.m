// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

// AssertMacros.h, which Foundation brings in, has a macro of this name
#undef check

static void check(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL %s\n", what);
        exit(1);
    }
}

static void near(float result, float expected, const char *what) {
    if (!(fabsf(result - expected) < 0.00015f)) {
        fprintf(stderr, "FAIL %s (got %g, expected %g)\n", what, result, expected);
        exit(1);
    }
}

@interface RNNTestWeights : NSObject <MPSCNNConvolutionDataSource> {
@public
    float value, bias;
    NSUInteger loads, purges;
}
@end

@implementation RNNTestWeights
- (MPSDataType)dataType { return MPSDataTypeFloat32; }
- (MPSCNNConvolutionDescriptor *)descriptor {
    return [MPSCNNConvolutionDescriptor cnnConvolutionDescriptorWithKernelWidth:1 kernelHeight:1
        inputFeatureChannels:1 outputFeatureChannels:1];
}
- (void *)weights { return &value; }
- (float *)biasTerms { return &bias; }
- (BOOL)load { ++loads; return YES; }
- (void)purge { ++purges; }
- (NSString *)label { return @"Recurrent weights"; }
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
@end

static RNNTestWeights *weight(float value, float bias) {
    RNNTestWeights *weights = [[[RNNTestWeights alloc] init] autorelease];
    weights->value = value;
    weights->bias = bias;
    return weights;
}

static MPSMatrix *matrix(id<MTLDevice> device, NSUInteger rows, NSUInteger columns) {
    MPSMatrixDescriptor *descriptor = [MPSMatrixDescriptor matrixDescriptorWithRows:rows columns:columns
        rowBytes:4 * columns dataType:MPSDataTypeFloat32];
    return [[[MPSMatrix alloc] initWithDevice:device descriptor:descriptor] autorelease];
}

static float *values(MPSMatrix *matrix) { return matrix.data.contents; }

static void finish(id<MTLCommandBuffer> command) {
    [command commit];
    [command waitUntilCompleted];
    check(command.status == MTLCommandBufferStatusCompleted, "Metal command buffer completed");
}

static void inference(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSRNNSingleGateDescriptor *g = [MPSRNNSingleGateDescriptor createRNNSingleGateDescriptorWithInputFeatureChannels:1 outputFeatureChannels:1];
    RNNTestWeights *w = weight(2.0f, 0.25f);
    g.inputWeights = w;
    g.recurrentWeights = weight(0.5f, 19.0f);
    MPSRNNSingleGateDescriptor *unit = [MPSRNNSingleGateDescriptor createRNNSingleGateDescriptorWithInputFeatureChannels:1 outputFeatureChannels:1];
    unit.useLayerInputUnitTransformMode = YES;
    MPSRNNMatrixInferenceLayer *layer = [[[MPSRNNMatrixInferenceLayer alloc] initWithDevice:device rnnDescriptors:@[g, unit]] autorelease];
    check(layer.numberOfLayers == 2 && layer.inputFeatureChannels == 1 && layer.outputFeatureChannels == 1, "stack dimensions");
    check(w->loads && w->loads == w->purges, "balanced weight loads");
    layer.storeAllIntermediateStates = YES;

    MPSMatrix *x0 = matrix(device, 2, 1), *x1 = matrix(device, 1, 1);
    MPSMatrix *y0 = matrix(device, 2, 1), *y1 = matrix(device, 2, 1);
    values(x0)[0] = 1; values(x0)[1] = 3; values(x1)[0] = 2;
    values(y1)[1] = -9;
    NSMutableArray<MPSRNNRecurrentMatrixState *> *states = [NSMutableArray array];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [layer encodeSequenceToCommandBuffer:command sourceMatrices:@[x0, x1] destinationMatrices:@[y0, y1]
        recurrentInputState:nil recurrentOutputStates:states];
    finish(command);
    check(states.count == 2, "one recurrent state per time step");
    near(values(y0)[0], 2.25f, "first recurrent step");
    near(values(y1)[0], 5.375f, "second recurrent step");
    near(values(y1)[1], -9.0f, "unwritten destination row");
    MPSRNNRecurrentMatrixState *state = states.lastObject;
    check(!state.isTemporary && ![state getMemoryCellMatrixForLayerIndex:0] &&
        ![state getRecurrentOutputMatrixForLayerIndex:2], "single-gate state layout");
    MPSMatrix *h = [state getRecurrentOutputMatrixForLayerIndex:0];
    near(values(h)[h.rowBytes / sizeof(float)], 6.25f, "ended batch sequence kept its final state");

    MPSRNNMatrixInferenceLayer *copy = [[layer copyWithZone:NULL device:device] autorelease];
    check(copy.storeAllIntermediateStates && copy.numberOfLayers == 2 && [copy.label isEqual:layer.label], "device-aware recurrent copy");
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:layer requiringSecureCoding:YES error:&error];
    MPSRNNMatrixInferenceLayer *decoded = archive ? [MPSKeyedUnarchiver unarchivedObjectOfClass:[MPSRNNMatrixInferenceLayer class]
        fromData:archive device:device error:&error] : nil;
    check(decoded && !error && decoded.storeAllIntermediateStates, "secure RNN archive");
    command = [queue commandBuffer];
    [decoded encodeSequenceToCommandBuffer:command sourceMatrices:@[x0] destinationMatrices:@[y0]
        recurrentInputState:nil recurrentOutputStates:nil];
    finish(command);
    near(values(y0)[0], 2.25f, "decoded RNN weights");

}

static void bidirectional(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSRNNSingleGateDescriptor *f = [MPSRNNSingleGateDescriptor createRNNSingleGateDescriptorWithInputFeatureChannels:1 outputFeatureChannels:1];
    MPSRNNSingleGateDescriptor *b = [MPSRNNSingleGateDescriptor createRNNSingleGateDescriptorWithInputFeatureChannels:1 outputFeatureChannels:1];
    f.inputWeights = b.inputWeights = weight(1, 0);
    f.recurrentWeights = b.recurrentWeights = weight(1, 0);
    b.layerSequenceDirection = MPSRNNSequenceDirectionBackward;
    MPSRNNMatrixInferenceLayer *layer = [[[MPSRNNMatrixInferenceLayer alloc] initWithDevice:device rnnDescriptors:@[f, b]] autorelease];
    MPSMatrix *x0 = matrix(device, 1, 1), *x1 = matrix(device, 1, 1);
    values(x0)[0] = 2; values(x1)[0] = 3;
    MPSMatrix *s0 = matrix(device, 1, 1), *s1 = matrix(device, 1, 1);
    MPSMatrix *b0 = matrix(device, 1, 1), *b1 = matrix(device, 1, 1);
    MPSMatrix *j0 = matrix(device, 1, 2), *j1 = matrix(device, 1, 2);
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [layer encodeBidirectionalSequenceToCommandBuffer:command sourceSequence:@[x0, x1]
        destinationForwardMatrices:@[s0, s1] destinationBackwardMatrices:@[b0, b1]];
    layer.bidirectionalCombineMode = MPSRNNBidirectionalCombineModeConcatenate;
    [layer encodeBidirectionalSequenceToCommandBuffer:command sourceSequence:@[x0, x1]
        destinationForwardMatrices:@[j0, j1] destinationBackwardMatrices:nil];
    finish(command);
    near(values(s0)[0], 2, "forward direction");
    near(values(b0)[0], 5, "backward direction");
    near(values(j1)[0], 5, "concatenation forward column");
    near(values(j1)[1], 3, "concatenation backward column");
}

static void images(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSGRUDescriptor *g = [MPSGRUDescriptor createGRUDescriptorWithInputFeatureChannels:1 outputFeatureChannels:1];
    g.inputGateInputWeights = weight(0.25f, 0);
    g.outputGateInputWeights = weight(0.5f, 0);
    MPSRNNImageInferenceLayer *layer = [[[MPSRNNImageInferenceLayer alloc] initWithDevice:device rnnDescriptor:g] autorelease];
    layer.recurrentOutputIsTemporary = YES;
    MPSImageDescriptor *desc = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
        width:3 height:1 featureChannels:1];
    desc.storageMode = MTLStorageModeShared;
    MPSImage *source = [[[MPSImage alloc] initWithDevice:device imageDescriptor:desc] autorelease];
    MPSImage *destination = [[[MPSImage alloc] initWithDevice:device imageDescriptor:desc] autorelease];
    float pixels[] = {1, 0.5f, 0.25f};
    [source writeBytes:pixels dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    NSMutableArray<MPSRNNRecurrentImageState *> *states = [NSMutableArray array];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [layer encodeSequenceToCommandBuffer:command sourceImages:@[source] destinationImages:@[destination]
        recurrentInputState:nil recurrentOutputStates:states];
    MPSRNNRecurrentImageState *temp = states.firstObject;
    check(temp.isTemporary && temp.readCount == 1 && [temp getRecurrentOutputImageForLayerIndex:0] &&
        ![temp getMemoryCellImageForLayerIndex:0], "temporary GRU image state");
    temp.readCount = 0;
    finish(command);
    [destination readBytes:pixels dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    near(pixels[0], 0.375f, "GRU image output");
    near(pixels[1], 0.21875f, "GRU image second pixel");
}

static void training(id<MTLDevice> device, id<MTLCommandQueue> queue, MPSRNNDescriptor *descriptor,
                     MPSRNNMatrixId idToCopy, float expected, float gradient) {
    descriptor.useFloat32Weights = YES;
    NSMutableArray<MPSMatrix *> *weights = [NSMutableArray array], *gradients = [NSMutableArray array];
    MPSRNNMatrixTrainingLayer *layer = [[[MPSRNNMatrixTrainingLayer alloc] initWithDevice:device rnnDescriptor:descriptor
        trainableWeights:weights] autorelease];
    [layer createWeightGradientMatrices:gradients dataType:MPSDataTypeFloat32];
    layer.trainingStateIsTemporary = YES;
    layer.accumulateWeightGradients = YES;
    MPSMatrix *x = matrix(device, 1, 1), *y = matrix(device, 1, 1), *dy = matrix(device, 1, 1);
    MPSMatrix *dw = matrix(device, 2, 2);
    values(x)[0] = values(dy)[0] = 1;
    NSMutableArray<MPSRNNMatrixTrainingState *> *states = [NSMutableArray array];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    for (NSUInteger i = 0; i < 2; ++i) {
        [states removeAllObjects];
        [layer encodeForwardSequenceToCommandBuffer:command sourceMatrices:@[x] destinationMatrices:@[y] trainingStates:states weights:weights];
        check(states.count == 1 && states.firstObject.isTemporary, "training tape is temporary");
        [layer encodeGradientSequenceToCommandBuffer:command forwardSources:@[x] sourceGradients:@[dy] destinationGradients:nil
            weightGradients:gradients trainingStates:states weights:weights];
        check(!states.firstObject.readCount, "gradient consumed the temporary tape");
    }
    [layer encodeCopyWeightsToCommandBuffer:command weights:gradients matrixId:idToCopy matrix:dw copyFromWeightsToMatrix:YES
        matrixOffset:MTLOriginMake(1, 1, 0)];
    finish(command);
    near(values(y)[0], expected, "training forward output");
    near(values(dw)[3], 2 * gradient, "accumulated weight gradient and offset copy");
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!MPSSupportsMTLDevice(device)) {
            puts("SKIP recurrent kernels require an MPS device");
            return 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        inference(device, queue);
        bidirectional(device, queue);
        images(device, queue);
        MPSRNNSingleGateDescriptor *single = [MPSRNNSingleGateDescriptor createRNNSingleGateDescriptorWithInputFeatureChannels:1 outputFeatureChannels:1];
        single.inputWeights = weight(2, 0);
        training(device, queue, single, MPSRNNMatrixIdSingleGateInputWeights, 2, 1);
        MPSGRUDescriptor *gru = [MPSGRUDescriptor createGRUDescriptorWithInputFeatureChannels:1 outputFeatureChannels:1];
        gru.inputGateInputWeights = weight(0.25f, 0);
        gru.outputGateInputWeights = weight(0.5f, 0);
        training(device, queue, gru, MPSRNNMatrixIdGRUOutputGateInputWeights, 0.375f, 0.75f);
        MPSLSTMDescriptor *lstm = [MPSLSTMDescriptor createLSTMDescriptorWithInputFeatureChannels:1 outputFeatureChannels:1];
        lstm.inputGateInputWeights = weight(0.5f, 0);
        lstm.cellGateInputWeights = weight(0.5f, 0);
        lstm.outputGateInputWeights = weight(0.75f, 0);
        float cell = tanhf(0.25f);
        training(device, queue, lstm, MPSRNNMatrixIdLSTMMemoryGateInputWeights, 0.75f * cell, 0.375f * (1 - cell * cell));
        [device release];
        puts("PASS recurrent inference, states, bidirectionality and training");
    }
    return 0;
}
