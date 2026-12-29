// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSRNNInternal.h"

#if __OBJC2__
static const MPSRNNMatrixId matrixIds[][16] = {
    [RNNSingleGate] = {
        MPSRNNMatrixIdSingleGateInputWeights, MPSRNNMatrixIdSingleGateRecurrentWeights,
        MPSRNNMatrixId_count, MPSRNNMatrixIdSingleGateBiasTerms,
    },
    [RNNGRU] = {
        MPSRNNMatrixIdGRUInputGateInputWeights, MPSRNNMatrixIdGRUInputGateRecurrentWeights,
        MPSRNNMatrixId_count, MPSRNNMatrixIdGRUInputGateBiasTerms,
        MPSRNNMatrixIdGRURecurrentGateInputWeights, MPSRNNMatrixIdGRURecurrentGateRecurrentWeights,
        MPSRNNMatrixId_count, MPSRNNMatrixIdGRURecurrentGateBiasTerms,
        MPSRNNMatrixIdGRUOutputGateInputWeights, MPSRNNMatrixIdGRUOutputGateRecurrentWeights,
        MPSRNNMatrixIdGRUOutputGateInputGateWeights, MPSRNNMatrixIdGRUOutputGateBiasTerms,
    },
    [RNNLSTM] = {
        MPSRNNMatrixIdLSTMInputGateInputWeights, MPSRNNMatrixIdLSTMInputGateRecurrentWeights,
        MPSRNNMatrixIdLSTMInputGateMemoryWeights, MPSRNNMatrixIdLSTMInputGateBiasTerms,
        MPSRNNMatrixIdLSTMForgetGateInputWeights, MPSRNNMatrixIdLSTMForgetGateRecurrentWeights,
        MPSRNNMatrixIdLSTMForgetGateMemoryWeights, MPSRNNMatrixIdLSTMForgetGateBiasTerms,
        MPSRNNMatrixIdLSTMMemoryGateInputWeights, MPSRNNMatrixIdLSTMMemoryGateRecurrentWeights,
        MPSRNNMatrixIdLSTMMemoryGateMemoryWeights, MPSRNNMatrixIdLSTMMemoryGateBiasTerms,
        MPSRNNMatrixIdLSTMOutputGateInputWeights, MPSRNNMatrixIdLSTMOutputGateRecurrentWeights,
        MPSRNNMatrixIdLSTMOutputGateMemoryWeights, MPSRNNMatrixIdLSTMOutputGateBiasTerms,
    },
};

typedef struct {
    NSUInteger count;
    NSUInteger slots[16];
} RNNWeightList;

static RNNWeightList weightList(MPSRNNModel *model) {
    RNNWeightList list = {0};
    NSUInteger gates = model->config.cell == RNNSingleGate ? 1 : model->config.cell + 2;
    for (NSUInteger slot = 0; slot < 4 * gates; ++slot) {
        RNNWeight w = model->config.weights[slot];
        if (w.offset == UINT32_MAX) continue;
        CNNRequire(matrixIds[model->config.cell][slot] != MPSRNNMatrixId_count && w.width == 1 && w.height == 1 &&
            w.groups == 1, @"Training weights require dense matrices or diagonal memory vectors");
        list.slots[list.count++] = slot;
    }
    return list;
}

static void validateCommand(MPSKernel *kernel, id<MTLCommandBuffer> command) {
    CNNRequire(kernel.device && kernel.device == command.device && command.status < MTLCommandBufferStatusCommitted,
        @"RNN training requires an uncommitted command buffer on the layer device");
}

static void makeWeights(MPSKernel *kernel, MPSRNNModel *model, NSMutableArray *out, MPSDataType type,
                        id<MTLCommandBuffer> command, BOOL initialized) {
    CNNRequire(out != nil && (type == MPSDataTypeFloat32 || type == MPSDataTypeFloat16),
        @"RNN weight matrices require a mutable array and Float16 or Float32 data");
    if (command) validateCommand(kernel, command);
    RNNWeightList list = weightList(model);
    NSUInteger rows = model->config.output;
    const float *initial = model->initial.bytes;
    NSMutableArray *matrices = [NSMutableArray arrayWithCapacity:list.count];
    for (NSUInteger i = 0; i < list.count; ++i) {
        RNNWeight w = model->config.weights[list.slots[i]];
        MPSMatrixDescriptor *desc = RNNMatrixDescriptor(rows, w.columns, type);
        MPSMatrix *matrix = command ? [MPSTemporaryMatrix temporaryMatrixWithCommandBuffer:command matrixDescriptor:desc] :
            [[[MPSMatrix alloc] initWithDevice:kernel.device descriptor:desc] autorelease];
        if (command) {
            MPSMatrixBinding bind = RNNBind(kernel, command, matrix, MTLOriginMake(0, 0, 0), rows, w.columns, 0);
            RNNTransfer(kernel, command, bind, bind.buffer, rows, w.columns, 0, w.columns, RNNZeroMatrix);
        } else {
            uint8_t *base = matrix.data.contents;
            memset(base, 0, MPSMatrixStorageLength(desc));
            if (initialized) {
                for (NSUInteger row = 0; row < rows; ++row) {
                    const float *values = initial + w.offset + row * w.columns;
                    if (type == MPSDataTypeFloat32) {
                        memcpy(base + row * desc.rowBytes, values, w.columns * sizeof(float));
                    } else {
                        _Float16 *dest = (_Float16 *)(base + row * desc.rowBytes);
                        for (NSUInteger col = 0; col < w.columns; ++col) dest[col] = (_Float16)values[col];
                    }
                }
            }
        }
        [matrices addObject:matrix];
    }
    [out addObjectsFromArray:matrices];
}

static void bindWeights(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSRNNModel *model, RNNWeightList list,
                        NSArray<MPSMatrix *> *matrices, MPSMatrixBinding *bindings, BOOL gradient) {
    CNNRequire(matrices && matrices.count == list.count, @"The RNN weights do not match the layer's matrix list");
    for (NSUInteger i = 0; i < list.count; ++i) {
        RNNWeight w = model->config.weights[list.slots[i]];
        MPSMatrix *matrix = matrices[i];
        CNNRequire((gradient || matrix.dataType == model->weightType) && matrix.rows == model->config.output &&
            matrix.columns == w.columns, @"An RNN weight matrix has an unexpected layout or data type");
        bindings[i] = RNNBind(kernel, command, matrix, MTLOriginMake(0, 0, 0), model->config.output, w.columns, 0);
        if (gradient) {
            for (NSUInteger j = 0; j < i; ++j) {
                CNNRequire(MPSMatrixDisjoint(bindings[i], bindings[j], 0, 1), @"RNN weight gradients must be disjoint");
            }
        }
    }
}

static id<MTLBuffer> packWeights(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSRNNModel *model,
                                 RNNWeightList list, const MPSMatrixBinding *bindings) {
    if (!list.count) return model->data;
    id<MTLBuffer> packed = RNNBuffer(kernel.device, model->config.count);
    // Keep channel-specific neuron slopes outside the trainable matrix list.
    for (NSUInteger gate = 0; gate < 4; ++gate) {
        NSUInteger start = model->config.slopes[gate];
        if (start == UINT32_MAX) continue;
        id<MTLBlitCommandEncoder> blit = [command blitCommandEncoder];
        CNNRequire(blit != nil, @"Could not encode the RNN activation parameters");
        NSUInteger offset = start * sizeof(float);
        [blit copyFromBuffer:model->data sourceOffset:offset toBuffer:packed destinationOffset:offset
            size:model->config.output * sizeof(float)];
        [blit endEncoding];
        MPSImageKeepAlive(command, @[model->data, packed]);
    }
    for (NSUInteger i = 0; i < list.count; ++i) {
        RNNWeight w = model->config.weights[list.slots[i]];
        RNNTransfer(kernel, command, bindings[i], packed, model->config.output, w.columns,
            w.offset, w.columns, RNNLoadMatrix);
    }
    return packed;
}

static void consumeMatrices(NSArray *first, NSArray *second, NSArray *third) {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (NSArray *list in @[first ?: @[], second ?: @[], third ?: @[]]) {
        for (MPSMatrix *matrix in list) {
            if (![seen containsObject:matrix]) {
                [matrix mpsConsumeRead];
                [seen addObject:matrix];
            }
        }
    }
}

static void gradientSequence(MPSRNNMatrixTrainingLayer *kernel, id<MTLCommandBuffer> command, MPSRNNModel *model,
    NSArray<MPSMatrix *> *sources, const NSUInteger *sourceOffsets, NSArray<MPSMatrix *> *incoming,
    const NSUInteger *incomingOffsets, NSArray<MPSMatrix *> *destinations, const NSUInteger *destinationOffsets,
    NSArray<MPSMatrix *> *gradients, NSArray<MPSRNNMatrixTrainingState *> *records, MPSRNNRecurrentMatrixState *initial,
    NSMutableArray<MPSRNNRecurrentMatrixState *> *states, NSArray<MPSMatrix *> *weights, RNNOutputOptions options) {
    NSUInteger steps = sources.count;
    CNNRequire(incoming.count == steps && records.count == steps && (!destinations || destinations.count == steps),
        @"RNN gradients require matching forward source, gradient and training-state sequences");
    if (!steps) return;
    RNNWeightList list = weightList(model);
    MPSMatrixBinding inputWeights[16], outputWeights[16];
    bindWeights(kernel, command, model, list, weights, inputWeights, NO);
    if (gradients) bindWeights(kernel, command, model, list, gradients, outputWeights, YES);
    NSUInteger in = model->config.input, out = model->config.output;
    RNNStep first = [records.firstObject mpsStep];
    RNNGeometry geometry = {1, 1, first.sites};
    NSUInteger plane = MPSCheckedMultiply(first.sites, out);
    if (initial) [initial mpsCheckCommandBuffer:command];
    NSUInteger bindingBytes = MPSCheckedMultiply(MPSCheckedMultiply(2, steps), sizeof(MPSMatrixBinding));
    NSMutableData *sourceData = [NSMutableData dataWithLength:bindingBytes];
    MPSMatrixBinding *sourceBindings = sourceData.mutableBytes;
    for (NSUInteger t = 0; t < steps; ++t) {
        MPSRNNMatrixTrainingState *record = records[t];
        [record mpsCheckCommandBuffer:command];
        RNNStep step = record.mpsStep;
        CNNRequire([record mpsModel] == model && (!record.isTemporary || record.readCount) &&
            step.sites == first.sites && step.active == sources[t].rows && incoming[t].rows == step.active,
            @"RNN training states do not match the forward sequence");
        sourceBindings[t] = RNNBind(kernel, command, sources[t], MTLOriginMake(0, 0, 0), step.active, in,
            sourceOffsets ? sourceOffsets[t] : 0);
        sourceBindings[steps + t] = RNNBind(kernel, command, incoming[t], MTLOriginMake(0, 0, 0), step.active, out,
            incomingOffsets ? incomingOffsets[t] : 0);
    }
    for (NSUInteger t = 0; t < destinations.count; ++t) {
        MPSMatrixBinding dst = RNNBind(kernel, command, destinations[t], MTLOriginMake(0, 0, 0), sources[t].rows, in,
            destinationOffsets ? destinationOffsets[t] : 0);
        RNNRequireDisjoint(dst, sourceBindings, 2 * steps);
    }
    id<MTLBuffer> packedWeights = packWeights(kernel, command, model, list, inputWeights);
    id<MTLBuffer> weightDeltas = gradients && list.count ? RNNBuffer(kernel.device, model->config.count) : nil;
    id<MTLBuffer> carry = RNNLoadState(kernel, command, initial, 0, model, geometry, NO);
    id<MTLBuffer> dx = RNNBuffer(kernel.device, MPSCheckedMultiply(first.sites, in));
    id<MTLBuffer> delta = RNNBuffer(kernel.device, MPSCheckedMultiply(plane, 5));
    id<MTLBuffer> dy = RNNBuffer(kernel.device, plane);
    id<MTLBuffer> x = weightDeltas ? RNNBuffer(kernel.device, MPSCheckedMultiply(first.sites, in)) : nil;
    NSUInteger carrySize = MPSCheckedMultiply(plane, model->config.cell == RNNLSTM ? 2 : 1);
    id<MTLBuffer> result = RNNBuffer(kernel.device, carrySize);
    NSMutableArray *intermediate = states ? [NSMutableArray array] : nil;
    for (NSUInteger i = steps; i > 0; --i) {
        NSUInteger t = i - 1;
        MPSRNNMatrixTrainingState *record = records[t];
        RNNStep p = record.mpsStep;
        p.carry = carry != nil;
        id<MTLBuffer> tape = (id<MTLBuffer>)[record resourceAtIndex:0 allocateMemory:YES];
        id<MTLBuffer> old = [record mpsPrevious] ?: tape;
        MPSMatrixBinding src = RNNBind(kernel, command, incoming[t], MTLOriginMake(0, 0, 0), p.active, out,
            incomingOffsets ? incomingOffsets[t] : 0);
        RNNTransfer(kernel, command, src, dy, p.active, out, 0, out, RNNLoadMatrix);
        RNNDispatch(kernel, command, @"rnnBackStart", &p, sizeof(p),
            @[model->parameters, packedWeights, tape, dy, carry ?: result, delta], p.active * out);
        if (model->config.cell != RNNSingleGate) {
            RNNDispatch(kernel, command, @"rnnBackGates", &p, sizeof(p),
                @[model->parameters, packedWeights, tape, old, dy, carry ?: result, delta], p.active * out);
        }
        RNNDispatch(kernel, command, @"rnnBackPropagate", &p, sizeof(p),
            @[model->parameters, packedWeights, tape, dy, carry ?: result, delta, result, dx], MAX(plane, p.active * in));
        if (destinations) {
            MPSMatrixBinding dst = RNNBind(kernel, command, destinations[t], MTLOriginMake(0, 0, 0), p.active, in,
                destinationOffsets ? destinationOffsets[t] : 0);
            RNNTransfer(kernel, command, dst, dx, p.active, in, 0, in, RNNStoreMatrix);
        }
        if (weightDeltas) {
            MPSMatrixBinding forward = RNNBind(kernel, command, sources[t], MTLOriginMake(0, 0, 0), p.active, in,
                sourceOffsets ? sourceOffsets[t] : 0);
            RNNTransfer(kernel, command, forward, x, p.active, in, 0, in, RNNLoadMatrix);
            p.carry = i != steps;
            RNNDispatch(kernel, command, @"rnnBackWeights", &p, sizeof(p),
                @[model->parameters, x, old, tape, delta, weightDeltas], model->config.count);
        }
        if (states && (options.all || t == 0)) {
            MPSState *state = RNNState(kernel, command, @[model], geometry, NO, options.temporary);
            RNNStoreState(kernel, command, state, 0, model, geometry, NO, result);
            [intermediate addObject:state];
        }
        CNNConsumeState(record);
        id<MTLBuffer> spare = carry;
        carry = result;
        result = spare ?: RNNBuffer(kernel.device, carrySize);
    }
    if (weightDeltas) {
        for (NSUInteger i = 0; i < list.count; ++i) {
            RNNWeight w = model->config.weights[list.slots[i]];
            RNNTransfer(kernel, command, outputWeights[i], weightDeltas, out, w.columns, w.offset, w.columns,
                kernel.accumulateWeightGradients ? RNNAddMatrix : RNNStoreMatrix);
        }
    }
    // GUESS: Intermediate gradient states are returned in forward time order.
    [states addObjectsFromArray:[[intermediate reverseObjectEnumerator] allObjects]];
    consumeMatrices(sources, incoming, weights);
    CNNConsumeState(initial);
}
#endif

@implementation MPSRNNMatrixTrainingLayer {
#if __OBJC2__
    MPSRNNModel *_model;
    RNNOutputOptions _output;
    BOOL _trainingTemporary, _accumulate;
#endif
}

#if __OBJC2__
- (NSUInteger)inputFeatureChannels { return _model->config.input; }
- (NSUInteger)outputFeatureChannels { return _model->config.output; }
- (BOOL)storeAllIntermediateStates { return _output.all; }
- (void)setStoreAllIntermediateStates:(BOOL)value { _output.all = value; }
- (BOOL)recurrentOutputIsTemporary { return _output.temporary; }
- (void)setRecurrentOutputIsTemporary:(BOOL)value { _output.temporary = value; }
- (BOOL)trainingStateIsTemporary { return _trainingTemporary; }
- (void)setTrainingStateIsTemporary:(BOOL)value { _trainingTemporary = value; }
- (BOOL)accumulateWeightGradients { return _accumulate; }
- (void)setAccumulateWeightGradients:(BOOL)value { _accumulate = value; }
#else
MPS_MATRIX_UNAVAILABLE_GETTER(NSUInteger, inputFeatureChannels)
MPS_MATRIX_UNAVAILABLE_GETTER(NSUInteger, outputFeatureChannels)
MPS_MATRIX_UNAVAILABLE_PROPERTY(BOOL, storeAllIntermediateStates, setStoreAllIntermediateStates)
MPS_MATRIX_UNAVAILABLE_PROPERTY(BOOL, recurrentOutputIsTemporary, setRecurrentOutputIsTemporary)
MPS_MATRIX_UNAVAILABLE_PROPERTY(BOOL, trainingStateIsTemporary, setTrainingStateIsTemporary)
MPS_MATRIX_UNAVAILABLE_PROPERTY(BOOL, accumulateWeightGradients, setAccumulateWeightGradients)
#endif

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    return nil;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device rnnDescriptor:(const MPSRNNDescriptor *)descriptor
    trainableWeights:(NSMutableArray<MPSMatrix *> *)weights {
#if __OBJC2__
    if ((self = [super initWithDevice:device])) {
        @try {
            CNNRequire(weights && !weights.count, @"RNN training initialization requires an empty weights array");
            _model = [[MPSRNNModel alloc] initWithDevice:device descriptor:descriptor image:NO];
            if (!_model) { [self release]; return nil; }
            self.label = _model->sourceLabel;
            makeWeights(self, _model, weights, _model->weightType, nil, YES);
        } @catch (id exception) {
            [self release];
            @throw;
        }
    }
    return self;
#else
    [self release];
    return nil;
#endif
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
#if __OBJC2__
    if ((self = [super initWithCoder:coder device:device])) {
        @try {
            NSArray *models = RNNDecodeModels(device, coder);
            CNNRequire(models.count == 1, @"RNN training requires a single recurrent layer");
            _model = [models.firstObject retain];
            weightList(_model);
            _output = RNNDecodeOptions(coder);
            _trainingTemporary = [coder decodeBoolForKey:@"trainingTemporary"];
            _accumulate = [coder decodeBoolForKey:@"accumulateWeights"];
        } @catch (id exception) {
            [self release];
            @throw;
        }
    }
    return self;
#else
    [self release];
    return nil;
#endif
}

#if __OBJC2__
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    RNNEncodeModels(coder, @[_model]);
    RNNEncodeOptions(coder, _output);
    [coder encodeBool:_trainingTemporary forKey:@"trainingTemporary"];
    [coder encodeBool:_accumulate forKey:@"accumulateWeights"];
}

- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device model:(MPSRNNModel *)model {
    if ((self = [super initWithDevice:device])) {
        @try { _model = [RNNCopyModels(device, @[model]).firstObject retain]; }
        @catch (id exception) { [self release]; @throw; }
    }
    return self;
}

- (void)dealloc {
    [_model release];
    [super dealloc];
}
#endif

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
#if __OBJC2__
    MPSRNNMatrixTrainingLayer *copy = [[[self class] allocWithZone:zone] mpsInitWithDevice:device ?: self.device model:_model];
    if (copy) {
        copy->_output = _output;
        copy->_trainingTemporary = _trainingTemporary;
        copy->_accumulate = _accumulate;
        copy.label = self.label;
        copy.options = self.options;
    }
    return copy;
#else
    return nil;
#endif
}

- (void)createWeightGradientMatrices:(NSMutableArray<MPSMatrix *> *)out dataType:(MPSDataType)type {
#if __OBJC2__
    makeWeights(self, _model, out, type, nil, NO);
#else
    RNNRequiresDevice();
#endif
}

- (void)createTemporaryWeightGradientMatrices:(NSMutableArray<MPSMatrix *> *)out dataType:(MPSDataType)type
    commandBuffer:(id<MTLCommandBuffer>)command {
#if __OBJC2__
    validateCommand(self, command);
    makeWeights(self, _model, out, type, command, NO);
#else
    RNNRequiresDevice();
#endif
}

- (void)createWeightMatrices:(NSMutableArray<MPSMatrix *> *)out {
#if __OBJC2__
    makeWeights(self, _model, out, _model->weightType, nil, NO);
#else
    RNNRequiresDevice();
#endif
}

- (void)encodeCopyWeightsToCommandBuffer:(id<MTLCommandBuffer>)command weights:(NSArray<MPSMatrix *> *)weights
    matrixId:(MPSRNNMatrixId)matrixId matrix:(MPSMatrix *)matrix copyFromWeightsToMatrix:(BOOL)export
    matrixOffset:(MTLOrigin)offset {
#if __OBJC2__
    validateCommand(self, command);
    RNNWeightList list = weightList(_model);
    MPSMatrixBinding bindings[16];
    bindWeights(self, command, _model, list, weights, bindings, YES);
    for (NSUInteger i = 0; i < list.count; ++i) {
        NSUInteger slot = list.slots[i];
        if (matrixIds[_model->config.cell][slot] != matrixId) continue;
        RNNWeight w = _model->config.weights[slot];
        NSUInteger rows = self.outputFeatureChannels;
        // GUESS: Standard copies address columns by x, rows by y and store bias as a column.
        MPSMatrixBinding external = RNNBind(self, command, matrix, MTLOriginMake(offset.y, offset.x, offset.z), rows, w.columns, 0);
        id<MTLBuffer> packed = RNNBuffer(self.device, MPSCheckedMultiply(rows, w.columns));
        RNNTransfer(self, command, export ? bindings[i] : external, packed, rows, w.columns, 0, w.columns, RNNLoadMatrix);
        RNNTransfer(self, command, export ? external : bindings[i], packed, rows, w.columns, 0, w.columns, RNNStoreMatrix);
        [(export ? weights[i] : matrix) mpsConsumeRead];
        return;
    }
    [NSException raise:NSInvalidArgumentException format:@"RNN weight matrix %lu is absent", (unsigned long)matrixId];
#else
    RNNRequiresDevice();
#endif
}

- (void)encodeForwardSequenceToCommandBuffer:(id<MTLCommandBuffer>)command sourceMatrices:(NSArray<MPSMatrix *> *)sources
    sourceOffsets:(NSUInteger *)sourceOffsets destinationMatrices:(NSArray<MPSMatrix *> *)destinations
    destinationOffsets:(NSUInteger *)destinationOffsets trainingStates:(NSMutableArray<MPSRNNMatrixTrainingState *> *)training
    recurrentInputState:(MPSRNNRecurrentMatrixState *)initial recurrentOutputStates:(NSMutableArray<MPSRNNRecurrentMatrixState *> *)outputs
    weights:(NSArray<MPSMatrix *> *)weights {
#if __OBJC2__
    validateCommand(self, command);
    CNNRequire(training != nil, @"An RNN training forward pass requires an array for the training states");
    RNNWeightList list = weightList(_model);
    MPSMatrixBinding bindings[16];
    bindWeights(self, command, _model, list, weights, bindings, NO);
    id<MTLBuffer> packed = packWeights(self, command, _model, list, bindings);
    RNNEncodeMatrices(self, command, @[_model], sources, sourceOffsets, destinations, destinationOffsets,
        initial, outputs, _output, packed, training, _trainingTemporary);
    if (sources.count) consumeMatrices(weights, nil, nil);
#else
    RNNRequiresDevice();
#endif
}

- (void)encodeForwardSequenceToCommandBuffer:(id<MTLCommandBuffer>)command sourceMatrices:(NSArray<MPSMatrix *> *)sources
    destinationMatrices:(NSArray<MPSMatrix *> *)destinations trainingStates:(NSMutableArray<MPSRNNMatrixTrainingState *> *)training
    weights:(NSArray<MPSMatrix *> *)weights {
    [self encodeForwardSequenceToCommandBuffer:command sourceMatrices:sources sourceOffsets:NULL destinationMatrices:destinations
        destinationOffsets:NULL trainingStates:training recurrentInputState:nil recurrentOutputStates:nil weights:weights];
}

- (void)encodeGradientSequenceToCommandBuffer:(id<MTLCommandBuffer>)command forwardSources:(NSArray<MPSMatrix *> *)sources
    forwardSourceOffsets:(NSUInteger *)sourceOffsets sourceGradients:(NSArray<MPSMatrix *> *)incoming
    sourceGradientOffsets:(NSUInteger *)incomingOffsets destinationGradients:(NSArray<MPSMatrix *> *)destinations
    destinationOffsets:(NSUInteger *)destinationOffsets weightGradients:(NSArray<MPSMatrix *> *)gradients
    trainingStates:(NSArray<MPSRNNMatrixTrainingState *> *)training recurrentInputState:(MPSRNNRecurrentMatrixState *)initial
    recurrentOutputStates:(NSMutableArray<MPSRNNRecurrentMatrixState *> *)outputs weights:(NSArray<MPSMatrix *> *)weights {
#if __OBJC2__
    validateCommand(self, command);
    gradientSequence(self, command, _model, sources, sourceOffsets, incoming, incomingOffsets, destinations, destinationOffsets,
        gradients, training, initial, outputs, weights, _output);
#else
    RNNRequiresDevice();
#endif
}

- (void)encodeGradientSequenceToCommandBuffer:(id<MTLCommandBuffer>)command forwardSources:(NSArray<MPSMatrix *> *)sources
    sourceGradients:(NSArray<MPSMatrix *> *)incoming destinationGradients:(NSArray<MPSMatrix *> *)destinations
    weightGradients:(NSArray<MPSMatrix *> *)gradients trainingStates:(NSArray<MPSRNNMatrixTrainingState *> *)training
    weights:(NSArray<MPSMatrix *> *)weights {
    [self encodeGradientSequenceToCommandBuffer:command forwardSources:sources forwardSourceOffsets:NULL
        sourceGradients:incoming sourceGradientOffsets:NULL destinationGradients:destinations destinationOffsets:NULL
        weightGradients:gradients trainingStates:training recurrentInputState:nil recurrentOutputStates:nil weights:weights];
}
@end
