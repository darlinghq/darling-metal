// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSRNNLayer.h>
#include <stdlib.h>

typedef struct {
    NSUInteger input, output;
    MPSRNNSequenceDirection direction;
    BOOL unitInput, float32, diagonal, flip;
    float pnorm, a, b, c;
    MPSCNNNeuronType cellNeuron;
    id<MPSCNNConvolutionDataSource> weights[12];
} RNNDescriptorStorage;

@interface MPSRNNDescriptor ()
- (RNNDescriptorStorage *)mpsStorage;
@end

#define RNN_PROPERTY(type, getter, setter, field) \
- (type)getter { return [self mpsStorage]->field; } \
- (void)setter:(type)value { [self mpsStorage]->field = value; }

#define RNN_WEIGHT(getter, setter, index) \
- (id<MPSCNNConvolutionDataSource>)getter { return [self mpsStorage]->weights[index]; } \
- (void)setter:(id<MPSCNNConvolutionDataSource>)value { \
    RNNDescriptorStorage *storage = [self mpsStorage]; \
    [value retain]; \
    [storage->weights[index] release]; \
    storage->weights[index] = value; \
}

#define RNN_DESCRIPTOR_FACTORY(factory) \
+ (instancetype)factory:(NSUInteger)inputs outputFeatureChannels:(NSUInteger)outputs { \
    if (!inputs || !outputs) return nil; \
    MPSRNNDescriptor *descriptor = [[[self alloc] init] autorelease]; \
    descriptor.inputFeatureChannels = inputs; \
    descriptor.outputFeatureChannels = outputs; \
    return (id)descriptor; \
}

@implementation MPSRNNDescriptor
#if __OBJC2__
{
    void *_rnnPrivate;
}
#endif

- (instancetype)init {
    if ((self = [super init])) {
        _rnnPrivate = calloc(1, sizeof(RNNDescriptorStorage));
        if (!_rnnPrivate) {
            [self release];
            [NSException raise:NSMallocException format:@"Could not allocate an RNN descriptor"];
        }
    }
    return self;
}

- (RNNDescriptorStorage *)mpsStorage { return _rnnPrivate; }

RNN_PROPERTY(NSUInteger, inputFeatureChannels, setInputFeatureChannels, input)
RNN_PROPERTY(NSUInteger, outputFeatureChannels, setOutputFeatureChannels, output)
RNN_PROPERTY(BOOL, useLayerInputUnitTransformMode, setUseLayerInputUnitTransformMode, unitInput)
RNN_PROPERTY(BOOL, useFloat32Weights, setUseFloat32Weights, float32)
RNN_PROPERTY(MPSRNNSequenceDirection, layerSequenceDirection, setLayerSequenceDirection, direction)

- (void)dealloc {
    RNNDescriptorStorage *storage = _rnnPrivate;
    if (storage) {
        for (NSUInteger i = 0; i < sizeof(storage->weights) / sizeof(*storage->weights); ++i) {
            [storage->weights[i] release];
        }
        free(storage);
    }
    [super dealloc];
}
@end

@implementation MPSRNNSingleGateDescriptor
RNN_WEIGHT(inputWeights, setInputWeights, 0)
RNN_WEIGHT(recurrentWeights, setRecurrentWeights, 1)
RNN_DESCRIPTOR_FACTORY(createRNNSingleGateDescriptorWithInputFeatureChannels)
@end

@implementation MPSGRUDescriptor
RNN_WEIGHT(inputGateInputWeights, setInputGateInputWeights, 0)
RNN_WEIGHT(inputGateRecurrentWeights, setInputGateRecurrentWeights, 1)
RNN_WEIGHT(recurrentGateInputWeights, setRecurrentGateInputWeights, 2)
RNN_WEIGHT(recurrentGateRecurrentWeights, setRecurrentGateRecurrentWeights, 3)
RNN_WEIGHT(outputGateInputWeights, setOutputGateInputWeights, 4)
RNN_WEIGHT(outputGateRecurrentWeights, setOutputGateRecurrentWeights, 5)
RNN_WEIGHT(outputGateInputGateWeights, setOutputGateInputGateWeights, 6)
RNN_PROPERTY(float, gatePnormValue, setGatePnormValue, pnorm)
RNN_PROPERTY(BOOL, flipOutputGates, setFlipOutputGates, flip)
RNN_DESCRIPTOR_FACTORY(createGRUDescriptorWithInputFeatureChannels)

- (instancetype)init {
    if ((self = [super init])) [self mpsStorage]->pnorm = 1.0f;
    return self;
}
@end

@implementation MPSLSTMDescriptor
RNN_WEIGHT(inputGateInputWeights, setInputGateInputWeights, 0)
RNN_WEIGHT(inputGateRecurrentWeights, setInputGateRecurrentWeights, 1)
RNN_WEIGHT(inputGateMemoryWeights, setInputGateMemoryWeights, 2)
RNN_WEIGHT(forgetGateInputWeights, setForgetGateInputWeights, 3)
RNN_WEIGHT(forgetGateRecurrentWeights, setForgetGateRecurrentWeights, 4)
RNN_WEIGHT(forgetGateMemoryWeights, setForgetGateMemoryWeights, 5)
RNN_WEIGHT(cellGateInputWeights, setCellGateInputWeights, 6)
RNN_WEIGHT(cellGateRecurrentWeights, setCellGateRecurrentWeights, 7)
RNN_WEIGHT(cellGateMemoryWeights, setCellGateMemoryWeights, 8)
RNN_WEIGHT(outputGateInputWeights, setOutputGateInputWeights, 9)
RNN_WEIGHT(outputGateRecurrentWeights, setOutputGateRecurrentWeights, 10)
RNN_WEIGHT(outputGateMemoryWeights, setOutputGateMemoryWeights, 11)
RNN_PROPERTY(BOOL, memoryWeightsAreDiagonal, setMemoryWeightsAreDiagonal, diagonal)
RNN_PROPERTY(MPSCNNNeuronType, cellToOutputNeuronType, setCellToOutputNeuronType, cellNeuron)
RNN_PROPERTY(float, cellToOutputNeuronParamA, setCellToOutputNeuronParamA, a)
RNN_PROPERTY(float, cellToOutputNeuronParamB, setCellToOutputNeuronParamB, b)
RNN_PROPERTY(float, cellToOutputNeuronParamC, setCellToOutputNeuronParamC, c)
RNN_DESCRIPTOR_FACTORY(createLSTMDescriptorWithInputFeatureChannels)

- (instancetype)init {
    if ((self = [super init])) {
        RNNDescriptorStorage *storage = [self mpsStorage];
        storage->cellNeuron = MPSCNNNeuronTypeTanH;
        storage->a = 1.0f;
        storage->b = 1.0f;
        storage->c = 1.0f;
    }
    return self;
}
@end
