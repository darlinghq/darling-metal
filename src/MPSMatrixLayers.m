// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSMatrixCompute.h"
#include <float.h>

#if __OBJC2__
static NSString *const layers = @""
#include "mps/matrix-compute.metal.inc"
#include "mps/neurons.metal.inc"
#include "mps/matrix-layers.metal.inc"
;

typedef struct {
    MPSMatrix *input, *gradient, *output;
    MTLOrigin inputOrigin, gradientOrigin, outputOrigin;
    MPSVector *bias, *scale, *mean, *variance, *betaGradient, *gammaGradient;
    NSData *prelu;
    NSUInteger start, size;
} Activation;

static MPSMatrixConfiguration featureConfiguration(MPSMatrixConfiguration config, MPSMatrix *input, MTLOrigin origin) {
    config.rows = MIN(config.rows, MPSMatrixExtent(input.rows, origin.x));
    config.columns = MIN(config.columns, MPSMatrixExtent(input.columns, origin.y));
    return config;
}

static void encodeActivation(MPSKernel *kernel, id<MTLCommandBuffer> command,
    MPSMatrixConfiguration config, Activation a) {
    config = featureConfiguration(config, a.input, a.inputOrigin);
    NSUInteger rows = config.rows, columns = config.columns;
    BOOL gradient = (config.flags & 1u) != 0, normalize = (config.flags & 2u) != 0;
    BOOL computeStatistics = normalize && config.index;
    MPSMatrixRequire(!gradient || a.gradient != nil, @"The MPS matrix gradient requires its incoming gradient");
    MPSMatrixRequire(!normalize || (a.mean && a.variance), @"Batch normalization requires mean and variance vectors");
    MPSMatrixBinding bindings[] = {
        MPSMatrixBind(kernel, command, a.input, a.inputOrigin, rows, columns, MPSMatrixFloat),
        gradient ? MPSMatrixBind(kernel, command, a.gradient, a.gradientOrigin, rows, columns, MPSMatrixFloat) : (MPSMatrixBinding){0},
        MPSMatrixBind(kernel, command, a.output, a.outputOrigin, rows, columns, MPSMatrixFloat),
        MPSVectorBind(kernel, command, a.bias, 0, columns, MPSMatrixFloat, YES),
        MPSVectorBind(kernel, command, a.scale, 0, columns, MPSMatrixFloat, YES),
        MPSVectorBind(kernel, command, a.mean, 0, columns, MPSMatrixFloat, normalize && !computeStatistics),
        MPSVectorBind(kernel, command, a.variance, 0, columns, MPSMatrixFloat, !computeStatistics),
        MPSVectorBind(kernel, command, a.betaGradient, 0, columns, MPSMatrixFloat, NO),
        MPSVectorBind(kernel, command, a.gammaGradient, 0, columns, MPSMatrixFloat, NO),
    };
    if (config.neuron == MPSCNNNeuronTypePReLU) {
        MPSMatrixRequire(a.prelu && a.prelu.length >= MPSCheckedMultiply(columns, sizeof(float)),
            @"MPS PReLU requires a slope for each feature channel");
        if (!columns) return;
        id<MTLBuffer> slopes = [[kernel.device newBufferWithBytes:a.prelu.bytes length:a.prelu.length
            options:MTLResourceStorageModeShared] autorelease];
        if (!slopes) [NSException raise:NSMallocException format:@"Could not allocate MPS PReLU slopes"];
        bindings[4] = (MPSMatrixBinding){slopes, 0, 0, 0, {0, MPSDataTypeFloat32}};
    }
    NSUInteger batches = MPSMatrixBatchCount(a.start, a.size, bindings, 9);
    MPSMatrixRequire(MPSMatrixExactOrDisjoint(bindings[0], bindings[2], a.start, batches) &&
        MPSMatrixExactOrDisjoint(bindings[1], bindings[2], a.start, batches),
        @"MPS activation in-place results must match the input region");
    MPSMatrixDispatch(kernel, command, MPSMatrixPipeline(kernel, layers, @"mps_matrix_activation"),
        MPSMatrixMakePass(config), bindings, 9, a.start, batches, columns, 1);
    MPSMatrixConsume((id[]){a.input, a.gradient, a.bias, a.scale,
        normalize && !computeStatistics ? a.mean : nil, normalize && !computeStatistics ? a.variance : nil}, 6);
}

#define INIT_FEATURES(alphaValue, betaValue) \
- (instancetype)initWithDevice:(id<MTLDevice>)device { \
    if ((self = [super initWithDevice:device])) { \
        _config.rows = _config.columns = _config.interior = NSUIntegerMax; \
        _config.alpha = alphaValue; \
        _config.beta = betaValue; \
    } \
    return self; \
}

#define NEURON_CODING \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        _config = MPSMatrixDecodeConfiguration(coder); \
        _prelu = [[coder decodeObjectOfClass:[NSData class] forKey:@"prelu"] copy]; \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    MPSMatrixEncodeConfiguration(coder, _config); \
    [coder encodeObject:_prelu forKey:@"prelu"]; \
} \
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    __typeof__(self) copy = [super copyWithZone:zone device:device]; \
    if (copy) { \
        copy->_config = _config; \
        copy->_prelu = [_prelu copy]; \
    } \
    return copy; \
} \
- (void)dealloc { \
    [_prelu release]; \
    [super dealloc]; \
}

#define PRELU \
MPS_MATRIX_NEURON(YES) \
- (void)setNeuronToPReLUWithParametersA:(NSData *)slopes { \
    MPSMatrixRequire(slopes.length && slopes.length % sizeof(float) == 0, @"MPS PReLU requires float slopes"); \
    NSData *copy = [slopes copy]; \
    [_prelu release]; \
    _prelu = copy; \
    [self setNeuronType:MPSCNNNeuronTypePReLU parameterA:0 parameterB:0 parameterC:0]; \
}

#define ALPHA \
- (double)alpha { return _config.alpha; } \
- (void)setAlpha:(double)value { _config.alpha = value; }

#define EPSILON \
- (float)epsilon { return _config.beta; } \
- (void)setEpsilon:(float)value { _config.beta = value; }

#define FC_CHANNELS \
- (NSUInteger)sourceOutputFeatureChannels { return _config.interior; } \
- (void)setSourceOutputFeatureChannels:(NSUInteger)value { _config.interior = value; }

static void encodeFullyConnected(MPSMatrixBinaryKernel *kernel, id<MTLCommandBuffer> command,
    MPSMatrixConfiguration config, MPSMatrix *left, MPSMatrix *right, MPSVector *bias, MPSMatrix *output) {
    NSUInteger start = kernel.batchStart, size = kernel.batchSize;
    MTLOrigin lo = kernel.primarySourceMatrixOrigin, ro = kernel.secondarySourceMatrixOrigin, oo = kernel.resultMatrixOrigin;
    NSUInteger rows = config.rows, columns = config.columns, k = config.interior;
    MPSMatrixBinding bindings[] = {
        MPSMatrixBind(kernel, command, left, lo, config.flags == 2 ? k : rows, config.flags == 2 ? rows : k, MPSMatrixFloat),
        MPSMatrixBind(kernel, command, right, ro, config.flags == 1 ? columns : k, config.flags == 1 ? k : columns, MPSMatrixFloat),
        MPSMatrixBind(kernel, command, output, oo, rows, columns, MPSMatrixFloat),
        MPSVectorBind(kernel, command, bias, 0, columns, MPSMatrixFloat, config.flags == 0),
    };
    NSUInteger batches = MPSMatrixBatchCount(start, size, bindings, 4);
    MPSMatrixRequire(MPSMatrixDisjoint(bindings[0], bindings[2], start, batches) &&
        MPSMatrixDisjoint(bindings[1], bindings[2], start, batches),
        @"MPS fully connected kernels require disjoint source and destination storage");
    MPSMatrixDispatch(kernel, command, MPSMatrixPipeline(kernel, layers, @"mps_matrix_fully_connected"),
        MPSMatrixMakePass(config), bindings, 4, start, batches, columns, rows);
    MPSMatrixConsume((id[]){left, right, config.flags == 0 ? bias : nil}, 3);
}
#endif

@implementation MPSMatrixNeuron {
#if __OBJC2__
    MPSMatrixConfiguration _config;
    NSData *_prelu;
#endif
}
#if __OBJC2__
INIT_FEATURES(1.0, 0.0)
MPS_MATRIX_FEATURES
ALPHA
PRELU
NEURON_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command inputMatrix:(MPSMatrix *)input
                    biasVector:(MPSVector *)bias resultMatrix:(MPSMatrix *)result {
    MPSMatrixConfiguration config = _config;
    config.interior = 0;
    encodeActivation(self, command, config, (Activation){
        .input = input, .output = result, .inputOrigin = self.sourceMatrixOrigin, .outputOrigin = self.resultMatrixOrigin,
        .bias = bias, .prelu = _prelu, .start = self.batchStart, .size = self.batchSize,
    });
}
#else
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceNumberOfFeatureVectors, setSourceNumberOfFeatureVectors)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceInputFeatureChannels, setSourceInputFeatureChannels)
MPS_MATRIX_UNAVAILABLE_PROPERTY(double, alpha, setAlpha)

- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)a parameterB:(float)b parameterC:(float)c {
    MPSMatrixRequiresDevice();
}

- (MPSCNNNeuronType)neuronType {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterA {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterB {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterC {
    MPSMatrixRequiresDevice();
}

- (void)setNeuronToPReLUWithParametersA:(NSData *)a {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inputMatrix:(MPSMatrix *)inputMatrix
                    biasVector:(nullable MPSVector *)biasVector resultMatrix:(MPSMatrix *)resultMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixNeuronGradient {
#if __OBJC2__
    MPSMatrixConfiguration _config;
    NSData *_prelu;
#endif
}
#if __OBJC2__
INIT_FEATURES(1.0, 0.0)
MPS_MATRIX_FEATURES
ALPHA
PRELU
NEURON_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command gradientMatrix:(MPSMatrix *)gradient inputMatrix:(MPSMatrix *)input
                     biasVector:(MPSVector *)bias resultGradientForDataMatrix:(MPSMatrix *)result
     resultGradientForBiasVector:(MPSVector *)biasGradient {
    MPSMatrixConfiguration config = _config;
    config.interior = 0;
    config.flags = 1;
    encodeActivation(self, command, config, (Activation){
        .input = input, .gradient = gradient, .output = result, .inputOrigin = self.secondarySourceMatrixOrigin,
        .gradientOrigin = self.primarySourceMatrixOrigin, .outputOrigin = self.resultMatrixOrigin,
        .bias = bias, .mean = biasGradient, .prelu = _prelu, .start = self.batchStart, .size = self.batchSize,
    });
}
#else
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceNumberOfFeatureVectors, setSourceNumberOfFeatureVectors)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceInputFeatureChannels, setSourceInputFeatureChannels)
MPS_MATRIX_UNAVAILABLE_PROPERTY(double, alpha, setAlpha)

- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)a parameterB:(float)b parameterC:(float)c {
    MPSMatrixRequiresDevice();
}

- (MPSCNNNeuronType)neuronType {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterA {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterB {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterC {
    MPSMatrixRequiresDevice();
}

- (void)setNeuronToPReLUWithParametersA:(NSData *)a {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer gradientMatrix:(MPSMatrix *)gradientMatrix inputMatrix:(MPSMatrix *)inputMatrix
                     biasVector:(nullable MPSVector *)biasVector
     resultGradientForDataMatrix:(MPSMatrix *)resultGradientForDataMatrix
     resultGradientForBiasVector:(nullable MPSVector *)resultGradientForBiasVector {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixBatchNormalization {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
INIT_FEATURES(1.0, FLT_MIN)
MPS_MATRIX_FEATURES
EPSILON
MPS_MATRIX_NEURON(NO)
MPS_MATRIX_CONFIG_CODING
- (BOOL)computeStatistics { return _config.index != 0; }
- (void)setComputeStatistics:(BOOL)value { _config.index = value != NO; }

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command inputMatrix:(MPSMatrix *)input meanVector:(MPSVector *)mean
                  varianceVector:(MPSVector *)variance gammaVector:(MPSVector *)gamma betaVector:(MPSVector *)beta
                     resultMatrix:(MPSMatrix *)result {
    MPSMatrixConfiguration config = _config;
    config.interior = 0;
    config.flags = 2;
    encodeActivation(self, command, config, (Activation){
        .input = input, .output = result, .inputOrigin = self.sourceMatrixOrigin, .outputOrigin = self.resultMatrixOrigin,
        .bias = beta, .scale = gamma, .mean = mean, .variance = variance, .start = self.batchStart, .size = self.batchSize,
    });
}
#else
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceNumberOfFeatureVectors, setSourceNumberOfFeatureVectors)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceInputFeatureChannels, setSourceInputFeatureChannels)
MPS_MATRIX_UNAVAILABLE_PROPERTY(float, epsilon, setEpsilon)
MPS_MATRIX_UNAVAILABLE_PROPERTY(BOOL, computeStatistics, setComputeStatistics)

- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)a parameterB:(float)b parameterC:(float)c {
    MPSMatrixRequiresDevice();
}

- (MPSCNNNeuronType)neuronType {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterA {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterB {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterC {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inputMatrix:(MPSMatrix *)inputMatrix
                     meanVector:(MPSVector *)meanVector varianceVector:(MPSVector *)varianceVector
                    gammaVector:(nullable MPSVector *)gammaVector betaVector:(nullable MPSVector *)betaVector
                   resultMatrix:(MPSMatrix *)resultMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixBatchNormalizationGradient {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
// QUIRK: the batch normalisation gradient starts with the same epsilon as the forward kernel.
// Evidence: black box on macOS 27.3, arm64 (tier 2). Test: mps-matrix.
INIT_FEATURES(1.0, FLT_MIN)
MPS_MATRIX_FEATURES
EPSILON
MPS_MATRIX_NEURON(NO)
MPS_MATRIX_CONFIG_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command gradientMatrix:(MPSMatrix *)gradient inputMatrix:(MPSMatrix *)input
                     meanVector:(MPSVector *)mean varianceVector:(MPSVector *)variance
                    gammaVector:(MPSVector *)gamma betaVector:(MPSVector *)beta
     resultGradientForDataMatrix:(MPSMatrix *)result resultGradientForGammaVector:(MPSVector *)gammaGradient
      resultGradientForBetaVector:(MPSVector *)betaGradient {
    MPSMatrixConfiguration config = _config;
    config.interior = 0;
    config.flags = 3;
    encodeActivation(self, command, config, (Activation){
        .input = input, .gradient = gradient, .output = result, .inputOrigin = self.secondarySourceMatrixOrigin,
        .gradientOrigin = self.primarySourceMatrixOrigin, .outputOrigin = self.resultMatrixOrigin,
        .bias = beta, .scale = gamma, .mean = mean, .variance = variance, .gammaGradient = gammaGradient,
        .betaGradient = betaGradient, .start = self.batchStart, .size = self.batchSize,
    });
}
#else
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceNumberOfFeatureVectors, setSourceNumberOfFeatureVectors)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceInputFeatureChannels, setSourceInputFeatureChannels)
MPS_MATRIX_UNAVAILABLE_PROPERTY(float, epsilon, setEpsilon)

- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)a parameterB:(float)b parameterC:(float)c {
    MPSMatrixRequiresDevice();
}

- (MPSCNNNeuronType)neuronType {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterA {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterB {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterC {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer gradientMatrix:(MPSMatrix *)gradientMatrix inputMatrix:(MPSMatrix *)inputMatrix
                     meanVector:(MPSVector *)meanVector varianceVector:(MPSVector *)varianceVector
                    gammaVector:(nullable MPSVector *)gammaVector betaVector:(nullable MPSVector *)betaVector
     resultGradientForDataMatrix:(MPSMatrix *)resultGradientForDataMatrix
     resultGradientForGammaVector:(nullable MPSVector *)resultGradientForGammaVector
      resultGradientForBetaVector:(nullable MPSVector *)resultGradientForBetaVector {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixFullyConnected {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
INIT_FEATURES(1.0, 0.0)
MPS_MATRIX_FEATURES
FC_CHANNELS
ALPHA
MPS_MATRIX_NEURON(NO)
MPS_MATRIX_CONFIG_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command inputMatrix:(MPSMatrix *)input
                  weightMatrix:(MPSMatrix *)weights biasVector:(MPSVector *)bias resultMatrix:(MPSMatrix *)result {
    MPSMatrixConfiguration config = featureConfiguration(_config, input, self.primarySourceMatrixOrigin);
    MTLOrigin weightOrigin = self.secondarySourceMatrixOrigin;
    config.columns = MIN(config.columns, MPSMatrixExtent(weights.rows, weightOrigin.x));
    NSUInteger outputs = MIN(config.interior, MPSMatrixExtent(weights.columns, weightOrigin.y));
    config.interior = config.columns;
    config.columns = outputs;
    encodeFullyConnected(self, command, config, input, weights, bias, result);
}
#else
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceNumberOfFeatureVectors, setSourceNumberOfFeatureVectors)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceInputFeatureChannels, setSourceInputFeatureChannels)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceOutputFeatureChannels, setSourceOutputFeatureChannels)
MPS_MATRIX_UNAVAILABLE_PROPERTY(double, alpha, setAlpha)

- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)a parameterB:(float)b parameterC:(float)c {
    MPSMatrixRequiresDevice();
}

- (MPSCNNNeuronType)neuronType {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterA {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterB {
    MPSMatrixRequiresDevice();
}

- (float)neuronParameterC {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inputMatrix:(MPSMatrix *)inputMatrix
                  weightMatrix:(MPSMatrix *)weightMatrix biasVector:(nullable MPSVector *)biasVector
                  resultMatrix:(MPSMatrix *)resultMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixFullyConnectedGradient {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
INIT_FEATURES(1.0, 0.0)
MPS_MATRIX_FEATURES
FC_CHANNELS
ALPHA
MPS_MATRIX_CONFIG_CODING

- (void)encodeGradientForDataToCommandBuffer:(id<MTLCommandBuffer>)command
    gradientMatrix:(MPSMatrix const *)gradient weightMatrix:(MPSMatrix const *)weights
    resultGradientForDataMatrix:(MPSMatrix *)result {
    MPSMatrixConfiguration config = _config;
    MTLOrigin gradientOrigin = self.primarySourceMatrixOrigin, weightOrigin = self.secondarySourceMatrixOrigin;
    config.rows = MIN(config.rows, MPSMatrixExtent(gradient.rows, gradientOrigin.x));
    config.columns = MIN(config.columns, MPSMatrixExtent(weights.rows, weightOrigin.x));
    config.interior = MIN(config.interior, MIN(MPSMatrixExtent(gradient.columns, gradientOrigin.y),
        MPSMatrixExtent(weights.columns, weightOrigin.y)));
    config.flags = 1;
    encodeFullyConnected(self, command, config, (MPSMatrix *)gradient, (MPSMatrix *)weights, nil, result);
}

- (void)encodeGradientForWeightsAndBiasToCommandBuffer:(id<MTLCommandBuffer>)command
    gradientMatrix:(MPSMatrix const *)gradient inputMatrix:(MPSMatrix const *)input
    resultGradientForWeightMatrix:(MPSMatrix *)result resultGradientForBiasVector:(MPSVector *)bias {
    MPSMatrixConfiguration config = featureConfiguration(_config, (MPSMatrix *)input, self.secondarySourceMatrixOrigin);
    MTLOrigin gradientOrigin = self.primarySourceMatrixOrigin;
    NSUInteger inputFeatures = config.columns;
    NSUInteger outputFeatures = MIN(config.interior, MPSMatrixExtent(gradient.columns, gradientOrigin.y));
    config.interior = MIN(config.rows, MPSMatrixExtent(gradient.rows, gradientOrigin.x));
    config.rows = inputFeatures;
    config.columns = outputFeatures;
    config.flags = 2;
    MPSMatrixBinding bindings[] = {
        MPSMatrixBind(self, command, (MPSMatrix *)input, self.secondarySourceMatrixOrigin, config.interior, inputFeatures, MPSMatrixFloat),
        MPSMatrixBind(self, command, (MPSMatrix *)gradient, self.primarySourceMatrixOrigin, config.interior, outputFeatures, MPSMatrixFloat),
        MPSMatrixBind(self, command, result, self.resultMatrixOrigin, inputFeatures, outputFeatures, MPSMatrixFloat),
        MPSVectorBind(self, command, bias, 0, outputFeatures, MPSMatrixFloat, NO),
    };
    NSUInteger batches = MPSMatrixBatchCount(self.batchStart, self.batchSize, bindings, 4);
    MPSMatrixRequire(MPSMatrixDisjoint(bindings[0], bindings[2], self.batchStart, batches) &&
        MPSMatrixDisjoint(bindings[1], bindings[2], self.batchStart, batches) &&
        MPSMatrixDisjoint(bindings[0], bindings[3], self.batchStart, batches) &&
        MPSMatrixDisjoint(bindings[1], bindings[3], self.batchStart, batches) &&
        MPSMatrixDisjoint(bindings[2], bindings[3], self.batchStart, batches),
        @"MPS fully connected gradients require disjoint source and destination storage");
    MPSMatrixDispatch(self, command, MPSMatrixPipeline(self, layers, @"mps_matrix_fully_connected"),
        MPSMatrixMakePass(config), bindings, 4, self.batchStart, batches, outputFeatures, inputFeatures);
    MPSMatrixConsume((id[]){(MPSMatrix *)input, (MPSMatrix *)gradient}, 2);
}
#else
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceNumberOfFeatureVectors, setSourceNumberOfFeatureVectors)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceInputFeatureChannels, setSourceInputFeatureChannels)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceOutputFeatureChannels, setSourceOutputFeatureChannels)
MPS_MATRIX_UNAVAILABLE_PROPERTY(double, alpha, setAlpha)

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)encodeGradientForDataToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                              gradientMatrix:(MPSMatrix const *)gradientMatrix weightMatrix:(MPSMatrix const *)weightMatrix
                  resultGradientForDataMatrix:(MPSMatrix *)resultGradientForDataMatrix {
    MPSMatrixRequiresDevice();
}

- (void)encodeGradientForWeightsAndBiasToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                       gradientMatrix:(MPSMatrix const *)gradientMatrix inputMatrix:(MPSMatrix const *)inputMatrix
                        resultGradientForWeightMatrix:(MPSMatrix *)resultGradientForWeightMatrix
                          resultGradientForBiasVector:(nullable MPSVector *)resultGradientForBiasVector {
    MPSMatrixRequiresDevice();
}
#endif
@end
