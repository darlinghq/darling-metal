// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <objc/runtime.h>
#include <float.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

// AssertMacros.h, which Foundation brings in, has a macro of this name
#undef check

static int failures;

static void check(const char *label, BOOL matches) {
    printf("%s %s\n", matches ? "PASS" : "FAIL", label);
    failures += !matches;
}

static void testSurface(void) {
    const struct { const char *name, *parent; const char **selectors; } cases[] = {
#include "mps_matrix_api.inc"
    };
    for (NSUInteger i = 0; i < sizeof(cases) / sizeof(*cases); ++i) {
        Class cls = NSClassFromString([NSString stringWithUTF8String:cases[i].name]);
        check(cases[i].name, cls && class_getSuperclass(cls) == objc_getClass(cases[i].parent));
#if !__OBJC2__
        continue; // macOS has no 32-bit MetalPerformanceShaders, so only the names exist here
#endif
        for (const char **item = cases[i].selectors; *item; ++item) {
            SEL selector = sel_registerName(*item + 1);
            BOOL present = **item == '+' ? class_getClassMethod(cls, selector) != NULL :
                class_getInstanceMethod(cls, selector) != NULL;
            if (!present) check(*item, NO);
        }
    }
}

static void expectInvalid(const char *label, void (^encode)(void)) {
    BOOL rejected = NO;
    @try {
        encode();
    } @catch (NSException *exception) {
        rejected = [exception.name isEqualToString:NSInvalidArgumentException];
    }
    check(label, rejected);
}

static void finish(id<MTLCommandBuffer> command) {
    [command commit];
    [command waitUntilCompleted];
    check("matrix command completed", command.status == MTLCommandBufferStatusCompleted);
}

static MPSMatrix *matrix(id<MTLDevice> device, NSUInteger rows, NSUInteger columns,
                         NSUInteger batches, MPSDataType type) {
    NSUInteger stride = (columns + 3) * sizeof(uint32_t);
    NSUInteger batchStride = (rows + 2) * stride;
    MPSMatrixDescriptor *descriptor = [MPSMatrixDescriptor matrixDescriptorWithRows:rows columns:columns matrices:batches
         rowBytes:stride matrixBytes:batchStride dataType:type];
    id<MTLBuffer> data = [[device newBufferWithLength:16 + batchStride * batches options:MTLResourceStorageModeShared] autorelease];
    memset(data.contents, 0, data.length);
    return [[[MPSMatrix alloc] initWithBuffer:data offset:16 descriptor:descriptor] autorelease];
}

static MPSVector *vector(id<MTLDevice> device, NSUInteger length, NSUInteger batches) {
    MPSVectorDescriptor *descriptor = [MPSVectorDescriptor vectorDescriptorWithLength:length vectors:batches
        vectorBytes:(length + 4) * sizeof(float) dataType:MPSDataTypeFloat32];
    return [[[MPSVector alloc] initWithDevice:device descriptor:descriptor] autorelease];
}

static uint8_t *element(MPSMatrix *matrix, NSUInteger b, NSUInteger r, NSUInteger c) {
    return (uint8_t *)matrix.data.contents + matrix.offset + b * matrix.matrixBytes + r * matrix.rowBytes +
        c * ((matrix.dataType & 0xffffu) / 8u);
}

static float *cell(MPSMatrix *matrix, NSUInteger b, NSUInteger r, NSUInteger c) {
    return (float *)element(matrix, b, r, c);
}

static float *values(MPSVector *vector, NSUInteger batch) {
    return (float *)((uint8_t *)vector.data.contents + vector.offset + batch * vector.vectorBytes);
}

static void testProducts(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSMatrix *a = matrix(device, 4, 5, 3, MPSDataTypeFloat16);
    MPSMatrix *b = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *out = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MTLOrigin origin = MTLOriginMake(1, 2, 0);
    for (NSUInteger batch = 1; batch < 3; ++batch) {
        for (NSUInteger k = 1; k < 4; ++k) {
            *(uint16_t *)element(a, batch, k, 2) = 0x4000;
            *cell(b, batch, 1, k + 1) = (float)batch;
        }
        *cell(out, batch, 1, 2) = 4;
    }
    *cell(out, 0, 1, 2) = 31;
    MPSMatrixMultiplication *product = [[[MPSMatrixMultiplication alloc] initWithDevice:device
        transposeLeft:YES transposeRight:YES resultRows:1 resultColumns:1 interiorColumns:3 alpha:2 beta:0.5] autorelease];
    product.leftMatrixOrigin = origin;
    product.rightMatrixOrigin = origin;
    product.resultMatrixOrigin = origin;
    product.batchStart = 1;
    product.batchSize = 2;
    product.label = @"matrix regression";
    MPSMatrixMultiplication *copy = [[product copyWithZone:NULL device:device] autorelease];
    check("product copy preserves label, origins and batch range", [copy.label isEqualToString:product.label] &&
        copy.leftMatrixOrigin.x == 1 && copy.batchStart == 1 && copy.batchSize == 2);
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:copy requiringSecureCoding:YES error:&error];
    MPSMatrixMultiplication *decoded = archive ? [MPSKeyedUnarchiver unarchivedObjectOfClass:[MPSMatrixMultiplication class]
        fromData:archive device:device error:&error] : nil;
    check("product secure coding preserves configuration", decoded != nil && error == nil && decoded.device == device &&
        decoded.batchSize == 2 && decoded.resultMatrixOrigin.y == 2 && [decoded.label isEqualToString:product.label]);
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [(decoded ?: copy) encodeToCommandBuffer:command leftMatrix:a rightMatrix:b resultMatrix:out];
    finish(command);
    check("batched mixed-precision matrix multiply", *cell(out, 0, 1, 2) == 31 &&
        *cell(out, 1, 1, 2) == 14 && *cell(out, 2, 1, 2) == 26 && *cell(out, 2, 1, 3) == 0);

    MPSVector *x = vector(device, 5, 3), *y = vector(device, 5, 3);
    for (NSUInteger batch = 1; batch < 3; ++batch) {
        for (NSUInteger i = 1; i < 4; ++i) values(x, batch)[i] = (float)i;
    }
    MPSMatrixVectorMultiplication *matvec = [[[MPSMatrixVectorMultiplication alloc] initWithDevice:device
        transpose:YES rows:1 columns:3 alpha:1 beta:0] autorelease];
    matvec.primarySourceMatrixOrigin = origin;
    matvec.secondarySourceMatrixOrigin = MTLOriginMake(1, 0, 0);
    matvec.resultMatrixOrigin = MTLOriginMake(2, 0, 0);
    matvec.batchStart = 1;
    matvec.batchSize = 2;
    command = [queue commandBuffer];
    [matvec encodeToCommandBuffer:command inputMatrix:a inputVector:x resultVector:y];
    finish(command);
    check("batched matrix-vector multiplication", values(y, 1)[2] == 12 && values(y, 2)[2] == 12 && values(y, 2)[1] == 0);
}

static void testReductions(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSMatrix *input = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *output = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *gradient = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *indices = matrix(device, 4, 5, 3, MPSDataTypeUInt32);
    MTLOrigin origin = MTLOriginMake(1, 2, 0);
    for (NSUInteger batch = 1; batch < 3; ++batch) {
        *cell(input, batch, 1, 2) = (float)batch;
        *cell(input, batch, 1, 3) = (float)batch + 1;
        *cell(input, batch, 1, 4) = (float)batch + 2;
    }
    for (NSUInteger log = 0; log < 2; ++log) {
        MPSMatrixSoftMax *kernel = [[[(log ? [MPSMatrixLogSoftMax class] : [MPSMatrixSoftMax class]) alloc]
            initWithDevice:device] autorelease];
        kernel.sourceRows = 1;
        kernel.sourceColumns = 3;
        kernel.batchStart = 1;
        kernel.batchSize = 2;
        kernel.sourceMatrixOrigin = origin;
        kernel.resultMatrixOrigin = origin;
        MPSMatrixSoftMaxGradient *backward = [[[(log ? [MPSMatrixLogSoftMaxGradient class] : [MPSMatrixSoftMaxGradient class]) alloc]
            initWithDevice:device] autorelease];
        backward.sourceRows = 1;
        backward.sourceColumns = 3;
        backward.batchStart = 1;
        backward.batchSize = 2;
        backward.primarySourceMatrixOrigin = origin;
        backward.secondarySourceMatrixOrigin = origin;
        backward.resultMatrixOrigin = origin;
        id<MTLCommandBuffer> command = [queue commandBuffer];
        [kernel encodeToCommandBuffer:command inputMatrix:input resultMatrix:output];
        [backward encodeToCommandBuffer:command gradientMatrix:input forwardOutputMatrix:output resultMatrix:gradient];
        finish(command);
        double sum = 0, derivativeSum = 0;
        for (NSUInteger c = 2; c < 5; ++c) {
            float y = *cell(output, 2, 1, c);
            sum += log ? exp(y) : y;
            derivativeSum += *cell(gradient, 2, 1, c);
        }
        check(log ? "log softmax and gradient" : "softmax and gradient",
            fabs(sum - 1) < 0.0001 && fabs(derivativeSum) < 0.0001 && *cell(output, 0, 1, 2) == 0);
    }
    MPSMatrixFindTopK *top = [[[MPSMatrixFindTopK alloc] initWithDevice:device numberOfTopKValues:2] autorelease];
    top.sourceRows = 1;
    top.sourceColumns = 3;
    top.sourceMatrixOrigin = origin;
    top.resultMatrixOrigin = origin;
    top.batchStart = 1;
    top.batchSize = 2;
    top.indexOffset = 5;
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [top encodeToCommandBuffer:command inputMatrix:input resultIndexMatrix:indices resultValueMatrix:output];
    finish(command);
    check("top-k result values and indices", *cell(output, 2, 1, 2) == 4 &&
        *(uint32_t *)element(indices, 2, 1, 2) == 7 && *(uint32_t *)element(indices, 1, 1, 3) == 6);
}

static void testFactorizations(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSMatrix *a = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *factor = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *rhs = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *solution = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *pivots = matrix(device, 1, 2, 3, MPSDataTypeUInt32);
    id<MTLBuffer> status = [[device newBufferWithLength:3 * sizeof(int32_t) options:MTLResourceStorageModeShared] autorelease];
    MTLOrigin origin = MTLOriginMake(1, 2, 0);
    for (NSUInteger batch = 1; batch < 3; ++batch) {
        *cell(a, batch, 1, 2) = 4;
        *cell(a, batch, 2, 3) = 9;
        *cell(rhs, batch, 1, 2) = 8;
        *cell(rhs, batch, 2, 2) = 18;
    }
    MPSMatrixDecompositionCholesky *cholesky = [[[MPSMatrixDecompositionCholesky alloc] initWithDevice:device lower:YES order:2] autorelease];
    MPSMatrixDecompositionLU *lu = [[[MPSMatrixDecompositionLU alloc] initWithDevice:device rows:2 columns:2] autorelease];
    MPSMatrixSolveCholesky *solveCholesky = [[[MPSMatrixSolveCholesky alloc] initWithDevice:device upper:NO order:2
        numberOfRightHandSides:1] autorelease];
    MPSMatrixSolveLU *solveLU = [[[MPSMatrixSolveLU alloc] initWithDevice:device transpose:NO order:2
        numberOfRightHandSides:1] autorelease];
    MPSMatrixSolveTriangular *solveTriangular = [[[MPSMatrixSolveTriangular alloc] initWithDevice:device right:NO
        upper:YES transpose:NO unit:NO order:2 numberOfRightHandSides:1 alpha:1] autorelease];
    for (MPSMatrixUnaryKernel *kernel in @[cholesky, lu]) {
        kernel.sourceMatrixOrigin = origin;
        kernel.resultMatrixOrigin = origin;
        kernel.batchStart = 1;
        kernel.batchSize = 2;
    }
    for (MPSMatrixBinaryKernel *kernel in @[solveCholesky, solveLU, solveTriangular]) {
        kernel.primarySourceMatrixOrigin = origin;
        kernel.secondarySourceMatrixOrigin = origin;
        kernel.resultMatrixOrigin = origin;
        kernel.batchStart = 1;
        kernel.batchSize = 2;
    }
    id<MTLCommandBuffer> command = [queue commandBuffer];
    int32_t *statusWords = status.contents;
    memset(statusWords, 0x77, status.length);
    [cholesky encodeToCommandBuffer:command sourceMatrix:a resultMatrix:factor status:status];
    [solveCholesky encodeToCommandBuffer:command sourceMatrix:factor rightHandSideMatrix:rhs solutionMatrix:solution];
    finish(command);
    check("Cholesky decomposition and solve", statusWords[0] == 0 && statusWords[1] == 0x77777777 && statusWords[2] == 0x77777777 &&
        *cell(factor, 2, 2, 3) == 3 && *cell(solution, 1, 1, 2) == 2 && *cell(solution, 2, 2, 2) == 2);
    memset(statusWords, 0x77, status.length);
    command = [queue commandBuffer];
    [lu encodeToCommandBuffer:command sourceMatrix:a resultMatrix:factor pivotIndices:pivots status:status];
    [solveLU encodeToCommandBuffer:command sourceMatrix:factor rightHandSideMatrix:rhs pivotIndices:pivots solutionMatrix:solution];
    finish(command);
    check("LU decomposition and solve", statusWords[0] == 0 && statusWords[1] == 0x77777777 && statusWords[2] == 0x77777777 &&
        *cell(factor, 2, 2, 3) == 9 && *cell(solution, 2, 2, 2) == 2);
    command = [queue commandBuffer];
    [solveTriangular encodeToCommandBuffer:command sourceMatrix:a rightHandSideMatrix:rhs solutionMatrix:solution];
    finish(command);
    check("triangular solve", *cell(solution, 1, 1, 2) == 2 && *cell(solution, 2, 2, 2) == 2);
}

static void testLayers(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSMatrix *x = matrix(device, 4, 4, 3, MPSDataTypeFloat32);
    MPSMatrix *dy = matrix(device, 4, 4, 3, MPSDataTypeFloat32);
    MPSMatrix *y = matrix(device, 5, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *dx = matrix(device, 5, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *w = matrix(device, 3, 4, 3, MPSDataTypeFloat32);
    MPSMatrix *dw = matrix(device, 5, 5, 3, MPSDataTypeFloat32);
    MPSVector *mean = vector(device, 2, 3), *variance = vector(device, 2, 3), *db = vector(device, 2, 3);
    MTLOrigin origin = MTLOriginMake(1, 2, 0);
    for (NSUInteger b = 1; b < 3; ++b) {
        for (NSUInteger r = 1; r <= 3; ++r) {
            for (NSUInteger c = 2; c <= 3; ++c) {
                *cell(x, b, r, c) = (float)r * (c - 1);
                *cell(dy, b, r, c) = 1;
            }
        }
        *cell(w, b, 1, 2) = 2;
        *cell(w, b, 2, 3) = 1;
    }
    MPSMatrixNeuron *neuron = [[[MPSMatrixNeuron alloc] initWithDevice:device] autorelease];
    MPSMatrixNeuronGradient *neuronGradient = [[[MPSMatrixNeuronGradient alloc] initWithDevice:device] autorelease];
    MPSMatrixBatchNormalization *bn = [[[MPSMatrixBatchNormalization alloc] initWithDevice:device] autorelease];
    MPSMatrixBatchNormalizationGradient *bnGradient = [[[MPSMatrixBatchNormalizationGradient alloc] initWithDevice:device] autorelease];
    MPSMatrixFullyConnected *fc = [[[MPSMatrixFullyConnected alloc] initWithDevice:device] autorelease];
    MPSMatrixFullyConnectedGradient *fcGradient = [[[MPSMatrixFullyConnectedGradient alloc] initWithDevice:device] autorelease];
    for (id kernel in @[neuron, neuronGradient, bn, bnGradient, fc, fcGradient]) {
        [kernel setSourceNumberOfFeatureVectors:8];
        [kernel setSourceInputFeatureChannels:8];
        if ([kernel isKindOfClass:[MPSMatrixUnaryKernel class]]) {
            MPSMatrixUnaryKernel *unary = kernel;
            unary.sourceMatrixOrigin = unary.resultMatrixOrigin = origin;
            unary.batchStart = 1;
            unary.batchSize = 2;
        } else {
            MPSMatrixBinaryKernel *binary = kernel;
            binary.primarySourceMatrixOrigin = binary.secondarySourceMatrixOrigin = binary.resultMatrixOrigin = origin;
            binary.batchStart = 1;
            binary.batchSize = 2;
        }
    }
    [neuron setNeuronType:MPSCNNNeuronTypeLinear parameterA:2 parameterB:1 parameterC:0];
    [neuronGradient setNeuronType:MPSCNNNeuronTypeLinear parameterA:2 parameterB:1 parameterC:0];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [neuron encodeToCommandBuffer:command inputMatrix:x biasVector:nil resultMatrix:y];
    [neuronGradient encodeToCommandBuffer:command gradientMatrix:dy inputMatrix:x biasVector:nil
        resultGradientForDataMatrix:dx resultGradientForBiasVector:db];
    finish(command);
    check("neuron and data and bias gradients", *cell(y, 2, 3, 3) == 13 && *cell(dx, 1, 1, 2) == 2 && values(db, 2)[1] == 6);
    check("batch normalization default epsilon and statistics", bn.epsilon == FLT_MIN && !bn.computeStatistics);
    bn.computeStatistics = YES;
    bn.epsilon = bnGradient.epsilon = 0.125;
    command = [queue commandBuffer];
    [bn encodeToCommandBuffer:command inputMatrix:x meanVector:mean varianceVector:variance gammaVector:nil betaVector:nil resultMatrix:y];
    [bnGradient encodeToCommandBuffer:command gradientMatrix:dy inputMatrix:x meanVector:mean varianceVector:variance
        gammaVector:nil betaVector:nil resultGradientForDataMatrix:dx resultGradientForGammaVector:nil resultGradientForBetaVector:db];
    finish(command);
    check("batch normalization and gradients", values(mean, 2)[1] == 4 && *cell(y, 2, 2, 3) == 0 &&
        fabs(*cell(dx, 1, 1, 2)) < 0.001 && values(db, 2)[1] == 3);
    fc.sourceOutputFeatureChannels = fcGradient.sourceOutputFeatureChannels = 8;
    command = [queue commandBuffer];
    [fc encodeToCommandBuffer:command inputMatrix:x weightMatrix:w biasVector:nil resultMatrix:y];
    [fcGradient encodeGradientForDataToCommandBuffer:command gradientMatrix:dy weightMatrix:w resultGradientForDataMatrix:dx];
    [fcGradient encodeGradientForWeightsAndBiasToCommandBuffer:command gradientMatrix:dy inputMatrix:x
        resultGradientForWeightMatrix:dw resultGradientForBiasVector:db];
    finish(command);
    check("fully connected forward and gradients", *cell(y, 1, 3, 2) == 6 && *cell(dx, 2, 2, 2) == 2 &&
        *cell(dw, 1, 2, 3) == 12 && values(db, 2)[0] == 3);
}

static void testCombination(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSMatrix *x = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *y = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    MPSMatrix *result = matrix(device, 4, 5, 3, MPSDataTypeFloat32);
    for (NSUInteger b = 0; b < 3; ++b) {
        *cell(x, b, 1, 1) = (float)b + 2;
        *cell(y, b, 0, 0) = (float)b + 3;
    }
    MPSMatrixCopyDescriptor *descriptor = [MPSMatrixCopyDescriptor descriptorWithSourceMatrix:x destinationMatrix:y
        offsets:(MPSMatrixCopyOffsets){1, 1, 1, 2}];
    MPSMatrixCopy *copy = [[[MPSMatrixCopy alloc] initWithDevice:device copyRows:1 copyColumns:1
        sourcesAreTransposed:NO destinationsAreTransposed:NO] autorelease];
    MPSMatrixSum *sum = [[[MPSMatrixSum alloc] initWithDevice:device count:2 rows:3 columns:3 transpose:NO] autorelease];
    sum.resultMatrixOrigin = MTLOriginMake(1, 2, 0);
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [copy encodeToCommandBuffer:command copyDescriptor:descriptor];
    [sum encodeToCommandBuffer:command sourceMatrices:@[x, y] resultMatrix:result scaleVector:nil offsetVector:nil biasVector:nil startIndex:0];
    finish(command);
    check("matrix copy and sum with offsets", *cell(y, 2, 1, 2) == 4 &&
        *cell(result, 2, 1, 2) == 5 && *cell(result, 2, 2, 4) == 4 && *cell(result, 2, 0, 0) == 0);
}

static void testValidation(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSMatrix *x = matrix(device, 3, 5, 1, MPSDataTypeFloat32);
    MPSMatrix *y = matrix(device, 3, 5, 1, MPSDataTypeFloat32);
    MPSMatrix *half = matrix(device, 3, 5, 1, MPSDataTypeFloat16);
    MPSMatrixSoftMax *softmax = [[[MPSMatrixSoftMax alloc] initWithDevice:device] autorelease];
    expectInvalid("softmax rejects a mismatched output type", ^{
        [softmax encodeToCommandBuffer:[queue commandBuffer] inputMatrix:x resultMatrix:half];
    });
    MPSMatrixFindTopK *top = [[[MPSMatrixFindTopK alloc] initWithDevice:device numberOfTopKValues:2] autorelease];
    expectInvalid("top-k requires UInt32 indices and matching value type", ^{
        [top encodeToCommandBuffer:[queue commandBuffer] inputMatrix:x resultIndexMatrix:y resultValueMatrix:half];
    });
    top.numberOfTopKValues = 17;
    MPSMatrix *wide = matrix(device, 3, 20, 1, MPSDataTypeFloat32);
    MPSMatrix *wideResult = matrix(device, 3, 20, 1, MPSDataTypeFloat32);
    MPSMatrix *wideIndices = matrix(device, 3, 20, 1, MPSDataTypeUInt32);
    expectInvalid("top-k rejects k above 16", ^{
        [top encodeToCommandBuffer:[queue commandBuffer] inputMatrix:wide resultIndexMatrix:wideIndices resultValueMatrix:wideResult];
    });
    MPSMatrixDecompositionLU *lu = [[[MPSMatrixDecompositionLU alloc] initWithDevice:device rows:3 columns:5] autorelease];
    MPSMatrix *column = matrix(device, 3, 1, 1, MPSDataTypeUInt32);
    expectInvalid("LU requires a pivot row", ^{
        [lu encodeToCommandBuffer:[queue commandBuffer] sourceMatrix:x resultMatrix:y pivotIndices:column status:nil];
    });
    MPSMatrix *signedPivots = matrix(device, 1, 3, 1, MPSDataTypeInt32);
    expectInvalid("LU requires unsigned pivots", ^{
        [lu encodeToCommandBuffer:[queue commandBuffer] sourceMatrix:x resultMatrix:y pivotIndices:signedPivots status:nil];
    });
    MPSMatrixDecompositionCholesky *cholesky = [[[MPSMatrixDecompositionCholesky alloc] initWithDevice:device lower:YES order:2] autorelease];
    cholesky.resultMatrixOrigin = MTLOriginMake(0, 1, 0);
    expectInvalid("Cholesky rejects partially overlapping views in one batch", ^{
        [cholesky encodeToCommandBuffer:[queue commandBuffer] sourceMatrix:x resultMatrix:x status:nil];
    });
    MPSVectorDescriptor *layout = [MPSVectorDescriptor vectorDescriptorWithLength:9 dataType:MPSDataTypeUInt32];
    MPSVector *indices = [[[MPSVector alloc] initWithDevice:device descriptor:layout] autorelease];
    expectInvalid("matrix copy rejects a misaligned offset record", ^{
        [[[[MPSMatrixCopyDescriptor alloc] initWithSourceMatrices:@[x] destinationMatrices:@[y]
            offsetVector:indices offset:4] autorelease] class];
    });
    MPSMatrixCopyDescriptor *descriptor = [[[MPSMatrixCopyDescriptor alloc] initWithDevice:device count:2] autorelease];
    [descriptor setCopyOperationAtIndex:0 sourceMatrix:x destinationMatrix:y offsets:(MPSMatrixCopyOffsets){0}];
    [descriptor setCopyOperationAtIndex:1 sourceMatrix:y destinationMatrix:x offsets:(MPSMatrixCopyOffsets){0}];
    MPSMatrixCopy *copy = [[[MPSMatrixCopy alloc] initWithDevice:device copyRows:2 copyColumns:2
        sourcesAreTransposed:NO destinationsAreTransposed:NO] autorelease];
    expectInvalid("matrix copy rejects aliasing across operations", ^{
        [copy encodeToCommandBuffer:[queue commandBuffer] copyDescriptor:descriptor];
    });
    MPSMatrixSum *sum = [[[MPSMatrixSum alloc] initWithDevice:device count:1 rows:2 columns:2 transpose:NO] autorelease];
    MPSVectorDescriptor *halfLayout = [MPSVectorDescriptor vectorDescriptorWithLength:1 dataType:MPSDataTypeFloat16];
    MPSVector *scale = [[[MPSVector alloc] initWithDevice:device descriptor:halfLayout] autorelease];
    expectInvalid("matrix sum requires Float32 scales", ^{
        [sum encodeToCommandBuffer:[queue commandBuffer] sourceMatrices:@[x] resultMatrix:y scaleVector:scale
            offsetVector:nil biasVector:nil startIndex:0];
    });
}

static void testRandom(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSMatrix *x = matrix(device, 4, 7, 3, MPSDataTypeFloat32);
    MPSVector *y = vector(device, 8, 3);
    MPSMatrixRandomDistributionDescriptor *descriptor =
        [MPSMatrixRandomDistributionDescriptor uniformDistributionDescriptorWithMinimum:2 maximum:4];
    MPSMatrixRandom *defaultPhilox = [[[MPSMatrixRandomPhilox alloc] initWithDevice:device] autorelease];
    MPSMatrixRandom *defaultMTGP = [[[MPSMatrixRandomMTGP32 alloc] initWithDevice:device] autorelease];
    check("device-only random kernels generate default UInt32 words", defaultPhilox.destinationDataType == MPSDataTypeUInt32 &&
        defaultMTGP.destinationDataType == MPSDataTypeUInt32 && defaultPhilox.distributionType == MPSMatrixRandomDistributionDefault &&
        defaultMTGP.distributionType == MPSMatrixRandomDistributionDefault);
    MPSMatrixRandomDistributionDescriptor *snapshot = [[descriptor copy] autorelease];
    snapshot.minimum = 1;
    check("random distribution descriptor copy", snapshot.distributionType == descriptor.distributionType &&
        snapshot.maximum == descriptor.maximum && snapshot.minimum == 1 && descriptor.minimum == 2);
    expectInvalid("matrix random rejects Float16 destinations", ^{
        [[[[MPSMatrixRandomPhilox alloc] initWithDevice:device destinationDataType:MPSDataTypeFloat16 seed:0] autorelease] class];
    });
    MPSMatrixRandomPhilox *odd = [[[MPSMatrixRandomPhilox alloc] initWithDevice:device] autorelease];
    MPSMatrixDescriptor *tight = [MPSMatrixDescriptor matrixDescriptorWithRows:3 columns:3 rowBytes:12
        dataType:MPSDataTypeUInt32];
    MPSMatrix *nine = [[[MPSMatrix alloc] initWithDevice:device descriptor:tight] autorelease];
    expectInvalid("Philox refuses nine results in a matrix", ^{
        [odd encodeToCommandBuffer:[queue commandBuffer] destinationMatrix:nine];
    });
    MPSVector *seven = vector(device, 7, 1);
    expectInvalid("Philox refuses seven results in a vector", ^{
        MPSMatrixRandomPhilox *reals = [[[MPSMatrixRandomPhilox alloc] initWithDevice:device
            destinationDataType:MPSDataTypeFloat32 seed:0] autorelease];
        [reals encodeToCommandBuffer:[queue commandBuffer] destinationVector:seven];
    });
    MPSMatrixRandomPhilox *philox = [[[MPSMatrixRandomPhilox alloc] initWithDevice:device
        destinationDataType:MPSDataTypeFloat32 seed:5 distributionDescriptor:descriptor] autorelease];
    MPSMatrixRandomMTGP32 *mtgp = [[[MPSMatrixRandomMTGP32 alloc] initWithDevice:device
        destinationDataType:MPSDataTypeFloat32 seed:5 distributionDescriptor:descriptor] autorelease];
    for (MPSMatrixRandom *kernel in @[philox, mtgp]) {
        kernel.batchStart = 1;
        kernel.batchSize = 2;
        id<MTLCommandBuffer> command = [queue commandBuffer];
        [kernel encodeToCommandBuffer:command destinationMatrix:x];
        [kernel encodeToCommandBuffer:command destinationVector:y];
        if (kernel == mtgp) [mtgp synchronizeStateOnCommandBuffer:command];
        finish(command);
        check("random bounds and stream continuation", *cell(x, 0, 0, 0) == 0 && *cell(x, 1, 0, 0) >= 2 &&
            *cell(x, 2, 3, 6) < 4 && values(y, 2)[0] >= 2 && *cell(x, 1, 0, 0) != values(y, 1)[0]);
    }
}

// The two tests below expect what macOS 27.3 (arm64) gives.
static void testTopKMeasured(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const float input[2][8] = {{1, 5, 5, 3, 5, 2, 3, 0}, {1, NAN, 7, -INFINITY, NAN, INFINITY, 0, -0.0f}};
    const uint32_t indices[2][6] = {{4, 2, 1, 6, 3, 5}, {5, 2, 0, 6, 7, 0}};
    const float best[2][6] = {{5, 5, 5, 3, 3, 2}, {INFINITY, 7, 1, 0, -0.0f, 0}};
    MPSMatrix *source = matrix(device, 2, 8, 1, MPSDataTypeFloat32), *index = matrix(device, 2, 6, 1, MPSDataTypeUInt32);
    MPSMatrix *value = matrix(device, 2, 6, 1, MPSDataTypeFloat32);
    for (NSUInteger r = 0; r < 2; ++r)
        for (NSUInteger c = 0; c < 8; ++c)
            *cell(source, 0, r, c) = input[r][c];
    MPSMatrixFindTopK *top = [[[MPSMatrixFindTopK alloc] initWithDevice:device numberOfTopKValues:6] autorelease];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [top encodeToCommandBuffer:command inputMatrix:source resultIndexMatrix:index resultValueMatrix:value];
    finish(command);
    BOOL same = YES;
    for (NSUInteger r = 0; r < 2; ++r)
        for (NSUInteger c = 0; c < 6; ++c)
            same &= *(uint32_t *)element(index, 0, r, c) == indices[r][c] &&
                memcmp(cell(value, 0, r, c), &best[r][c], sizeof(float)) == 0;
    check("top-k ties, NaN, infinities and missing results", same);
}

static void testRandomMeasured(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const uint32_t first[2][6] = {{1713891541u, 3781805453u, 3159862348u, 2600524760u, 768504805u, 323543615u},
        {3710895380u, 2918555867u, 3874949922u, 3551840884u, 1299916284u, 3613319921u}};
    const uint32_t next[4] = {4175744164u, 1555169499u, 2980410603u, 159317863u};
    MPSMatrixRandomDistributionDescriptor *zero = [[[MPSMatrixRandomDistributionDescriptor alloc] init] autorelease];
    check("random distribution descriptor from -init is zero", zero.distributionType == 0 && zero.minimum == 0 &&
        zero.maximum == 0 && zero.mean == 0 && zero.standardDeviation == 0);
    MPSMatrixRandomDistributionDescriptor *descriptors[3] = {
        [MPSMatrixRandomDistributionDescriptor defaultDistributionDescriptor],
        [MPSMatrixRandomDistributionDescriptor uniformDistributionDescriptorWithMinimum:0 maximum:1],
        [MPSMatrixRandomDistributionDescriptor normalDistributionDescriptorWithMean:0 standardDeviation:1]};
    const float uniform[6] = {0.3990464f, 0.8805201f, 0.7357128f, 0.6054817f, 0.1789314f, 0.07533085f};
    const float normal[6] = {-0.2558161f, 1.177591f, 0.6301836f, 0.2675619f, -0.9194453f, -1.437198f};
    for (int kind = 0; kind < 3; ++kind) {
        MPSDataType type = kind ? MPSDataTypeFloat32 : MPSDataTypeUInt32;
        MPSMatrixRandomPhilox *philox = [[[MPSMatrixRandomPhilox alloc] initWithDevice:device destinationDataType:type seed:0
            distributionDescriptor:descriptors[kind]] autorelease];
        check("one batch by default", philox.batchSize == 1);
        // The words depend on the row stride, so these have the recommended one and not that of matrix().
        MPSMatrix *a = [[[MPSMatrix alloc] initWithDevice:device descriptor:[MPSMatrixDescriptor matrixDescriptorWithRows:2
            columns:6 rowBytes:32 dataType:type]] autorelease];
        MPSMatrix *b = [[[MPSMatrix alloc] initWithDevice:device descriptor:[MPSMatrixDescriptor matrixDescriptorWithRows:1
            columns:4 rowBytes:16 dataType:type]] autorelease];
        id<MTLCommandBuffer> command = [queue commandBuffer];
        [philox encodeToCommandBuffer:command destinationMatrix:a];
        [philox encodeToCommandBuffer:command destinationMatrix:b];
        finish(command);
        BOOL same = YES;
        for (NSUInteger c = 0; c < 6; ++c) {
            if (kind == 0)
                same &= *(uint32_t *)element(a, 0, 0, c) == first[0][c] && *(uint32_t *)element(a, 0, 1, c) == first[1][c] &&
                    (c >= 4 || *(uint32_t *)element(b, 0, 0, c) == next[c]);
            else
                same &= fabsf(*cell(a, 0, 0, c) - (kind == 1 ? uniform[c] : normal[c])) < 0.000001f;
        }
        check(kind == 0 ? "Philox words of two encodes" : kind == 1 ? "Philox uniform values" : "Philox normal values", same);
    }
}

static void testLayoutMeasured(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    check("row bytes", [MPSMatrixDescriptor rowBytesForColumns:1 dataType:MPSDataTypeFloat32] == 4 &&
        [MPSMatrixDescriptor rowBytesForColumns:13 dataType:MPSDataTypeFloat32] == 64 &&
        [MPSMatrixDescriptor rowBytesForColumns:1 dataType:MPSDataTypeFloat16] == 2 &&
        [MPSMatrixDescriptor rowBytesForColumns:4 dataType:MPSDataTypeFloat16] == 16 &&
        [MPSMatrixDescriptor rowBytesForColumns:5 dataType:MPSDataTypeUInt8] == 8 &&
        [MPSVectorDescriptor vectorBytesForLength:1 dataType:MPSDataTypeFloat32] == 4);

    const float values[3][3] = {{4, 2, 2}, {2, 5, 3}, {2, 3, 6}};
    const float factor[3][3] = {{2, 1, 1}, {1, 2, 1}, {1, 1, 2}};
    for (int lower = 0; lower < 2; ++lower) {
        MPSMatrix *source = matrix(device, 3, 3, 1, MPSDataTypeFloat32), *result = matrix(device, 3, 3, 1, MPSDataTypeFloat32);
        for (NSUInteger r = 0; r < 3; ++r)
            for (NSUInteger c = 0; c < 3; ++c)
                *cell(source, 0, r, c) = values[r][c];
        MPSMatrixDecompositionCholesky *cholesky = [[[MPSMatrixDecompositionCholesky alloc] initWithDevice:device
            lower:lower order:3] autorelease];
        id<MTLCommandBuffer> command = [queue commandBuffer];
        [cholesky encodeToCommandBuffer:command sourceMatrix:source resultMatrix:result status:nil];
        finish(command);
        BOOL same = YES;
        for (NSUInteger r = 0; r < 3; ++r)
            for (NSUInteger c = 0; c < 3; ++c)
                same &= fabsf(*cell(result, 0, r, c) - ((lower ? c <= r : r <= c) ? factor[r][c] : values[r][c])) < 0.00001f;
        check("Cholesky factor, and the source in the other triangle", same);
    }

    // The second matrix of the batch is not positive definite; its status is not reported.
    MPSMatrix *pair = matrix(device, 2, 2, 2, MPSDataTypeFloat32), *factors = matrix(device, 2, 2, 2, MPSDataTypeFloat32);
    const float two[2][4] = {{4, 2, 2, 5}, {1, 2, 2, 1}};
    for (NSUInteger b = 0; b < 2; ++b)
        for (NSUInteger i = 0; i < 4; ++i)
            *cell(pair, b, i / 2, i % 2) = two[b][i];
    id<MTLBuffer> statuses = [device newBufferWithLength:8 options:MTLResourceStorageModeShared];
    memset(statuses.contents, 0x77, 8);
    MPSMatrixDecompositionCholesky *batched = [[[MPSMatrixDecompositionCholesky alloc] initWithDevice:device lower:YES
        order:2] autorelease];
    batched.batchSize = 2;
    id<MTLCommandBuffer> factoring = [queue commandBuffer];
    [batched encodeToCommandBuffer:factoring sourceMatrix:pair resultMatrix:factors status:statuses];
    finish(factoring);
    check("one status word for a batch", ((int32_t *)statuses.contents)[0] == 0 &&
        ((int32_t *)statuses.contents)[1] == 0x77777777);
    [statuses release];

    // Three rows of five columns with room for eight: every row has eight numbers.
    id<MTLBuffer> buffer = [device newBufferWithLength:96 options:MTLResourceStorageModeShared];
    MPSMatrix *padded = [[[MPSMatrix alloc] initWithBuffer:buffer descriptor:[MPSMatrixDescriptor matrixDescriptorWithRows:3
        columns:5 rowBytes:32 dataType:MPSDataTypeUInt32]] autorelease];
    MPSMatrixRandomPhilox *philox = [[[MPSMatrixRandomPhilox alloc] initWithDevice:device destinationDataType:MPSDataTypeUInt32
        seed:0] autorelease];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [philox encodeToCommandBuffer:command destinationMatrix:padded];
    finish(command);
    const uint32_t *words = buffer.contents;
    check("Philox fills the padding of a row", words[0] == 1713891541u && words[5] == 323543615u &&
        words[8] == 3710895380u && words[16] == 479545526u && words[23] == 1667890165u);
    [buffer release];
}

int main(void) {
    @autoreleasepool {
        testSurface();
        id<MTLDevice> device = [MTLCreateSystemDefaultDevice() autorelease];
        if (!MPSSupportsMTLDevice(device)) {
            puts("SKIP matrix kernels require an MPS device");
            return failures ? 1 : 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        testProducts(device, queue);
        testReductions(device, queue);
        testFactorizations(device, queue);
        testLayers(device, queue);
        testCombination(device, queue);
        testValidation(device, queue);
        testRandom(device, queue);
        testTopKMeasured(device, queue);
        testRandomMeasured(device, queue);
        testLayoutMeasured(device, queue);
    }
    return failures != 0;
}
