// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSMatrixCompute.h"

#if __OBJC2__
static NSString *const reductions = @""
#include "mps/matrix-compute.metal.inc"
#include "mps/matrix-reductions.metal.inc"
;

static void encodeSoftMax(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSMatrixConfiguration config,
    MPSMatrix *input, MTLOrigin inputOrigin, MPSMatrix *forward, MTLOrigin forwardOrigin,
    MPSMatrix *result, MTLOrigin resultOrigin, NSUInteger start, NSUInteger batchSize) {
    MPSMatrixRequire(input.dataType == result.dataType && (!forward || forward.dataType == result.dataType),
        @"MPS softmax matrices must have the same floating-point data type");
    NSUInteger rows = config.rows, columns = config.columns;
    if (rows == NSUIntegerMax) rows = MPSMatrixExtent(input.rows, inputOrigin.x);
    if (columns == NSUIntegerMax) columns = MPSMatrixExtent(input.columns, inputOrigin.y);
    config.rows = rows;
    config.columns = columns;
    MPSMatrixBinding bindings[] = {
        MPSMatrixBind(kernel, command, input, inputOrigin, rows, columns, MPSMatrixFloat),
        forward ? MPSMatrixBind(kernel, command, forward, forwardOrigin, rows, columns, MPSMatrixFloat) : (MPSMatrixBinding){0},
        MPSMatrixBind(kernel, command, result, resultOrigin, rows, columns, MPSMatrixFloat),
    };
    NSUInteger batches = MPSMatrixBatchCount(start, batchSize, bindings, 3);
    MPSMatrixRequire(MPSMatrixExactOrDisjoint(bindings[0], bindings[2], start, batches) &&
        MPSMatrixExactOrDisjoint(bindings[1], bindings[2], start, batches),
        @"MPS softmax in-place results must match the input region");
    MPSMatrixDispatch(kernel, command, MPSMatrixPipeline(kernel, reductions, @"mps_matrix_softmax"),
        MPSMatrixMakePass(config), bindings, 3, start, batches, rows, 1);
    MPSMatrixConsume((id[]){input, forward}, 2);
}
#endif

@implementation MPSMatrixSoftMax {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _config.rows = _config.columns = NSUIntegerMax;
    }
    return self;
}
MPS_MATRIX_DIMENSIONS
MPS_MATRIX_CONFIG_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command inputMatrix:(MPSMatrix *)input resultMatrix:(MPSMatrix *)result {
    MPSMatrixConfiguration config = _config;
    if ([self isKindOfClass:[MPSMatrixLogSoftMax class]]) config.flags = 1;
    encodeSoftMax(self, command, config, input, self.sourceMatrixOrigin, nil, MTLOriginMake(0, 0, 0),
        result, self.resultMatrixOrigin, self.batchStart, self.batchSize);
}
#else
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceRows, setSourceRows)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceColumns, setSourceColumns)

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inputMatrix:(MPSMatrix *)inputMatrix resultMatrix:(MPSMatrix *)resultMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixLogSoftMax
@end

@implementation MPSMatrixSoftMaxGradient {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _config.rows = _config.columns = NSUIntegerMax;
    }
    return self;
}
MPS_MATRIX_DIMENSIONS
MPS_MATRIX_CONFIG_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command gradientMatrix:(MPSMatrix *)gradient
            forwardOutputMatrix:(MPSMatrix *)forward resultMatrix:(MPSMatrix *)result {
    MPSMatrixRequire(forward != nil, @"A softmax gradient requires the forward output");
    MPSMatrixConfiguration config = _config;
    config.flags = [self isKindOfClass:[MPSMatrixLogSoftMaxGradient class]] ? 3 : 2;
    encodeSoftMax(self, command, config, gradient, self.primarySourceMatrixOrigin, forward, self.secondarySourceMatrixOrigin,
        result, self.resultMatrixOrigin, self.batchStart, self.batchSize);
}
#else
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceRows, setSourceRows)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceColumns, setSourceColumns)

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer gradientMatrix:(MPSMatrix *)gradientMatrix
            forwardOutputMatrix:(MPSMatrix *)forwardOutputMatrix resultMatrix:(MPSMatrix *)resultMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixLogSoftMaxGradient
@end

@implementation MPSMatrixFindTopK {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device numberOfTopKValues:0];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device numberOfTopKValues:(NSUInteger)k {
    if ((self = [super initWithDevice:device])) {
        _config.rows = _config.columns = NSUIntegerMax;
        _config.interior = k;
    }
    return self;
}

MPS_MATRIX_DIMENSIONS
MPS_MATRIX_CONFIG_CODING

- (NSUInteger)numberOfTopKValues { return _config.interior; }
- (void)setNumberOfTopKValues:(NSUInteger)value { _config.interior = value; }
- (NSUInteger)indexOffset { return _config.index; }
- (void)setIndexOffset:(NSUInteger)value { _config.index = value; }

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command inputMatrix:(MPSMatrix *)input
             resultIndexMatrix:(MPSMatrix *)indices resultValueMatrix:(MPSMatrix *)values {
    MPSMatrixConfiguration config = _config;
    if (config.rows == NSUIntegerMax) config.rows = MPSMatrixExtent(input.rows, self.sourceMatrixOrigin.x);
    if (config.columns == NSUIntegerMax) config.columns = MPSMatrixExtent(input.columns, self.sourceMatrixOrigin.y);
    MPSMatrixRequire(config.interior <= 16 && config.interior <= config.columns,
        @"MPS top-k requires k to be at most 16 and no larger than the source column count");
    MPSMatrixRequire(input.dataType == values.dataType, @"MPS top-k input and values must have the same data type");
    MPSMatrixUInt(MPSCheckedAdd(config.index, config.columns ? config.columns - 1 : 0));
    MPSMatrixBinding bindings[] = {
        MPSMatrixBind(self, command, input, self.sourceMatrixOrigin, config.rows, config.columns, MPSMatrixFloat),
        MPSMatrixBind(self, command, indices, self.resultMatrixOrigin, config.rows, config.interior, MPSMatrixIndex),
        MPSMatrixBind(self, command, values, self.resultMatrixOrigin, config.rows, config.interior, MPSMatrixFloat),
    };
    MPSMatrixRequire(input.data != values.data && input.data != indices.data && indices.data != values.data,
        @"MPS top-k requires disjoint input, index and value storage");
    NSUInteger batches = MPSMatrixBatchCount(self.batchStart, self.batchSize, bindings, 3);
    // QUIRK: of equal values the higher index comes first, +0 before -0; NaN and -infinity are never returned, and entries
    // with nothing left have index 0 and value 0. Undocumented; observed on macOS 27.3, arm64 (tier 2).
    // Test: mps_matrix_kernels (testTopKMeasured).
    MPSMatrixDispatch(self, command, MPSMatrixPipeline(self, reductions, @"mps_matrix_topk"),
        MPSMatrixMakePass(config), bindings, 3, self.batchStart, batches, config.rows, 1);
    [input mpsConsumeRead];
}
#else
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceRows, setSourceRows)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, sourceColumns, setSourceColumns)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, indexOffset, setIndexOffset)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, numberOfTopKValues, setNumberOfTopKValues)

- (instancetype)initWithDevice:(id<MTLDevice>)device numberOfTopKValues:(NSUInteger)numberOfTopKValues {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inputMatrix:(MPSMatrix *)inputMatrix
             resultIndexMatrix:(MPSMatrix *)resultIndexMatrix resultValueMatrix:(MPSMatrix *)resultValueMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end
