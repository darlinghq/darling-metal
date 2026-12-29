// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSMatrixComputeTypes.h"
#import "MPSMatrixInternal.h"
#import "MPSImageInternal.h"
#import "MPSTemporaryResources.h"

#if __OBJC2__

typedef struct {
    id<MTLBuffer> buffer;
    NSUInteger offset, batchStride, batches;
    MPSMatrixLayout layout;
    NSUInteger span;
} MPSMatrixBinding;

enum {
    MPSMatrixFloat = 1,
    MPSMatrixIndex = 2,
    MPSMatrixNumeric = 4,
};

#define MPS_MATRIX_PRIVATE __attribute__((visibility("hidden")))

MPS_MATRIX_PRIVATE MPSMatrixBinding MPSMatrixBind(MPSKernel *kernel, id<MTLCommandBuffer> command,
    MPSMatrix *matrix, MTLOrigin origin, NSUInteger rows, NSUInteger columns, unsigned types);
MPS_MATRIX_PRIVATE MPSMatrixBinding MPSVectorBind(MPSKernel *kernel, id<MTLCommandBuffer> command,
    MPSVector *vector, NSUInteger origin, NSUInteger length, unsigned types, BOOL broadcast);
MPS_MATRIX_PRIVATE NSUInteger MPSMatrixBatchCount(NSUInteger start, NSUInteger size,
    const MPSMatrixBinding *bindings, NSUInteger count);
MPS_MATRIX_PRIVATE BOOL MPSMatrixDisjoint(MPSMatrixBinding first, MPSMatrixBinding second,
    NSUInteger start, NSUInteger batches);
MPS_MATRIX_PRIVATE BOOL MPSMatrixExactOrDisjoint(MPSMatrixBinding first, MPSMatrixBinding second,
    NSUInteger start, NSUInteger batches);
MPS_MATRIX_PRIVATE uint32_t MPSMatrixUInt(NSUInteger value);
MPS_MATRIX_PRIVATE NSUInteger MPSMatrixExtent(NSUInteger extent, NSUInteger origin);
MPS_MATRIX_PRIVATE void MPSMatrixRequire(BOOL condition, NSString *reason);
MPS_MATRIX_PRIVATE MPSMatrixBinding MPSMatrixScratch(MPSKernel *kernel, NSUInteger rows, NSUInteger columns);
MPS_MATRIX_PRIVATE id<MTLComputePipelineState> MPSMatrixPipeline(MPSKernel *kernel, NSString *source, NSString *name);
MPS_MATRIX_PRIVATE void MPSMatrixDispatch(MPSKernel *kernel, id<MTLCommandBuffer> command,
    id<MTLComputePipelineState> pipeline, MPSMatrixPass pass, const MPSMatrixBinding *bindings, NSUInteger count,
    NSUInteger start, NSUInteger batches, NSUInteger width, NSUInteger height);
MPS_MATRIX_PRIVATE void MPSMatrixConsume(id const *resources, NSUInteger count);

typedef struct {
    NSUInteger rows, columns, interior, index;
    double alpha, beta;
    uint32_t flags, neuron;
    float a, b, c;
} MPSMatrixConfiguration;

MPS_MATRIX_PRIVATE void MPSMatrixEncodeConfiguration(NSCoder *coder, MPSMatrixConfiguration config);
MPS_MATRIX_PRIVATE MPSMatrixConfiguration MPSMatrixDecodeConfiguration(NSCoder *coder);
MPS_MATRIX_PRIVATE void MPSMatrixSetNeuron(MPSMatrixConfiguration *config, MPSCNNNeuronType type,
    float a, float b, float c, BOOL prelu);
MPS_MATRIX_PRIVATE MPSMatrixPass MPSMatrixMakePass(MPSMatrixConfiguration config);

#define MPS_MATRIX_CONFIG_CODING \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        _config = MPSMatrixDecodeConfiguration(coder); \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    MPSMatrixEncodeConfiguration(coder, _config); \
} \
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    __typeof__(self) copy = [super copyWithZone:zone device:device]; \
    if (copy) copy->_config = _config; \
    return copy; \
}

#define MPS_MATRIX_DIMENSIONS \
- (NSUInteger)sourceRows { return _config.rows; } \
- (void)setSourceRows:(NSUInteger)value { _config.rows = value; } \
- (NSUInteger)sourceColumns { return _config.columns; } \
- (void)setSourceColumns:(NSUInteger)value { _config.columns = value; }

#define MPS_MATRIX_FEATURES \
- (NSUInteger)sourceNumberOfFeatureVectors { return _config.rows; } \
- (void)setSourceNumberOfFeatureVectors:(NSUInteger)value { _config.rows = value; } \
- (NSUInteger)sourceInputFeatureChannels { return _config.columns; } \
- (void)setSourceInputFeatureChannels:(NSUInteger)value { _config.columns = value; }

#define MPS_MATRIX_NEURON(prelu) \
- (void)setNeuronType:(MPSCNNNeuronType)type parameterA:(float)a parameterB:(float)b parameterC:(float)c { \
    MPSMatrixSetNeuron(&_config, type, a, b, c, prelu); \
} \
- (MPSCNNNeuronType)neuronType { return (MPSCNNNeuronType)_config.neuron; } \
- (float)neuronParameterA { return _config.a; } \
- (float)neuronParameterB { return _config.b; } \
- (float)neuronParameterC { return _config.c; }

#else

__attribute__((noreturn)) static inline void MPSMatrixRequiresDevice(void) {
    @throw [NSException exceptionWithName:NSGenericException
        reason:@"MPS matrix kernels require a 64-bit Metal device" userInfo:nil];
}

#define MPS_MATRIX_UNAVAILABLE_GETTER(type, getter) \
- (type)getter { MPSMatrixRequiresDevice(); }

#define MPS_MATRIX_UNAVAILABLE_PROPERTY(type, getter, setter) \
MPS_MATRIX_UNAVAILABLE_GETTER(type, getter) \
- (void)setter:(type)value { MPSMatrixRequiresDevice(); }

#endif
