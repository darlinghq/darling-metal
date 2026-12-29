// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSMatrixCompute.h"

#if __OBJC2__
static NSString *const factorization = @""
#include "mps/matrix-compute.metal.inc"
#include "mps/matrix-factorization.metal.inc"
;

static MPSMatrixBinding bindPivots(MPSKernel *kernel, id<MTLCommandBuffer> command,
    MPSMatrix *pivots, NSUInteger order) {
    MPSMatrixRequire(pivots.rows == 1 && pivots.columns == order,
        @"MPS LU requires one pivot row with one UInt32 entry per step");
    return MPSMatrixBind(kernel, command, pivots, MTLOriginMake(0, 0, 0), 1, order, MPSMatrixIndex);
}

static void encodeFactor(MPSMatrixUnaryKernel *kernel, id<MTLCommandBuffer> command, MPSMatrixConfiguration config,
    MPSMatrix *source, MPSMatrix *result, MPSMatrix *pivots, id<MTLBuffer> status) {
    MPSMatrixBinding bindings[] = {
        MPSMatrixBind(kernel, command, source, kernel.sourceMatrixOrigin, config.rows, config.columns, MPSMatrixFloat),
        MPSMatrixBind(kernel, command, result, kernel.resultMatrixOrigin, config.rows, config.columns, MPSMatrixFloat),
        pivots ? bindPivots(kernel, command, pivots, MIN(config.rows, config.columns)) : (MPSMatrixBinding){0},
        {0},
        MPSMatrixScratch(kernel, config.rows, config.columns),
    };
    NSUInteger start = kernel.batchStart, batches = MPSMatrixBatchCount(start, kernel.batchSize, bindings, 3);
    MPSMatrixRequire(MPSMatrixExactOrDisjoint(bindings[0], bindings[1], start, batches),
        @"MPS decomposition requires exact in-place or disjoint storage");
    if (status) {
        MPSMatrixRequire(status.device == kernel.device && sizeof(int32_t) <= status.length,
            @"MPS decomposition status buffer is too small or belongs to a different device");
        MPSMatrixRequire(status != source.data && status != result.data && status != pivots.data,
            @"MPS decomposition status must have separate storage");
        bindings[3] = (MPSMatrixBinding){status, 0, 0, 0, {0}};
    }
    MPSMatrixRequire(!pivots || (pivots.data != source.data && pivots.data != result.data),
        @"MPS decomposition pivots must have separate storage");
    id<MTLComputePipelineState> pipeline = MPSMatrixPipeline(kernel, factorization, @"mps_matrix_factor");
    for (NSUInteger batch = start; batch < start + batches; ++batch) {
        // QUIRK: a batch writes one status word, that of its first matrix; the rest of the buffer keeps its contents.
        // Undocumented; observed on macOS 27.3, arm64 (tier 2), with a batch starting at matrix 0. Test: mps_matrix_kernels.
        MPSMatrixConfiguration pass = config;
        if (status && batch == start) pass.flags |= 8;
        MPSMatrixDispatch(kernel, command, pipeline, MPSMatrixMakePass(pass), bindings, 5, batch, 1, 1, 1);
    }
    [source mpsConsumeRead];
}

static void encodeSolve(MPSMatrixBinaryKernel *kernel, id<MTLCommandBuffer> command, MPSMatrixConfiguration config,
    MPSMatrix *factor, MPSMatrix *rhs, MPSMatrix *pivots, MPSMatrix *result) {
    BOOL right = (config.flags & 8u) != 0;
    NSUInteger order = config.rows, systems = config.columns;
    MPSMatrixBinding bindings[] = {
        MPSMatrixBind(kernel, command, factor, kernel.primarySourceMatrixOrigin, order, order, MPSMatrixFloat),
        MPSMatrixBind(kernel, command, rhs, kernel.secondarySourceMatrixOrigin, right ? systems : order, right ? order : systems, MPSMatrixFloat),
        pivots ? bindPivots(kernel, command, pivots, order) : (MPSMatrixBinding){0},
        MPSMatrixBind(kernel, command, result, kernel.resultMatrixOrigin, right ? systems : order, right ? order : systems, MPSMatrixFloat),
        MPSMatrixScratch(kernel, systems, order),
    };
    NSUInteger start = kernel.batchStart, batches = MPSMatrixBatchCount(start, kernel.batchSize, bindings, 4);
    MPSMatrixRequire(MPSMatrixDisjoint(bindings[0], bindings[3], start, batches) &&
        MPSMatrixDisjoint(bindings[2], bindings[3], start, batches),
        @"MPS solve factors and pivots must have storage separate from the solution");
    MPSMatrixRequire(MPSMatrixExactOrDisjoint(bindings[1], bindings[3], start, batches),
        @"MPS solve in-place results must match the right-hand side region");
    id<MTLComputePipelineState> pipeline = MPSMatrixPipeline(kernel, factorization, @"mps_matrix_solve");
    for (NSUInteger batch = start; batch < start + batches; ++batch) {
        MPSMatrixDispatch(kernel, command, pipeline, MPSMatrixMakePass(config), bindings, 5, batch, 1, systems, 1);
    }
    MPSMatrixConsume((id[]){factor, rhs, pivots}, 3);
}
#endif

@implementation MPSMatrixDecompositionCholesky {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device lower:(BOOL)lower order:(NSUInteger)order {
    if ((self = [super initWithDevice:device])) {
        _config = (MPSMatrixConfiguration){.rows = order, .columns = order, .flags = 1u | (lower ? 2u : 0u)};
    }
    return self;
}
MPS_MATRIX_CONFIG_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command sourceMatrix:(MPSMatrix *)source
                 resultMatrix:(MPSMatrix *)result status:(id<MTLBuffer>)status {
    encodeFactor(self, command, _config, source, result, nil, status);
}
#else
- (instancetype)initWithDevice:(id<MTLDevice>)device lower:(BOOL)lower order:(NSUInteger)order {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
                  resultMatrix:(MPSMatrix *)resultMatrix status:(nullable id<MTLBuffer>)status {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixDecompositionLU {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device rows:(NSUInteger)rows columns:(NSUInteger)columns {
    if ((self = [super initWithDevice:device])) {
        _config = (MPSMatrixConfiguration){.rows = rows, .columns = columns};
    }
    return self;
}
MPS_MATRIX_CONFIG_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command sourceMatrix:(MPSMatrix *)source
                 resultMatrix:(MPSMatrix *)result pivotIndices:(MPSMatrix *)pivots status:(id<MTLBuffer>)status {
    MPSMatrixRequire(pivots != nil, @"MPS LU decomposition requires a pivot matrix");
    encodeFactor(self, command, _config, source, result, pivots, status);
}
#else
- (instancetype)initWithDevice:(id<MTLDevice>)device rows:(NSUInteger)rows columns:(NSUInteger)columns {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
                  resultMatrix:(MPSMatrix *)resultMatrix pivotIndices:(MPSMatrix *)pivotIndices
                         status:(nullable id<MTLBuffer>)status {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixSolveCholesky {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device upper:(BOOL)upper order:(NSUInteger)order
         numberOfRightHandSides:(NSUInteger)systems {
    if ((self = [super initWithDevice:device])) {
        _config = (MPSMatrixConfiguration){.rows = order, .columns = systems, .interior = 1,
            .alpha = 1, .flags = upper ? 1u : 0u};
    }
    return self;
}
MPS_MATRIX_CONFIG_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command sourceMatrix:(MPSMatrix *)factor
            rightHandSideMatrix:(MPSMatrix *)rhs solutionMatrix:(MPSMatrix *)result {
    encodeSolve(self, command, _config, factor, rhs, nil, result);
}
#else
- (instancetype)initWithDevice:(id<MTLDevice>)device upper:(BOOL)upper order:(NSUInteger)order
         numberOfRightHandSides:(NSUInteger)numberOfRightHandSides {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
            rightHandSideMatrix:(MPSMatrix *)rightHandSideMatrix

                 solutionMatrix:(MPSMatrix *)solutionMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixSolveLU {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device transpose:(BOOL)transpose order:(NSUInteger)order
         numberOfRightHandSides:(NSUInteger)systems {
    if ((self = [super initWithDevice:device])) {
        _config = (MPSMatrixConfiguration){.rows = order, .columns = systems, .interior = 2,
            .alpha = 1, .flags = transpose ? 2u : 0u};
    }
    return self;
}
MPS_MATRIX_CONFIG_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command sourceMatrix:(MPSMatrix *)factor
            rightHandSideMatrix:(MPSMatrix *)rhs pivotIndices:(MPSMatrix *)pivots solutionMatrix:(MPSMatrix *)result {
    MPSMatrixRequire(pivots != nil, @"MPS LU solve requires the pivot matrix");
    encodeSolve(self, command, _config, factor, rhs, pivots, result);
}
#else
- (instancetype)initWithDevice:(id<MTLDevice>)device transpose:(BOOL)transpose order:(NSUInteger)order
         numberOfRightHandSides:(NSUInteger)numberOfRightHandSides {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
            rightHandSideMatrix:(MPSMatrix *)rightHandSideMatrix
                   pivotIndices:(MPSMatrix *)pivotIndices

                 solutionMatrix:(MPSMatrix *)solutionMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixSolveTriangular {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device right:(BOOL)right upper:(BOOL)upper transpose:(BOOL)transpose
                           unit:(BOOL)unit order:(NSUInteger)order numberOfRightHandSides:(NSUInteger)systems alpha:(double)alpha {
    if ((self = [super initWithDevice:device])) {
        _config = (MPSMatrixConfiguration){.rows = order, .columns = systems, .alpha = alpha,
            .flags = (upper ? 1u : 0u) | (transpose ? 2u : 0u) | (unit ? 4u : 0u) | (right ? 8u : 0u)};
    }
    return self;
}
MPS_MATRIX_CONFIG_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command sourceMatrix:(MPSMatrix *)factor
            rightHandSideMatrix:(MPSMatrix *)rhs solutionMatrix:(MPSMatrix *)result {
    encodeSolve(self, command, _config, factor, rhs, nil, result);
}
#else
- (instancetype)initWithDevice:(id<MTLDevice>)device right:(BOOL)right upper:(BOOL)upper transpose:(BOOL)transpose unit:(BOOL)unit order:(NSUInteger)order
         numberOfRightHandSides:(NSUInteger)numberOfRightHandSides alpha:(double)alpha {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
            rightHandSideMatrix:(MPSMatrix *)rightHandSideMatrix

                 solutionMatrix:(MPSMatrix *)solutionMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end
