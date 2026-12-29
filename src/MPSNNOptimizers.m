// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSNNOptimizers.h>
#import "MPSCNNInternal.h"
#import "MPSMatrixInternal.h"
#import "MPSNNOptimizerTypes.h"

#if __OBJC2__
#include <float.h>
#include <math.h>

static NSString *const optimizerSource = @
#include "mps/nn-optimizer.metal.inc"
;

typedef struct {
    id<MTLBuffer> buffer;
    NSUInteger offset, rowBytes, matrixBytes, columns, rows, matrices;
    MPSDataType type;
} OptimizerTensor;

typedef struct {
    OptimizerTensor tensor[6];
    BOOL copyValues;
} OptimizerUpdate;

@implementation MPSNNOptimizerDescriptor

- (instancetype)init {
    return [self initWithLearningRate:0.001f gradientRescale:1 regularizationType:MPSNNRegularizationTypeNone
                   regularizationScale:0];
}

- (instancetype)initWithLearningRate:(float)rate gradientRescale:(float)rescale
    regularizationType:(MPSNNRegularizationType)type regularizationScale:(float)penalty {
    // QUIRK: the unused clipping range is -1 to 1. Observed on macOS 27.3, arm64 (tier 2). Test: mps_graph.
    return [self initWithLearningRate:rate gradientRescale:rescale applyGradientClipping:NO
                   gradientClipMax:1 gradientClipMin:-1 regularizationType:type regularizationScale:penalty];
}

- (instancetype)initWithLearningRate:(float)rate gradientRescale:(float)rescale applyGradientClipping:(BOOL)clip
    gradientClipMax:(float)maximum gradientClipMin:(float)minimum
    regularizationType:(MPSNNRegularizationType)type regularizationScale:(float)penalty {
    if ((self = [super init])) {
        _learningRate = rate;
        _gradientRescale = rescale;
        _applyGradientClipping = clip;
        _gradientClipMax = maximum;
        _gradientClipMin = minimum;
        _regularizationType = type;
        _regularizationScale = penalty;
    }
    return self;
}

+ (instancetype)optimizerDescriptorWithLearningRate:(float)rate gradientRescale:(float)rescale
    regularizationType:(MPSNNRegularizationType)type regularizationScale:(float)penalty {
    return [[[self alloc] initWithLearningRate:rate gradientRescale:rescale regularizationType:type
                          regularizationScale:penalty] autorelease];
}

+ (instancetype)optimizerDescriptorWithLearningRate:(float)rate gradientRescale:(float)rescale applyGradientClipping:(BOOL)clip
    gradientClipMax:(float)maximum gradientClipMin:(float)minimum
    regularizationType:(MPSNNRegularizationType)type regularizationScale:(float)penalty {
    return [[[self alloc] initWithLearningRate:rate gradientRescale:rescale applyGradientClipping:clip
                          gradientClipMax:maximum gradientClipMin:minimum
                          regularizationType:type regularizationScale:penalty] autorelease];
}
@end

@interface MPSNNOptimizer ()
- (instancetype)mpsInitOptimizer:(id<MTLDevice>)device descriptor:(MPSNNOptimizerDescriptor *)descriptor
    kind:(uint32_t)kind first:(double)first second:(double)second epsilon:(float)epsilon
    nesterov:(BOOL)nesterov step:(NSUInteger)step;
- (void)mpsOptimize:(id<MTLCommandBuffer>)cb updates:(const OptimizerUpdate *)updates count:(NSUInteger)count;
- (void)mpsOptimizeObjects:(id<MTLCommandBuffer>)cb gradient:(id)gradient values:(id)values
    result:(id)result momentum:(id)momentum velocity:(id)velocity maximum:(id)maximum;
- (void)mpsOptimizeStates:(id<MTLCommandBuffer>)cb gradient:(MPSState *)gradient values:(MPSState *)values
    result:(MPSState *)result momentum:(NSArray *)momentum velocity:(NSArray *)velocity maximum:(NSArray *)maximum;
- (double)mpsFirst;
- (double)mpsSecond;
- (float)mpsEpsilon;
- (BOOL)mpsNesterov;
- (NSUInteger)mpsStep;
- (void)mpsSetStep:(NSUInteger)value;
@end

static OptimizerTensor vectorTensor(MPSVector *vector) {
    return (OptimizerTensor){vector.data, vector.offset, 0, vector.vectorBytes,
        vector.length, 1, vector.vectors, vector.dataType};
}

static OptimizerTensor objectTensor(id object, id<MTLCommandBuffer> cb) {
    [object mpsCheckCommandBuffer:cb];
    if ([object isKindOfClass:[MPSMatrix class]]) {
        MPSMatrix *matrix = object;
        return (OptimizerTensor){matrix.data, matrix.offset, matrix.rowBytes, matrix.matrixBytes,
            matrix.columns, matrix.rows, matrix.matrices, matrix.dataType};
    }
    return vectorTensor(object);
}

static OptimizerTensor stateTensor(id<MTLBuffer> buffer, NSUInteger offset, NSUInteger length) {
    return (OptimizerTensor){buffer, offset, 0, 0, length, 1, 1, MPSDataTypeFloat32};
}

static void consumeOptimizerInputs(id const *objects, NSUInteger count, id destination) {
    for (NSUInteger i = 0; i < count; ++i) {
        if (objects[i] && objects[i] != destination) {
            NSUInteger earlier = 0;
            while (earlier < i && objects[earlier] != objects[i])
                ++earlier;
            if (earlier == i)
                [objects[i] mpsConsumeRead];
        }
    }
}

@implementation MPSNNOptimizer {
    MPSNNOptimizerPass _settings;
    double _first, _second;
    NSUInteger _step;
}

- (instancetype)mpsInitOptimizer:(id<MTLDevice>)device descriptor:(MPSNNOptimizerDescriptor *)descriptor
    kind:(uint32_t)kind first:(double)first second:(double)second epsilon:(float)epsilon
    nesterov:(BOOL)nesterov step:(NSUInteger)step {
    if ((self = [super initWithDevice:device])) {
        _settings.kind = kind;
        _settings.rate = descriptor.learningRate;
        _settings.rescale = descriptor.gradientRescale;
        _settings.clip = descriptor.applyGradientClipping;
        _settings.minimum = descriptor.gradientClipMin;
        _settings.maximum = descriptor.gradientClipMax;
        _settings.regularization = (uint32_t)descriptor.regularizationType;
        _settings.penalty = descriptor.regularizationScale;
        _settings.first = (float)first;
        _settings.second = (float)second;
        _settings.epsilon = epsilon;
        _settings.nesterov = nesterov;
        _first = first;
        _second = second;
        _step = step;
    }
    return self;
}

- (float)learningRate { @synchronized (self) { return _settings.rate; } }
- (void)setLearningRate:(float)value { @synchronized (self) { _settings.rate = value; } }
- (float)gradientRescale { return _settings.rescale; }
- (BOOL)applyGradientClipping { @synchronized (self) { return _settings.clip != 0; } }
- (void)setApplyGradientClipping:(BOOL)value { @synchronized (self) { _settings.clip = value; } }
- (float)gradientClipMin { return _settings.minimum; }
- (float)gradientClipMax { return _settings.maximum; }
- (MPSNNRegularizationType)regularizationType { return _settings.regularization; }
- (float)regularizationScale { return _settings.penalty; }
- (double)mpsFirst { return _first; }
- (double)mpsSecond { return _second; }
- (float)mpsEpsilon { return _settings.epsilon; }
- (BOOL)mpsNesterov { return _settings.nesterov != 0; }
- (NSUInteger)mpsStep { @synchronized (self) { return _step; } }
- (void)mpsSetStep:(NSUInteger)value { @synchronized (self) { _step = value; } }

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        // A keyed archive of the optimizer parameters (Darling's format).
        _settings.kind = [coder decodeInt32ForKey:@"kind"];
        _settings.rate = [coder decodeFloatForKey:@"rate"];
        _settings.rescale = [coder decodeFloatForKey:@"rescale"];
        _settings.clip = [coder decodeBoolForKey:@"clip"];
        _settings.minimum = [coder decodeFloatForKey:@"min"];
        _settings.maximum = [coder decodeFloatForKey:@"max"];
        _settings.regularization = [coder decodeInt32ForKey:@"regularization"];
        _settings.penalty = [coder decodeFloatForKey:@"penalty"];
        _settings.nesterov = [coder decodeBoolForKey:@"nesterov"];
        _settings.epsilon = [coder decodeFloatForKey:@"epsilon"];
        _first = [coder decodeDoubleForKey:@"first"];
        _second = [coder decodeDoubleForKey:@"second"];
        _settings.first = (float)_first;
        _settings.second = (float)_second;
        _step = (NSUInteger)[coder decodeInt64ForKey:@"step"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt32:_settings.kind forKey:@"kind"];
    [coder encodeFloat:_settings.rate forKey:@"rate"];
    [coder encodeFloat:_settings.rescale forKey:@"rescale"];
    [coder encodeBool:_settings.clip forKey:@"clip"];
    [coder encodeFloat:_settings.minimum forKey:@"min"];
    [coder encodeFloat:_settings.maximum forKey:@"max"];
    [coder encodeInt32:_settings.regularization forKey:@"regularization"];
    [coder encodeFloat:_settings.penalty forKey:@"penalty"];
    [coder encodeBool:_settings.nesterov forKey:@"nesterov"];
    [coder encodeFloat:_settings.epsilon forKey:@"epsilon"];
    [coder encodeDouble:_first forKey:@"first"];
    [coder encodeDouble:_second forKey:@"second"];
    [coder encodeInt64:(int64_t)self.mpsStep forKey:@"step"];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSNNOptimizerDescriptor *descriptor = [MPSNNOptimizerDescriptor optimizerDescriptorWithLearningRate:self.learningRate
        gradientRescale:self.gradientRescale applyGradientClipping:self.applyGradientClipping
        gradientClipMax:self.gradientClipMax gradientClipMin:self.gradientClipMin
        regularizationType:self.regularizationType regularizationScale:self.regularizationScale];
    MPSNNOptimizer *copy = [[[self class] allocWithZone:zone] mpsInitOptimizer:device ?: self.device descriptor:descriptor
        kind:_settings.kind first:_first second:_second epsilon:_settings.epsilon nesterov:_settings.nesterov step:self.mpsStep];
    copy.options = self.options;
    copy.label = self.label;
    return copy;
}

static MPSNNOptimizerPass optimizerPass(MPSNNOptimizerPass params, const OptimizerUpdate *update, id<MTLDevice> device) {
    const OptimizerTensor *tensors = update->tensor;
    OptimizerTensor values = tensors[1];
    CNNRequire(values.columns && values.rows && values.matrices, @"An optimizer requires nonempty values");
    params.columns = CNNSize(values.columns);
    params.rows = CNNSize(values.rows);
    params.matrices = CNNSize(values.matrices);
    params.copyValues = update->copyValues;
    NSUInteger starts[6] = {0}, ends[6] = {0};
    for (NSUInteger i = 0; i < 6; ++i) {
        OptimizerTensor t = tensors[i];
        if (!t.buffer) {
            BOOL optional = i == 5 || (i == 3 && params.kind != 2) ||
                (i == 4 && params.kind == 0) || (params.copyValues && i != 1 && i != 2);
            CNNRequire(optional, @"An optimizer input buffer is missing");
            continue;
        }
        CNNRequire(t.buffer.device == device && t.columns == values.columns && t.rows == values.rows &&
            t.matrices == values.matrices, @"Optimizer buffers must have identical logical dimensions and device");
        CNNRequire(t.type == MPSDataTypeFloat32 || t.type == MPSDataTypeFloat16,
            @"Optimizers require Float16 or Float32 buffers");
        NSUInteger width = MPSCheckedMultiply(t.columns, (t.type & 65535) / 8);
        NSUInteger rowSpan = MPSCheckedAdd(MPSCheckedMultiply(t.rows - 1, t.rowBytes), width);
        NSUInteger length = MPSCheckedAdd(MPSCheckedMultiply(t.matrices - 1, t.matrixBytes), rowSpan);
        CNNRequire(t.offset <= t.buffer.length && length <= t.buffer.length - t.offset &&
            t.offset + length <= INT32_MAX / 8, @"Optimizer buffer range is too large");
        starts[i] = t.offset;
        ends[i] = t.offset + length;
        for (NSUInteger j = 0; j < i; ++j) {
            if (i < 2 || t.buffer != tensors[j].buffer || ends[i] <= starts[j] || ends[j] <= starts[i])
                continue;
            BOOL inPlace = i == 2 && j == 1 && t.offset == values.offset && t.rowBytes == values.rowBytes &&
                t.matrixBytes == values.matrixBytes && t.type == values.type;
            CNNRequire(inPlace, @"An optimizer output overlaps an input or accumulator");
        }
        params.layout[i] = (MPSNNOptimizerLayout){CNNSize(t.offset), CNNSize(t.rowBytes), CNNSize(t.matrixBytes), (uint32_t)t.type};
    }
    return params;
}

- (void)mpsOptimize:(id<MTLCommandBuffer>)cb updates:(const OptimizerUpdate *)updates count:(NSUInteger)count {
    CNNRequire(cb.device == self.device && count && count <= 2, @"Invalid optimizer command buffer or update count");
    @synchronized (self) {
        MPSNNOptimizerPass settings = _settings;
        CNNRequire(settings.kind <= 2 && settings.regularization <= 2 &&
            (!settings.clip || settings.minimum <= settings.maximum) &&
            (settings.kind == 0 || (settings.epsilon > 0 && _first >= 0 && _first < 1)) &&
            (settings.kind != 2 || (_second >= 0 && _second < 1 && _step < NSUIntegerMax)),
            @"Invalid optimizer parameters");
        if (settings.kind == 2) {
            // QUIRK: one encode advances the Adam time step once. Undocumented; observed on macOS 27.3, arm64 (tier 2).
            // Test: mps_graph. Two parameter groups advance it once as well (GUESS).
            double step = (double)(_step + 1);
            settings.rate = (float)(settings.rate * sqrt(1 - pow(_second, step)) / (1 - pow(_first, step)));
        }
        MPSNNOptimizerPass passes[2];
        for (NSUInteger i = 0; i < count; ++i)
            passes[i] = optimizerPass(settings, &updates[i], self.device);
        id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(self.device, optimizerSource, @"nnOptimizer") autorelease];
        for (NSUInteger i = 0; i < count; ++i) {
            MPSNNOptimizerPass p = passes[i];
            MTLSize grid = MTLSizeMake(p.columns, p.rows, p.matrices);
            MTLSize group = MTLSizeMake(MAX(pipeline.threadExecutionWidth, 1), 1, 1);
            id<MTLBuffer> indirect = MPSPreparePredicateDispatch(cb, grid, group);
            NSMutableArray *resources = [NSMutableArray arrayWithObject:pipeline];
            id<MTLComputeCommandEncoder> encoder = [cb computeCommandEncoder];
            CNNRequire(encoder != nil, @"Could not open an optimizer compute encoder");
            encoder.label = self.label;
            [encoder setComputePipelineState:pipeline];
            [encoder setBytes:&p length:sizeof(p) atIndex:0];
            for (NSUInteger j = 0; j < 6; ++j) {
                id<MTLBuffer> buffer = updates[i].tensor[j].buffer ?: updates[i].tensor[1].buffer;
                [resources addObject:buffer];
                [encoder setBuffer:buffer offset:0 atIndex:j + 1];
            }
            MPSDispatchThreads(encoder, grid, group, indirect);
            [encoder endEncoding];
            MPSImageKeepAlive(cb, resources);
        }
        if (settings.kind == 2)
            ++_step;
    }
}

- (void)mpsOptimizeObjects:(id<MTLCommandBuffer>)cb gradient:(id)gradient values:(id)values
    result:(id)result momentum:(id)momentum velocity:(id)velocity maximum:(id)maximum {
    OptimizerUpdate update = {{objectTensor(gradient, cb), objectTensor(values, cb), objectTensor(result, cb),
        objectTensor(momentum, cb), objectTensor(velocity, cb), objectTensor(maximum, cb)}, NO};
    [self mpsOptimize:cb updates:&update count:1];
    id inputs[] = {gradient, values, momentum, velocity, maximum};
    consumeOptimizerInputs(inputs, sizeof(inputs) / sizeof(*inputs), result);
}

- (void)mpsOptimizeStates:(id<MTLCommandBuffer>)cb gradient:(MPSState *)gradient values:(MPSState *)values
    result:(MPSState *)result momentum:(NSArray<MPSVector *> *)momentum velocity:(NSArray<MPSVector *> *)velocity
    maximum:(NSArray<MPSVector *> *)maximum {
    [gradient mpsCheckCommandBuffer:cb];
    [values mpsCheckCommandBuffer:cb];
    [result mpsCheckCommandBuffer:cb];
    BOOL convolution = [gradient isKindOfClass:[MPSCNNConvolutionGradientState class]];
    id<MTLBuffer> gradients[2], inputs[2], outputs[2];
    NSUInteger inOffset[2] = {0}, outOffset[2] = {0};
    if (convolution) {
        MPSCNNConvolutionGradientState *g = (id)gradient;
        MPSCNNConvolutionWeightsAndBiasesState *v = (id)values, *r = (id)result;
        gradients[0] = g.gradientForWeights; gradients[1] = g.gradientForBiases;
        inputs[0] = v.weights; inputs[1] = v.biases;
        outputs[0] = r.weights; outputs[1] = r.biases;
        inOffset[0] = v.weightsOffset; inOffset[1] = v.biasesOffset;
        outOffset[0] = r.weightsOffset; outOffset[1] = r.biasesOffset;
    } else {
        MPSCNNBatchNormalizationState *g = (id)gradient, *v = (id)values;
        MPSCNNNormalizationGammaAndBetaState *r = (id)result;
        gradients[0] = g.gradientForGamma; gradients[1] = g.gradientForBeta;
        inputs[0] = v.gamma; inputs[1] = v.beta;
        outputs[0] = r.gamma; outputs[1] = r.beta;
    }
    NSArray *const slots[] = {momentum, velocity, maximum};
    CNNRequire(momentum.count <= 2 && velocity.count <= 2 && maximum.count <= 2,
        @"An optimizer state accepts at most two accumulator vectors");
    NSUInteger count = outputs[1] ? 2 : 1;
    OptimizerUpdate updates[2] = {0};
    id accumulatorInputs[6] = {nil};
    for (NSUInteger i = 0; i < count; ++i) {
        CNNRequire(gradients[i] && inputs[i] && outputs[i] && gradients[i].length % sizeof(float) == 0,
            @"Optimizer state is missing a Float32 parameter buffer");
        NSUInteger length = gradients[i].length / sizeof(float);
        updates[i].tensor[0] = stateTensor(gradients[i], 0, length);
        updates[i].tensor[1] = stateTensor(inputs[i], inOffset[i], length);
        updates[i].tensor[2] = stateTensor(outputs[i], outOffset[i], length);
        // GUESS: One accumulator group updates only the first parameter group.
        // Wider than macOS 27.3, which leaves the second result unwritten; kept.
        updates[i].copyValues = i == 1 && (momentum.count == 1 || velocity.count == 1 || maximum.count == 1);
        for (NSUInteger j = 0; j < 3; ++j) {
            if (i < slots[j].count && !updates[i].copyValues) {
                MPSVector *vector = slots[j][i];
                updates[i].tensor[j + 3] = objectTensor(vector, cb);
                accumulatorInputs[i * 3 + j] = vector;
            }
        }
    }
    [self mpsOptimize:cb updates:updates count:count];
    consumeOptimizerInputs(accumulatorInputs, 6, nil);
    if (gradient != result)
        CNNConsumeState(gradient);
    if (values != gradient && values != result)
        CNNConsumeState(values);
}
@end

static MPSNNOptimizerDescriptor *rateDescriptor(float rate) {
    return [MPSNNOptimizerDescriptor optimizerDescriptorWithLearningRate:rate gradientRescale:1
        regularizationType:MPSNNRegularizationTypeNone regularizationScale:0];
}

@implementation MPSNNOptimizerStochasticGradientDescent

- (instancetype)initWithDevice:(id<MTLDevice>)device learningRate:(float)rate {
    return [self initWithDevice:device momentumScale:0 useNesterovMomentum:NO optimizerDescriptor:rateDescriptor(rate)];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device momentumScale:(float)scale
    useNesterovMomentum:(BOOL)nesterov optimizerDescriptor:(MPSNNOptimizerDescriptor *)descriptor {
    return [self mpsInitOptimizer:device descriptor:descriptor kind:0 first:scale second:0 epsilon:0 nesterov:nesterov step:0];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device momentumScale:(float)scale
    useNestrovMomentum:(BOOL)nesterov optimizerDescriptor:(MPSNNOptimizerDescriptor *)descriptor {
    return [self initWithDevice:device momentumScale:scale useNesterovMomentum:nesterov optimizerDescriptor:descriptor];
}

- (float)momentumScale { return (float)self.mpsFirst; }
- (BOOL)useNesterovMomentum { return self.mpsNesterov; }
- (BOOL)useNestrovMomentum { return self.useNesterovMomentum; }

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientVector:(MPSVector *)inputGradientVector inputValuesVector:(MPSVector *)inputValuesVector
    inputMomentumVector:(MPSVector * _Nullable)inputMomentumVector
    resultValuesVector:(MPSVector *)resultValuesVector {
    [self mpsOptimizeObjects:commandBuffer gradient:inputGradientVector values:inputValuesVector
        result:resultValuesVector momentum:inputMomentumVector velocity:nil maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientMatrix:(MPSMatrix *)inputGradientMatrix inputValuesMatrix:(MPSMatrix *)inputValuesMatrix
    inputMomentumMatrix:(MPSMatrix * _Nullable)inputMomentumMatrix
    resultValuesMatrix:(MPSMatrix *)resultValuesMatrix {
    [self mpsOptimizeObjects:commandBuffer gradient:inputGradientMatrix values:inputValuesMatrix
        result:resultValuesMatrix momentum:inputMomentumMatrix velocity:nil maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    convolutionGradientState:(MPSCNNConvolutionGradientState *)convolutionGradientState
    convolutionSourceState:(MPSCNNConvolutionWeightsAndBiasesState *)convolutionSourceState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    resultState:(MPSCNNConvolutionWeightsAndBiasesState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:convolutionGradientState values:convolutionSourceState
        result:resultState momentum:inputMomentumVectors velocity:nil maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:batchNormalizationState values:batchNormalizationState
        result:resultState momentum:inputMomentumVectors velocity:nil maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationGradientState:(MPSCNNBatchNormalizationState *)batchNormalizationGradientState
    batchNormalizationSourceState:(MPSCNNBatchNormalizationState *)batchNormalizationSourceState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:batchNormalizationGradientState values:batchNormalizationSourceState
        result:resultState momentum:inputMomentumVectors velocity:nil maximum:nil];
}

@end


@implementation MPSNNOptimizerRMSProp

- (instancetype)initWithDevice:(id<MTLDevice>)device learningRate:(float)rate {
    return [self initWithDevice:device decay:0.9 epsilon:1e-8f optimizerDescriptor:rateDescriptor(rate)];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device decay:(double)decay epsilon:(float)epsilon
    optimizerDescriptor:(MPSNNOptimizerDescriptor *)descriptor {
    return [self mpsInitOptimizer:device descriptor:descriptor kind:1 first:decay second:0 epsilon:epsilon nesterov:NO step:0];
}

- (double)decay { return self.mpsFirst; }
- (float)epsilon { return self.mpsEpsilon; }

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientVector:(MPSVector *)inputGradientVector inputValuesVector:(MPSVector *)inputValuesVector
    inputSumOfSquaresVector:(MPSVector *)inputSumOfSquaresVector
    resultValuesVector:(MPSVector *)resultValuesVector {
    [self mpsOptimizeObjects:commandBuffer gradient:inputGradientVector values:inputValuesVector
        result:resultValuesVector momentum:nil velocity:inputSumOfSquaresVector maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientMatrix:(MPSMatrix *)inputGradientMatrix inputValuesMatrix:(MPSMatrix *)inputValuesMatrix
    inputSumOfSquaresMatrix:(MPSMatrix *)inputSumOfSquaresMatrix
    resultValuesMatrix:(MPSMatrix *)resultValuesMatrix {
    [self mpsOptimizeObjects:commandBuffer gradient:inputGradientMatrix values:inputValuesMatrix
        result:resultValuesMatrix momentum:nil velocity:inputSumOfSquaresMatrix maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    convolutionGradientState:(MPSCNNConvolutionGradientState *)convolutionGradientState
    convolutionSourceState:(MPSCNNConvolutionWeightsAndBiasesState *)convolutionSourceState
    inputSumOfSquaresVectors:(NSArray<MPSVector *> * _Nullable)inputSumOfSquaresVectors
    resultState:(MPSCNNConvolutionWeightsAndBiasesState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:convolutionGradientState values:convolutionSourceState
        result:resultState momentum:nil velocity:inputSumOfSquaresVectors maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState
    inputSumOfSquaresVectors:(NSArray<MPSVector *> * _Nullable)inputSumOfSquaresVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:batchNormalizationState values:batchNormalizationState
        result:resultState momentum:nil velocity:inputSumOfSquaresVectors maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationGradientState:(MPSCNNBatchNormalizationState *)batchNormalizationGradientState
    batchNormalizationSourceState:(MPSCNNBatchNormalizationState *)batchNormalizationSourceState
    inputSumOfSquaresVectors:(NSArray<MPSVector *> * _Nullable)inputSumOfSquaresVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:batchNormalizationGradientState values:batchNormalizationSourceState
        result:resultState momentum:nil velocity:inputSumOfSquaresVectors maximum:nil];
}

@end


@implementation MPSNNOptimizerAdam

- (instancetype)initWithDevice:(id<MTLDevice>)device learningRate:(float)rate {
    return [self initWithDevice:device beta1:0.9 beta2:0.999 epsilon:1e-8f timeStep:0 optimizerDescriptor:rateDescriptor(rate)];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device beta1:(double)beta1 beta2:(double)beta2 epsilon:(float)epsilon
    timeStep:(NSUInteger)step optimizerDescriptor:(MPSNNOptimizerDescriptor *)descriptor {
    return [self mpsInitOptimizer:device descriptor:descriptor kind:2 first:beta1 second:beta2 epsilon:epsilon nesterov:NO step:step];
}

- (double)beta1 { return self.mpsFirst; }
- (double)beta2 { return self.mpsSecond; }
- (float)epsilon { return self.mpsEpsilon; }
- (NSUInteger)timeStep { return self.mpsStep; }
- (void)setTimeStep:(NSUInteger)value { [self mpsSetStep:value]; }

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientVector:(MPSVector *)inputGradientVector inputValuesVector:(MPSVector *)inputValuesVector
    inputMomentumVector:(MPSVector *)inputMomentumVector inputVelocityVector:(MPSVector *)inputVelocityVector
    resultValuesVector:(MPSVector *)resultValuesVector {
    [self mpsOptimizeObjects:commandBuffer gradient:inputGradientVector values:inputValuesVector
        result:resultValuesVector momentum:inputMomentumVector velocity:inputVelocityVector maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientMatrix:(MPSMatrix *)inputGradientMatrix inputValuesMatrix:(MPSMatrix *)inputValuesMatrix
    inputMomentumMatrix:(MPSMatrix *)inputMomentumMatrix inputVelocityMatrix:(MPSMatrix *)inputVelocityMatrix
    resultValuesMatrix:(MPSMatrix *)resultValuesMatrix {
    [self mpsOptimizeObjects:commandBuffer gradient:inputGradientMatrix values:inputValuesMatrix
        result:resultValuesMatrix momentum:inputMomentumMatrix velocity:inputVelocityMatrix maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientVector:(MPSVector *)inputGradientVector inputValuesVector:(MPSVector *)inputValuesVector
    inputMomentumVector:(MPSVector *)inputMomentumVector inputVelocityVector:(MPSVector *)inputVelocityVector
    maximumVelocityVector:(MPSVector * _Nullable)maximumVelocityVector
    resultValuesVector:(MPSVector *)resultValuesVector {
    [self mpsOptimizeObjects:commandBuffer gradient:inputGradientVector values:inputValuesVector
        result:resultValuesVector momentum:inputMomentumVector velocity:inputVelocityVector maximum:maximumVelocityVector];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    inputGradientMatrix:(MPSMatrix *)inputGradientMatrix inputValuesMatrix:(MPSMatrix *)inputValuesMatrix
    inputMomentumMatrix:(MPSMatrix *)inputMomentumMatrix inputVelocityMatrix:(MPSMatrix *)inputVelocityMatrix
    maximumVelocityMatrix:(MPSMatrix * _Nullable)maximumVelocityMatrix
    resultValuesMatrix:(MPSMatrix *)resultValuesMatrix {
    [self mpsOptimizeObjects:commandBuffer gradient:inputGradientMatrix values:inputValuesMatrix
        result:resultValuesMatrix momentum:inputMomentumMatrix velocity:inputVelocityMatrix maximum:maximumVelocityMatrix];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    convolutionGradientState:(MPSCNNConvolutionGradientState *)convolutionGradientState
    convolutionSourceState:(MPSCNNConvolutionWeightsAndBiasesState *)convolutionSourceState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> * _Nullable)inputVelocityVectors
    resultState:(MPSCNNConvolutionWeightsAndBiasesState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:convolutionGradientState values:convolutionSourceState
        result:resultState momentum:inputMomentumVectors velocity:inputVelocityVectors maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    convolutionGradientState:(MPSCNNConvolutionGradientState *)convolutionGradientState
    convolutionSourceState:(MPSCNNConvolutionWeightsAndBiasesState *)convolutionSourceState
    inputMomentumVectors:(NSArray<MPSVector *> *)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> *)inputVelocityVectors
    maximumVelocityVectors:(NSArray<MPSVector *> * _Nullable)maximumVelocityVectors
    resultState:(MPSCNNConvolutionWeightsAndBiasesState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:convolutionGradientState values:convolutionSourceState
        result:resultState momentum:inputMomentumVectors velocity:inputVelocityVectors maximum:maximumVelocityVectors];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> * _Nullable)inputVelocityVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:batchNormalizationState values:batchNormalizationState
        result:resultState momentum:inputMomentumVectors velocity:inputVelocityVectors maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationState:(MPSCNNBatchNormalizationState *)batchNormalizationState
    inputMomentumVectors:(NSArray<MPSVector *> *)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> *)inputVelocityVectors
    maximumVelocityVectors:(NSArray<MPSVector *> * _Nullable)maximumVelocityVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:batchNormalizationState values:batchNormalizationState
        result:resultState momentum:inputMomentumVectors velocity:inputVelocityVectors maximum:maximumVelocityVectors];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationGradientState:(MPSCNNBatchNormalizationState *)batchNormalizationGradientState
    batchNormalizationSourceState:(MPSCNNBatchNormalizationState *)batchNormalizationSourceState
    inputMomentumVectors:(NSArray<MPSVector *> * _Nullable)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> * _Nullable)inputVelocityVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:batchNormalizationGradientState values:batchNormalizationSourceState
        result:resultState momentum:inputMomentumVectors velocity:inputVelocityVectors maximum:nil];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    batchNormalizationGradientState:(MPSCNNBatchNormalizationState *)batchNormalizationGradientState
    batchNormalizationSourceState:(MPSCNNBatchNormalizationState *)batchNormalizationSourceState
    inputMomentumVectors:(NSArray<MPSVector *> *)inputMomentumVectors
    inputVelocityVectors:(NSArray<MPSVector *> *)inputVelocityVectors
    maximumVelocityVectors:(NSArray<MPSVector *> * _Nullable)maximumVelocityVectors
    resultState:(MPSCNNNormalizationGammaAndBetaState *)resultState {
    [self mpsOptimizeStates:commandBuffer gradient:batchNormalizationGradientState values:batchNormalizationSourceState
        result:resultState momentum:inputMomentumVectors velocity:inputVelocityVectors maximum:maximumVelocityVectors];
}

@end

#else
@implementation MPSNNOptimizer
@end

@implementation MPSNNOptimizerAdam
@end

@implementation MPSNNOptimizerDescriptor
@end

@implementation MPSNNOptimizerRMSProp
@end

@implementation MPSNNOptimizerStochasticGradientDescent
@end

#endif
