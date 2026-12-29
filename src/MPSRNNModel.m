// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSRNNInternal.h"

#if __OBJC2__
#include <math.h>

typedef struct {
    id<MPSCNNConvolutionDataSource> input, recurrent, memory;
} RNNSources;

static NSUInteger appendFloats(NSMutableData *data, NSUInteger count) {
    NSUInteger offset = data.length / sizeof(float);
    data.length = MPSCheckedAdd(data.length, MPSCheckedMultiply(count, sizeof(float)));
    CNNSize(data.length);
    return offset;
}

static BOOL loadWeights(MPSRNNModel *model, NSMutableData *data, id<MPSCNNConvolutionDataSource> source,
                        NSUInteger slot, BOOL image) {
    if (!source) return YES;
    if (![source load]) return NO;
    @try {
        RNNConfig *c = &model->config;
        NSUInteger kind = slot % 4, gate = slot / 4;
        BOOL diagonal = kind == RNNWeightMemory && c->diagonal;
        MPSCNNConvolutionDescriptor *d = [source descriptor];
        CNNValidateConvolution(d);
        CNNRequire(![source respondsToSelector:@selector(weightsLayout)] ||
            [source weightsLayout] == MPSCNNConvolutionWeightsLayoutOHWI, @"RNN weights require OHWI layout");
        const void *raw = [source weights];
        NSUInteger inputs = kind == RNNWeightInput ? c->input : c->output;
        NSUInteger columns = d.mpsWeightsPerFilter;
        CNNRequire(raw && d.outputFeatureChannels == c->output && d.mpsSubPixel == 1,
            @"RNN weight geometry differs from the recurrent descriptor");
        if (diagonal) {
            // GUESS: Accept one value per output, as a one-column or channelwise filter.
            CNNRequire(columns == 1, @"Diagonal RNN memory weights require one coefficient per output");
        } else {
            CNNRequire(d.inputFeatureChannels == inputs, @"RNN weight input channels differ from the descriptor");
        }
        if (!image) {
            CNNRequire(d.kernelWidth == 1 && d.kernelHeight == 1 &&
                (diagonal || (d.groups == 1 && !d.mpsChannelMultiplier)), @"Matrix RNN weights require a dense 1x1 filter");
        }
        NSUInteger groups = diagonal ? 1 : d.mpsChannelMultiplier ? inputs : d.groups;
        NSUInteger count = d.mpsWeightCount;
        NSUInteger offset = appendFloats(data, count);
        float *values = (float *)data.mutableBytes + offset;
        CNNConvertWeights(source, d, raw, [source dataType], values);
        c->weights[slot] = (RNNWeight){CNNSize(offset), CNNSize(columns), CNNSize(d.kernelWidth), CNNSize(d.kernelHeight),
            CNNSize(d.dilationRateX), CNNSize(d.dilationRateY), CNNSize(groups)};

        if (kind == RNNWeightInput) {
            MPSNNNeuronDescriptor *neuron = d.fusedNeuronDescriptor;
            c->activation[gate] = CNNNeuronParameters(neuron);
            if (neuron.neuronType == MPSCNNNeuronTypePReLU) {
                CNNRequire(neuron.data.length == c->output * sizeof(float), @"RNN PReLU requires one slope per output");
                NSUInteger slopes = appendFloats(data, c->output);
                memcpy((float *)data.mutableBytes + slopes, neuron.data.bytes, neuron.data.length);
                c->slopes[gate] = CNNSize(slopes);
            }
            const float *bias = [source biasTerms];
            if (bias) {
                NSUInteger index = appendFloats(data, c->output);
                float *terms = (float *)data.mutableBytes + index;
                for (NSUInteger i = 0; i < c->output; ++i) {
                    terms[i] = !image && model->weightType == MPSDataTypeFloat16 ? (float)(_Float16)bias[i] : bias[i];
                }
                c->weights[slot + 3] = (RNNWeight){CNNSize(index), 1, 1, 1, 1, 1, 1};
            }
            if (!model->sourceLabel) model->sourceLabel = [[source label] copy];
        }
        if (model->weightType == MPSDataTypeFloat16) {
            values = (float *)data.mutableBytes + offset;
            for (NSUInteger i = 0; i < count; ++i) values[i] = (float)(_Float16)values[i];
        }
    } @finally {
        [source purge];
    }
    return YES;
}

static void upload(MPSRNNModel *model, id<MTLDevice> device) {
    model->parameters = [device newBufferWithBytes:&model->config length:sizeof(model->config)
        options:MTLResourceStorageModeShared];
    model->data = [device newBufferWithBytes:model->initial.bytes length:model->initial.length
        options:MTLResourceStorageModeShared];
    CNNRequire(model->parameters && model->data, @"Could not allocate RNN weights");
}

#define LSTM_SOURCES(d, gate) {d.gate##InputWeights, d.gate##RecurrentWeights, d.gate##MemoryWeights}

@implementation MPSRNNModel
- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(const MPSRNNDescriptor *)d image:(BOOL)image {
    if (!(self = [super init])) return nil;
    @try {
        config.input = CNNSize(d.inputFeatureChannels);
        config.output = CNNSize(d.outputFeatureChannels);
        config.unitInput = d.useLayerInputUnitTransformMode;
        direction = d.layerSequenceDirection;
        weightType = !image && d.useFloat32Weights ? MPSDataTypeFloat32 : MPSDataTypeFloat16;
        // GUESS: Reject incompatible stack dimensions or a non-square unit transform.
        CNNRequire(config.input && config.output && (!config.unitInput || config.input == config.output) &&
            direction <= MPSRNNSequenceDirectionBackward, @"Invalid RNN descriptor dimensions or direction");
        config.pnorm = 1.0f;
        RNNSources sources[4] = {0};
        if ([d isKindOfClass:[MPSRNNSingleGateDescriptor class]]) {
            const MPSRNNSingleGateDescriptor *single = (id)d;
            sources[0] = (RNNSources){single.inputWeights, single.recurrentWeights, nil};
        } else if ([d isKindOfClass:[MPSGRUDescriptor class]]) {
            const MPSGRUDescriptor *gru = (id)d;
            config.cell = RNNGRU;
            config.flip = gru.flipOutputGates;
            config.pnorm = gru.gatePnormValue;
            CNNRequire(config.pnorm > 0 && isfinite(config.pnorm), @"A GRU gate p-norm must be positive and finite");
            sources[0] = (RNNSources){gru.inputGateInputWeights, gru.inputGateRecurrentWeights, nil};
            sources[1] = (RNNSources){gru.recurrentGateInputWeights, gru.recurrentGateRecurrentWeights, nil};
            sources[2] = (RNNSources){gru.outputGateInputWeights, gru.outputGateRecurrentWeights, gru.outputGateInputGateWeights};
        } else if ([d isKindOfClass:[MPSLSTMDescriptor class]]) {
            const MPSLSTMDescriptor *lstm = (id)d;
            config.cell = RNNLSTM;
            config.diagonal = lstm.memoryWeightsAreDiagonal;
            config.activation[4] = (CNNActivation){lstm.cellToOutputNeuronType, lstm.cellToOutputNeuronParamA,
                lstm.cellToOutputNeuronParamB, lstm.cellToOutputNeuronParamC};
            CNNRequire(config.activation[4].type < MPSCNNNeuronTypeCount, @"Invalid LSTM cell-to-output neuron");
            sources[0] = (RNNSources)LSTM_SOURCES(lstm, inputGate);
            sources[1] = (RNNSources)LSTM_SOURCES(lstm, forgetGate);
            sources[2] = (RNNSources)LSTM_SOURCES(lstm, cellGate);
            sources[3] = (RNNSources)LSTM_SOURCES(lstm, outputGate);
        } else {
            [NSException raise:NSInvalidArgumentException format:@"An RNN layer needs a single-gate, GRU or LSTM descriptor"];
        }
        for (NSUInteger i = 0; i < 16; ++i) config.weights[i].offset = UINT32_MAX;
        for (NSUInteger i = 0; i < 4; ++i) config.slopes[i] = UINT32_MAX;
        NSMutableData *values = [NSMutableData data];
        for (NSUInteger gate = 0; gate < 4; ++gate) {
            RNNSources s = sources[gate];
            // GUESS: Unit input mode keeps the source's bias and neuron.
            if (!loadWeights(self, values, s.input, 4 * gate, image) ||
                !loadWeights(self, values, s.recurrent, 4 * gate + 1, image) ||
                !loadWeights(self, values, s.memory, 4 * gate + 2, image)) {
                [self release];
                return nil;
            }
        }
        config.count = CNNSize(values.length / sizeof(float));
        if (!values.length) appendFloats(values, 1);
        initial = [values copy];
        upload(self, device);
    } @catch (id exception) {
        [self release];
        @throw;
    }
    return self;
}

static BOOL validSnapshot(RNNConfig c, NSUInteger length) {
    if (!c.input || c.input > INT32_MAX || !c.output || c.output > INT32_MAX || c.cell > RNNLSTM ||
        c.count > INT32_MAX / sizeof(float) || length != MAX(c.count, 1u) * sizeof(float) ||
        (c.unitInput && c.input != c.output) || !(c.pnorm > 0) || !isfinite(c.pnorm) ||
        (c.diagonal && c.cell != RNNLSTM)) return NO;
    for (NSUInteger i = 0; i < 16; ++i) {
        RNNWeight w = c.weights[i];
        if (w.offset == UINT32_MAX) continue;
        NSUInteger kind = i % 4;
        if (!w.columns || w.offset >= c.count || w.columns > (c.count - w.offset) / c.output) return NO;
        if (kind == RNNWeightBias || (kind == RNNWeightMemory && c.diagonal)) {
            if (w.columns != 1) return NO;
        } else {
            NSUInteger inputs = kind == RNNWeightInput ? c.input : c.output;
            if (!w.groups || inputs % w.groups || c.output % w.groups || !w.width || !w.height ||
                !w.dilationX || !w.dilationY || w.width > INT32_MAX / w.dilationX ||
                w.height > INT32_MAX / w.dilationY) return NO;
            NSUInteger perGroup = inputs / w.groups;
            if (w.columns % perGroup || w.columns / perGroup % w.width ||
                w.columns / perGroup / w.width != w.height) return NO;
        }
    }
    for (NSUInteger i = 0; i < 5; ++i) {
        if (c.activation[i].type >= MPSCNNNeuronTypeCount) return NO;
        if (i < 4 && c.slopes[i] != UINT32_MAX &&
            (c.slopes[i] >= c.count || c.output > c.count - c.slopes[i])) return NO;
    }
    return YES;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device snapshot:(NSDictionary *)snapshot {
    if (!(self = [super init])) return nil;
    @try {
        NSData *bytes = snapshot[@"config"];
        NSData *weights = snapshot[@"weights"];
        NSNumber *type = snapshot[@"type"], *sequence = snapshot[@"direction"];
        NSString *label = snapshot[@"sourceLabel"];
        CNNRequire([bytes isKindOfClass:[NSData class]] && bytes.length == sizeof(config) &&
            [weights isKindOfClass:[NSData class]] && [type isKindOfClass:[NSNumber class]] &&
            [sequence isKindOfClass:[NSNumber class]] && (!label || [label isKindOfClass:[NSString class]]),
            @"Invalid recurrent layer archive");
        memcpy(&config, bytes.bytes, sizeof(config));
        direction = sequence.unsignedIntegerValue;
        weightType = type.unsignedIntValue;
        CNNRequire(validSnapshot(config, weights.length) && direction <= MPSRNNSequenceDirectionBackward &&
            (weightType == MPSDataTypeFloat16 || weightType == MPSDataTypeFloat32), @"Invalid recurrent layer weights archive");
        sourceLabel = [label copy];
        initial = [weights copy];
        upload(self, device);
    } @catch (id exception) {
        [self release];
        @throw;
    }
    return self;
}

- (NSDictionary *)snapshot {
    // Darling archives the loaded weights, so decoding never needs to reload the data source.
    NSMutableDictionary *snapshot = [NSMutableDictionary dictionaryWithDictionary:@{
        @"config": [NSData dataWithBytes:&config length:sizeof(config)], @"weights": initial,
        @"type": @(weightType), @"direction": @(direction),
    }];
    if (sourceLabel) snapshot[@"sourceLabel"] = sourceLabel;
    return snapshot;
}

- (void)dealloc {
    [sourceLabel release];
    [initial release];
    [parameters release];
    [data release];
    [super dealloc];
}
@end

NSArray<MPSRNNModel *> *RNNModels(id<MTLDevice> device, NSArray<const MPSRNNDescriptor *> *descriptors, BOOL image) {
    CNNRequire(descriptors.count > 0, @"An RNN stack requires at least one layer");
    NSMutableArray *models = [NSMutableArray arrayWithCapacity:descriptors.count];
    for (const MPSRNNDescriptor *descriptor in descriptors) {
        MPSRNNModel *model = [[[MPSRNNModel alloc] initWithDevice:device descriptor:descriptor image:image] autorelease];
        if (!model) return nil;
        [models addObject:model];
    }
    return models;
}

NSArray<MPSRNNModel *> *RNNDecodeModels(id<MTLDevice> device, NSCoder *coder) {
    NSSet *classes = [NSSet setWithObjects:[NSArray class], [NSDictionary class], [NSData class],
        [NSNumber class], [NSString class], nil];
    NSArray *snapshots = [coder decodeObjectOfClasses:classes forKey:@"recurrentLayers"];
    CNNRequire([snapshots isKindOfClass:[NSArray class]] && snapshots.count, @"The recurrent layer archive has no layers");
    NSMutableArray *models = [NSMutableArray arrayWithCapacity:snapshots.count];
    for (NSDictionary *snapshot in snapshots) {
        CNNRequire([snapshot isKindOfClass:[NSDictionary class]], @"Invalid recurrent layer archive entry");
        [models addObject:[[[MPSRNNModel alloc] initWithDevice:device snapshot:snapshot] autorelease]];
    }
    return models;
}

NSArray<MPSRNNModel *> *RNNCopyModels(id<MTLDevice> device, NSArray<MPSRNNModel *> *models) {
    if (models.firstObject->data.device == device) return models;
    NSMutableArray *copies = [NSMutableArray arrayWithCapacity:models.count];
    for (MPSRNNModel *model in models) {
        [copies addObject:[[[MPSRNNModel alloc] initWithDevice:device snapshot:model.snapshot] autorelease]];
    }
    return copies;
}

void RNNEncodeModels(NSCoder *coder, NSArray<MPSRNNModel *> *models) {
    NSMutableArray *snapshots = [NSMutableArray arrayWithCapacity:models.count];
    for (MPSRNNModel *model in models) [snapshots addObject:model.snapshot];
    [coder encodeObject:snapshots forKey:@"recurrentLayers"];
}

RNNOutputOptions RNNDecodeOptions(NSCoder *coder) {
    return (RNNOutputOptions){[coder decodeBoolForKey:@"recurrentTemporary"], [coder decodeBoolForKey:@"recurrentAll"],
        [coder decodeIntegerForKey:@"recurrentCombination"]};
}

void RNNEncodeOptions(NSCoder *coder, RNNOutputOptions options) {
    [coder encodeBool:options.temporary forKey:@"recurrentTemporary"];
    [coder encodeBool:options.all forKey:@"recurrentAll"];
    [coder encodeInteger:options.combination forKey:@"recurrentCombination"];
}
#endif
