// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSNDArrayQuantizedMatrixMultiplication.h>
#import "MPSNDArrayKernelInternal.h"
#import "MPSNDArrayQuantizationInternal.h"
#import <Metal/stubs.h>
#include <float.h>

#if __OBJC2__
@interface MPSNDArrayLUTDequantize ()
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
@end

@interface MPSNDArrayVectorLUTDequantize ()
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
@end

typedef struct {
    MPSNDArray *inputs[MPSNDArrayKernelInputCount];
    MPSNDArrayKernelPass pass;
    MPSNDArrayLayout shape;
    MPSDataType type;
} MPSNDArrayArithmetic;

static BOOL isFloat(MPSDataType type) {
    return type == MPSDataTypeFloat32 || type == MPSDataTypeFloat16 || type == MPSDataTypeBFloat16;
}

static NSUInteger lengthAt(MPSNDArrayLayout layout, NSUInteger dimension) {
    return dimension < layout.rank ? layout.lengths[dimension] : 1;
}

static void checkCount(NSArray *sources, NSUInteger expected) {
    if (sources.count != expected) {
        [NSException raise:NSInvalidArgumentException format:@"Expected %lu sources for MPSNDArray arithmetic",
            (unsigned long)expected];
    }
}

static NSUInteger auxCount(MPSNDArrayQuantization config) {
    switch (config.scheme) {
        case MPSNDArrayQuantizationTypeNone:
            return 0;
        case MPSNDArrayQuantizationTypeLUT:
            return 1;
        case MPSNDArrayQuantizationTypeAffine:
            return 1 + ((config.flags & MPSNDArrayKernelZeroPoint) != 0) + ((config.flags & MPSNDArrayKernelMinValue) != 0);
        default:
            [NSException raise:NSInvalidArgumentException format:@"Unknown MPSNDArray quantization scheme"];
            return 0;
    }
}

static void checkAffine(MPSNDArrayLayout data, MPSNDArray *aux, BOOL allowInteger) {
    if (!isFloat(aux.dataType) && !(allowInteger && (aux.dataType & ~(MPSDataTypeSignedBit | 0xffffu)) == 0 &&
          MPSNDArrayCanConvertType(aux.dataType))) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid type for an MPSNDArray affine operand"];
    }
    MPSNDArrayLayout layout = aux.mpsLayout;
    // GUESS: Affine operands partition each dimension into equal-sized groups.
    for (NSUInteger d = 0; d < layout.rank; d++) {
        if (!layout.lengths[d] || lengthAt(data, d) % layout.lengths[d]) {
            [NSException raise:NSInvalidArgumentException format:@"An MPSNDArray affine group count must divide its data dimension"];
        }
    }
}

static MPSNDArrayLayout prepareOperand(MPSNDArrayArithmetic *operation, NSArray<MPSNDArray *> *sources, NSUInteger side,
                                       NSUInteger firstAux, MPSNDArrayQuantization config) {
    MPSNDArray *data = sources[side];
    MPSNDArrayLayout shape = data.mpsLayout;
    operation->inputs[side] = data;
    NSUInteger base = 2 + side * 3;
    if (config.scheme == MPSNDArrayQuantizationTypeNone) {
        if (!isFloat(data.dataType)) {
            [NSException raise:NSInvalidArgumentException format:@"An unquantized MPSNDArray matrix must be floating point"];
        }
        return shape;
    }
    if (config.type != data.dataType) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray quantization type must match its input array"];
    }
    MPSNDArray *aux = sources[firstAux++];
    operation->inputs[base] = aux;
    if (config.scheme == MPSNDArrayQuantizationTypeAffine) {
        NSUInteger width = config.type & 0xffff;
        if ((config.type & ~(MPSDataTypeSignedBit | 0xffffu)) || width < 2 || width > 32 ||
            (width & (width - 1)) || ((config.flags & MPSNDArrayKernelImplicitZeroPoint) && config.type != MPSDataTypeInt4)) {
            [NSException raise:NSInvalidArgumentException format:@"Unsupported MPSNDArray affine quantization type or zero point"];
        }
        operation->pass.scheme[side] = MPSNDArrayKernelAffine;
        operation->pass.flags[side] = config.flags;
        checkAffine(shape, aux, NO);
        if (config.flags & MPSNDArrayKernelZeroPoint) {
            operation->inputs[base + 1] = sources[firstAux++];
            checkAffine(shape, operation->inputs[base + 1], YES);
        }
        if (config.flags & MPSNDArrayKernelMinValue) {
            operation->inputs[base + 2] = sources[firstAux];
            checkAffine(shape, operation->inputs[base + 2], NO);
        }
    } else {
        BOOL vector = config.vectorAxis != NSUIntegerMax;
        NSUInteger entryDimension = vector ? 1 : 0;
        if (!(config.type == MPSDataTypeUInt4 || config.type == MPSDataTypeUInt8) ||
            !isFloat(aux.dataType) || aux.numberOfDimensions <= entryDimension ||
            [aux lengthOfDimension:entryDimension] != (1u << (config.type & 0xffff)) ||
            aux.numberOfDimensions > 4) {
            [NSException raise:NSInvalidArgumentException format:@"MPSNDArray lookup requires a floating-point table of 16 or 256 entries"];
        }
        operation->pass.scheme[side] = vector ? MPSNDArrayKernelVectorLUT : MPSNDArrayKernelLUT;
        // QUIRK: the table's group dimensions match the input's dimensions from the fastest
        // one up. Evidence: black box on macOS 27.3, arm64 (tier 2), without a vector axis;
        // skipping the vector axis is inference. Test: mps-ndarray "lookup groups".
        NSUInteger d = 0;
        for (NSUInteger t = entryDimension + 1; t < aux.numberOfDimensions; t++, d++) {
            if (vector && d == config.vectorAxis) {
                d++;
            }
            NSUInteger groups = [aux lengthOfDimension:t];
            if (d >= shape.rank || !groups || shape.lengths[d] % groups) {
                [NSException raise:NSInvalidArgumentException format:@"Invalid MPSNDArray lookup group shape"];
            }
        }
        if (vector) {
            // GUESS: One encoded index supplies all components on the vector axis.
            if (config.vectorAxis >= 4 || lengthAt(shape, config.vectorAxis) != 1 || ![aux lengthOfDimension:0]) {
                [NSException raise:NSInvalidArgumentException format:@"MPSNDArray vector lookup requires a singleton input vector axis below four"];
            }
            operation->pass.vectorAxis[side] = (uint32_t)config.vectorAxis;
            for (NSUInteger axis = shape.rank; axis <= config.vectorAxis; axis++) {
                shape.lengths[axis] = 1;
            }
            shape.rank = MAX(shape.rank, config.vectorAxis + 1);
            shape.lengths[config.vectorAxis] = [aux lengthOfDimension:0];
        }
    }
    return shape;
}

static MPSNDArrayDescriptor *descriptorForOperation(MPSNDArrayArithmetic operation) {
    return [MPSNDArrayDescriptor descriptorWithDataType:operation.type dimensionCount:operation.shape.rank
        dimensionSizes:operation.shape.lengths];
}

static void encodeArithmetic(MPSKernel *kernel, MPSNDArrayArithmetic operation, id<MTLCommandBuffer> commandBuffer,
                             id<MTLComputeCommandEncoder> encoder, MPSNDArray *destination) {
    MPSNDArrayCheckShape(destination, descriptorForOperation(operation));
    if (!isFloat(destination.dataType)) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray arithmetic destination must be floating point"];
    }
    MPSNDArrayEncodePass(kernel, commandBuffer, encoder, operation.inputs, destination, operation.pass, YES);
}

static MPSNDArrayArithmetic dequantization(NSArray<MPSNDArray *> *sources, MPSNDArrayQuantization config) {
    checkCount(sources, 1 + auxCount(config));
    MPSNDArrayArithmetic operation = {0};
    operation.shape = prepareOperand(&operation, sources, 0, 1, config);
    // GUESS: Use the precision of the scale or lookup table.
    operation.type = sources[1].dataType;
    return operation;
}

static float floatCoefficient(double value) {
    if (value > FLT_MAX) {
        return FLT_MAX;
    }
    if (value < -FLT_MAX) {
        return -FLT_MAX;
    }
    return (float)value;
}

static MPSNDArrayArithmetic multiplication(NSArray<MPSNDArray *> *sources, MPSNDArrayQuantization left,
    MPSNDArrayQuantization right, BOOL quantized, double alpha, double beta) {
    NSUInteger leftAux = auxCount(left);
    // GUESS: Matrix operands are A, B and optional C, in formula order.
    BOOL addend = !quantized && sources.count == 3;
    checkCount(sources, quantized ? 2 + leftAux + auxCount(right) : 2 + addend);
    MPSNDArrayArithmetic operation = {.pass = {
        .multiply = 1, .addend = addend, .alpha = floatCoefficient(alpha), .beta = floatCoefficient(beta)
    }};
    MPSNDArrayLayout a = prepareOperand(&operation, sources, 0, 2, left);
    MPSNDArrayLayout b = prepareOperand(&operation, sources, 1, 2 + leftAux, right);
    if (a.rank < 2 || b.rank < 2 || a.lengths[0] != b.lengths[1]) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray matrix multiplication requires matching inner dimensions"];
    }
    operation.shape.rank = MAX(a.rank, b.rank);
    operation.shape.lengths[0] = b.lengths[0];
    operation.shape.lengths[1] = a.lengths[1];
    // QUIRK: batch dimensions above the third broadcast too. Evidence: black box on macOS 27.3,
    // arm64 (tier 2). Test: mps-ndarray.
    for (NSUInteger d = 2; d < operation.shape.rank; d++) {
        NSUInteger x = lengthAt(a, d), y = lengthAt(b, d);
        if (x != y && x != 1 && y != 1) {
            [NSException raise:NSInvalidArgumentException format:@"Incompatible MPSNDArray matrix batch lengths"];
        }
        operation.shape.lengths[d] = x == 1 ? y : x;
    }
    if (addend) {
        MPSNDArray *c = sources[2];
        MPSNDArrayLayout shape = c.mpsLayout;
        if (!isFloat(c.dataType) || lengthAt(shape, 0) != operation.shape.lengths[0] ||
            lengthAt(shape, 1) != operation.shape.lengths[1]) {
            [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray matrix addend must match the result matrix"];
        }
        // QUIRK: the addend broadcasts over the batch dimensions. Evidence: black box on macOS
        // 27.3, arm64 (tier 2). Test: mps-ndarray.
        for (NSUInteger d = 2; d < MAX(shape.rank, operation.shape.rank); d++) {
            NSUInteger length = lengthAt(shape, d);
            if (length != 1 && length != lengthAt(operation.shape, d)) {
                [NSException raise:NSInvalidArgumentException format:@"Invalid MPSNDArray matrix addend batch shape"];
            }
        }
        operation.inputs[2] = c;
    }
    // GUESS: A quantized product allocates a Float32 result by default.
    operation.type = quantized ? MPSDataTypeFloat32 : sources[0].dataType;
    return operation;
}

static void encodeQuantization(NSCoder *coder, MPSNDArrayQuantization config, NSString *key) {
    [coder encodeInteger:config.scheme forKey:[key stringByAppendingString:@".scheme"]];
    [coder encodeInt64:config.type forKey:[key stringByAppendingString:@".type"]];
    [coder encodeInt64:(int64_t)config.vectorAxis forKey:[key stringByAppendingString:@".axis"]];
    [coder encodeInt64:config.flags forKey:[key stringByAppendingString:@".flags"]];
}

static MPSNDArrayQuantization decodeQuantization(NSCoder *coder, NSString *key) {
    return (MPSNDArrayQuantization){
        .scheme = (MPSNDArrayQuantizationScheme)[coder decodeIntegerForKey:[key stringByAppendingString:@".scheme"]],
        .type = (MPSDataType)[coder decodeInt64ForKey:[key stringByAppendingString:@".type"]],
        .vectorAxis = (NSUInteger)[coder decodeInt64ForKey:[key stringByAppendingString:@".axis"]],
        .flags = (uint32_t)[coder decodeInt64ForKey:[key stringByAppendingString:@".flags"]]
    };
}

@interface MPSNDArrayMatrixMultiplication (MPSNDArrayArithmeticSubclass)
- (MPSNDArrayArithmetic)mpsMultiplication:(NSArray<MPSNDArray *> *)sources;
@end

@implementation MPSNDArrayMatrixMultiplication
@synthesize alpha = _alpha;
@synthesize beta = _beta;

- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)count {
    if ((self = [super initWithDevice:device sourceCount:count])) {
        _alpha = 1.0;
        _beta = 1.0;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _alpha = [coder decodeDoubleForKey:@"ndarray.alpha"];
        _beta = [coder decodeDoubleForKey:@"ndarray.beta"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeDouble:_alpha forKey:@"ndarray.alpha"];
    [coder encodeDouble:_beta forKey:@"ndarray.beta"];
}

- (void)mpsCopySettingsToKernel:(MPSNDArrayMultiaryBase *)copy {
    [super mpsCopySettingsToKernel:copy];
    MPSNDArrayMatrixMultiplication *matrix = (MPSNDArrayMatrixMultiplication *)copy;
    matrix.alpha = self.alpha;
    matrix.beta = self.beta;
}

- (MPSNDArrayArithmetic)mpsMultiplication:(NSArray<MPSNDArray *> *)sources {
    return multiplication(sources, (MPSNDArrayQuantization){0}, (MPSNDArrayQuantization){0}, NO, self.alpha, self.beta);
}

- (MPSNDArrayDescriptor *)destinationArrayDescriptorForSourceArrays:(NSArray<MPSNDArray *> *)sources sourceState:(MPSState *)state {
    [self mpsCheckSources:sources];
    return descriptorForOperation([self mpsMultiplication:sources]);
}

- (void)mpsEncodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                        sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    encodeArithmetic(self, [self mpsMultiplication:sources], commandBuffer, encoder, destination);
}
@end

@implementation MPSNDArrayQuantizedMatrixMultiplication {
    MPSNDArrayQuantization _left;
    MPSNDArrayQuantization _right;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device leftQuantizationDescriptor:(MPSNDArrayQuantizationDescriptor *)left
    rightQuantizationDescriptor:(MPSNDArrayQuantizationDescriptor *)right {
    MPSNDArrayQuantization a = left ? left.mpsQuantization : (MPSNDArrayQuantization){0};
    MPSNDArrayQuantization b = right ? right.mpsQuantization : (MPSNDArrayQuantization){0};
    if ((self = [super initWithDevice:device sourceCount:2 + auxCount(a) + auxCount(b)])) {
        _left = a;
        _right = b;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _left = decodeQuantization(coder, @"ndarray.left");
        _right = decodeQuantization(coder, @"ndarray.right");
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    encodeQuantization(coder, _left, @"ndarray.left");
    encodeQuantization(coder, _right, @"ndarray.right");
}

- (void)mpsCopySettingsToKernel:(MPSNDArrayMultiaryBase *)copy {
    [super mpsCopySettingsToKernel:copy];
    MPSNDArrayQuantizedMatrixMultiplication *matrix = (MPSNDArrayQuantizedMatrixMultiplication *)copy;
    matrix->_left = _left;
    matrix->_right = _right;
}

- (MPSNDArrayArithmetic)mpsMultiplication:(NSArray<MPSNDArray *> *)sources {
    return multiplication(sources, _left, _right, YES, self.alpha, self.beta);
}
@end

@implementation MPSNDArrayAffineInt4Dequantize {
    MPSNDArrayQuantization _config;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device quantizationDescriptor:(MPSNDArrayAffineQuantizationDescriptor *)descriptor {
    MPSNDArrayQuantization config = descriptor.mpsQuantization;
    if (config.scheme != MPSNDArrayQuantizationTypeAffine ||
        !(config.type == MPSDataTypeUInt4 || config.type == MPSDataTypeInt4)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArrayAffineInt4Dequantize requires a four-bit affine descriptor"];
    }
    if ((self = [super initWithDevice:device sourceCount:1 + auxCount(config)])) {
        _config = config;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _config = decodeQuantization(coder, @"ndarray.affine");
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    encodeQuantization(coder, _config, @"ndarray.affine");
}

- (void)mpsCopySettingsToKernel:(MPSNDArrayMultiaryBase *)copy {
    [super mpsCopySettingsToKernel:copy];
    ((MPSNDArrayAffineInt4Dequantize *)copy)->_config = _config;
}

- (MPSNDArrayDescriptor *)destinationArrayDescriptorForSourceArrays:(NSArray<MPSNDArray *> *)sources sourceState:(MPSState *)state {
    [self mpsCheckSources:sources];
    return descriptorForOperation(dequantization(sources, _config));
}

- (void)mpsEncodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                        sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    encodeArithmetic(self, dequantization(sources, _config), commandBuffer, encoder, destination);
}
@end

static MPSNDArrayArithmetic lookup(NSArray<MPSNDArray *> *sources, NSUInteger vectorAxis) {
    checkCount(sources, 2);
    return dequantization(sources, (MPSNDArrayQuantization){
        .type = sources[0].dataType, .scheme = MPSNDArrayQuantizationTypeLUT, .vectorAxis = vectorAxis
    });
}

@implementation MPSNDArrayLUTDequantize
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device sourceCount:2];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}

- (MPSNDArrayDescriptor *)destinationArrayDescriptorForSourceArrays:(NSArray<MPSNDArray *> *)sources sourceState:(MPSState *)state {
    [self mpsCheckSources:sources];
    return descriptorForOperation(lookup(sources, NSUIntegerMax));
}

- (void)mpsEncodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                        sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    encodeArithmetic(self, lookup(sources, NSUIntegerMax), commandBuffer, encoder, destination);
}
@end

@implementation MPSNDArrayVectorLUTDequantize
@synthesize vectorAxis = _vectorAxis;

- (instancetype)initWithDevice:(id<MTLDevice>)device axis:(NSUInteger)axis {
    if (axis >= 4) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"The vector lookup axis must be below four"];
    }
    if ((self = [super initWithDevice:device sourceCount:2])) {
        _vectorAxis = axis;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        self.vectorAxis = (NSUInteger)[coder decodeInt64ForKey:@"ndarray.vectorAxis"];
    }
    return self;
}

- (void)setVectorAxis:(NSUInteger)axis {
    if (axis >= 4) {
        [NSException raise:NSInvalidArgumentException format:@"The vector lookup axis must be below four"];
    }
    _vectorAxis = axis;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:(int64_t)_vectorAxis forKey:@"ndarray.vectorAxis"];
}

- (void)mpsCopySettingsToKernel:(MPSNDArrayMultiaryBase *)copy {
    [super mpsCopySettingsToKernel:copy];
    ((MPSNDArrayVectorLUTDequantize *)copy).vectorAxis = _vectorAxis;
}

- (MPSNDArrayDescriptor *)destinationArrayDescriptorForSourceArrays:(NSArray<MPSNDArray *> *)sources sourceState:(MPSState *)state {
    [self mpsCheckSources:sources];
    return descriptorForOperation(lookup(sources, _vectorAxis));
}

- (void)mpsEncodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                        sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    encodeArithmetic(self, lookup(sources, _vectorAxis), commandBuffer, encoder, destination);
}
@end

#else
@implementation MPSNDArrayMatrixMultiplication
@end
@implementation MPSNDArrayQuantizedMatrixMultiplication
- (instancetype)initWithDevice:(id<MTLDevice>)device leftQuantizationDescriptor:(MPSNDArrayQuantizationDescriptor *)left
    rightQuantizationDescriptor:(MPSNDArrayQuantizationDescriptor *)right {
    [self release];
    return nil;
}
@end
@implementation MPSNDArrayAffineInt4Dequantize
- (instancetype)initWithDevice:(id<MTLDevice>)device
    quantizationDescriptor:(MPSNDArrayAffineQuantizationDescriptor *)descriptor {
    [self release];
    return nil;
}
@end
@implementation MPSNDArrayLUTDequantize
@end
@implementation MPSNDArrayVectorLUTDequantize
- (instancetype)initWithDevice:(id<MTLDevice>)device axis:(NSUInteger)axis {
    [self release];
    return nil;
}
@end
#endif
