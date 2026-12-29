// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSMatrixCompute.h"

#if __OBJC2__
static NSString *const useFloatProduct = @""
#include "mps/matrix-product-blocked.metal.inc"
;
static NSString *const useGeneralProduct = @""
#include "mps/matrix-compute.metal.inc"
#include "mps/matrix-products.metal.inc"
;

static void encodeFloatProduct(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSMatrixPass p,
    const MPSMatrixBinding *views, NSUInteger start, NSUInteger batches) {
    id<MTLComputePipelineState> pipeline = MPSMatrixPipeline(kernel, useFloatProduct, @"mps_matrix_product_blocked");
    MTLSize grid = MTLSizeMake(p.columns / 4u + (p.columns % 4u != 0u),
        p.rows / 2u + (p.rows % 2u != 0u), 1);
    MTLSize group = MTLSizeMake(MIN(grid.width, MAX(pipeline.threadExecutionWidth, 1)), 1, 1);
    id<MTLBuffer> indirect = MPSPreparePredicateDispatch(command, grid, group);
    MPSImageKeepAlive(command, @[pipeline, views[0].buffer, views[1].buffer, views[2].buffer]);
    id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Could not create an MPS matrix product encoder"];
    }
    if (kernel.options & MPSKernelOptionsInsertDebugGroups) {
        [encoder pushDebugGroup:kernel.label ?: NSStringFromClass(kernel.class)];
    }
    [encoder setComputePipelineState:pipeline];
    uint32_t values[] = {p.rows, p.columns, p.interior, views[0].layout.stride / 4, views[1].layout.stride / 4,
        views[2].layout.stride / 4, p.flags & 1u, (p.flags >> 1) & 1u};
    for (NSUInteger i = 0; i < sizeof(values) / sizeof(values[0]); ++i) {
        [encoder setBytes:&values[i] length:sizeof(values[i]) atIndex:i + 3];
    }
    [encoder setBytes:&p.alpha length:sizeof(p.alpha) atIndex:11];
    [encoder setBytes:&p.beta length:sizeof(p.beta) atIndex:12];
    for (NSUInteger batch = start; batch < start + batches; ++batch) {
        for (NSUInteger i = 0; i < 3; ++i) {
            [encoder setBuffer:views[i].buffer offset:views[i].offset + batch * views[i].batchStride atIndex:i];
        }
        MPSDispatchThreads(encoder, grid, group, indirect);
    }
    if (kernel.options & MPSKernelOptionsInsertDebugGroups) [encoder popDebugGroup];
    [encoder endEncoding];
}

static void encodeProduct(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSMatrixConfiguration config,
    const MPSMatrixBinding *views, NSUInteger start, NSUInteger size) {
    NSUInteger batches = MPSMatrixBatchCount(start, size, views, 3);
    if (!batches || !config.rows || !config.columns) return;
    MPSMatrixRequire(MPSMatrixDisjoint(views[0], views[2], start, batches) &&
        MPSMatrixDisjoint(views[1], views[2], start, batches),
        @"MPS matrix multiplication requires disjoint source and destination storage");
    MPSMatrixPass pass = MPSMatrixMakePass(config);
    BOOL floats = !(config.flags & 4u);
    for (NSUInteger i = 0; i < 3; ++i) {
        floats = floats && views[i].layout.type == MPSDataTypeFloat32 &&
            views[i].offset % 4 == 0 && views[i].batchStride % 4 == 0 && views[i].layout.stride % 4 == 0;
    }
    if (floats) {
        encodeFloatProduct(kernel, command, pass, views, start, batches);
    } else {
        MPSMatrixDispatch(kernel, command, MPSMatrixPipeline(kernel, useGeneralProduct, @"mps_matrix_product"),
            pass, views, 3, start, batches, config.columns, config.rows);
    }
}
#endif

@implementation MPSMatrixMultiplication {
#if __OBJC2__
    MPSMatrixConfiguration _config;
    MTLOrigin _leftMatrixOrigin, _rightMatrixOrigin, _resultMatrixOrigin;
    NSUInteger _batchStart, _batchSize;
#endif
}

#if __OBJC2__
@synthesize leftMatrixOrigin = _leftMatrixOrigin, rightMatrixOrigin = _rightMatrixOrigin;
@synthesize resultMatrixOrigin = _resultMatrixOrigin, batchStart = _batchStart, batchSize = _batchSize;

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device resultRows:0 resultColumns:0 interiorColumns:0];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device resultRows:(NSUInteger)rows
                  resultColumns:(NSUInteger)columns interiorColumns:(NSUInteger)interior {
    return [self initWithDevice:device transposeLeft:NO transposeRight:NO resultRows:rows
                  resultColumns:columns interiorColumns:interior alpha:1.0 beta:0.0];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device transposeLeft:(BOOL)left transposeRight:(BOOL)right
                    resultRows:(NSUInteger)rows resultColumns:(NSUInteger)columns interiorColumns:(NSUInteger)interior
                         alpha:(double)alpha beta:(double)beta {
    if ((self = [super initWithDevice:device])) {
        _config = (MPSMatrixConfiguration){.rows = rows, .columns = columns, .interior = interior,
            .alpha = alpha, .beta = beta, .flags = (left ? 1u : 0u) | (right ? 2u : 0u)};
        _batchSize = NSUIntegerMax;
    }
    return self;
}

// These getters were exported before the matrix kernel headers were added.
- (BOOL)transposeLeft { return (_config.flags & 1u) != 0; }
- (BOOL)transposeRight { return (_config.flags & 2u) != 0; }
- (NSUInteger)resultRows { return _config.rows; }
- (NSUInteger)resultColumns { return _config.columns; }
- (NSUInteger)interiorColumns { return _config.interior; }
- (double)alpha { return _config.alpha; }
- (double)beta { return _config.beta; }

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _config = MPSMatrixDecodeConfiguration(coder);
        _leftMatrixOrigin = MPSMatrixDecodeOrigin(coder, @"leftMatrixOrigin");
        _rightMatrixOrigin = MPSMatrixDecodeOrigin(coder, @"rightMatrixOrigin");
        _resultMatrixOrigin = MPSMatrixDecodeOrigin(coder, @"resultMatrixOrigin");
        _batchStart = [coder decodeInt64ForKey:@"batchStart"];
        _batchSize = [coder decodeInt64ForKey:@"batchSize"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    MPSMatrixEncodeConfiguration(coder, _config);
    MPSMatrixEncodeOrigin(coder, _leftMatrixOrigin, @"leftMatrixOrigin");
    MPSMatrixEncodeOrigin(coder, _rightMatrixOrigin, @"rightMatrixOrigin");
    MPSMatrixEncodeOrigin(coder, _resultMatrixOrigin, @"resultMatrixOrigin");
    [coder encodeInt64:_batchStart forKey:@"batchStart"];
    [coder encodeInt64:_batchSize forKey:@"batchSize"];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSMatrixMultiplication *copy = [super copyWithZone:zone device:device];
    if (copy) {
        copy->_config = _config;
        copy.leftMatrixOrigin = _leftMatrixOrigin;
        copy.rightMatrixOrigin = _rightMatrixOrigin;
        copy.resultMatrixOrigin = _resultMatrixOrigin;
        copy.batchStart = _batchStart;
        copy.batchSize = _batchSize;
    }
    return copy;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command leftMatrix:(MPSMatrix *)left
                  rightMatrix:(MPSMatrix *)right resultMatrix:(MPSMatrix *)result {
    NSUInteger rows = _config.rows, columns = _config.columns, k = _config.interior;
    BOOL tl = (_config.flags & 1u) != 0, tr = (_config.flags & 2u) != 0;
    MPSMatrixBinding views[] = {
        MPSMatrixBind(self, command, left, _leftMatrixOrigin, tl ? k : rows, tl ? rows : k, MPSMatrixNumeric),
        MPSMatrixBind(self, command, right, _rightMatrixOrigin, tr ? columns : k, tr ? k : columns, MPSMatrixNumeric),
        MPSMatrixBind(self, command, result, _resultMatrixOrigin, rows, columns, MPSMatrixFloat),
    };
    encodeProduct(self, command, _config, views, _batchStart, _batchSize);
    MPSMatrixConsume((id[]){left, right}, 2);
}
#else
MPS_MATRIX_UNAVAILABLE_PROPERTY(MTLOrigin, resultMatrixOrigin, setResultMatrixOrigin)
MPS_MATRIX_UNAVAILABLE_PROPERTY(MTLOrigin, leftMatrixOrigin, setLeftMatrixOrigin)
MPS_MATRIX_UNAVAILABLE_PROPERTY(MTLOrigin, rightMatrixOrigin, setRightMatrixOrigin)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, batchStart, setBatchStart)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, batchSize, setBatchSize)

- (instancetype)initWithDevice:(id<MTLDevice>)device
                 transposeLeft:(BOOL)transposeLeft transposeRight:(BOOL)transposeRight
                     resultRows:(NSUInteger)resultRows resultColumns:(NSUInteger)resultColumns
                interiorColumns:(NSUInteger)interiorColumns alpha:(double)alpha beta:(double)beta {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
                     resultRows:(NSUInteger)resultRows resultColumns:(NSUInteger)resultColumns
                interiorColumns:(NSUInteger)interiorColumns {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                   leftMatrix:(MPSMatrix *)leftMatrix rightMatrix:(MPSMatrix *)rightMatrix
                 resultMatrix:(MPSMatrix *)resultMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixVectorMultiplication {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device rows:0 columns:0];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device rows:(NSUInteger)rows columns:(NSUInteger)columns {
    return [self initWithDevice:device transpose:NO rows:rows columns:columns alpha:1.0 beta:0.0];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device transpose:(BOOL)transpose
                           rows:(NSUInteger)rows columns:(NSUInteger)columns alpha:(double)alpha beta:(double)beta {
    if ((self = [super initWithDevice:device])) {
        _config = (MPSMatrixConfiguration){.rows = 1, .columns = rows, .interior = columns,
            .alpha = alpha, .beta = beta, .flags = 4u | 2u | (transpose ? 1u : 0u)};
    }
    return self;
}

MPS_MATRIX_CONFIG_CODING

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command inputMatrix:(MPSMatrix *)matrix
                   inputVector:(MPSVector *)vector resultVector:(MPSVector *)result {
    NSUInteger rows = _config.columns, k = _config.interior;
    BOOL transpose = (_config.flags & 1u) != 0;
    MPSMatrixRequire(vector && result && !self.secondarySourceMatrixOrigin.y && !self.secondarySourceMatrixOrigin.z &&
        !self.resultMatrixOrigin.y && !self.resultMatrixOrigin.z, @"MPS vector origins use only the x coordinate");
    MPSMatrixBinding views[] = {
        MPSMatrixBind(self, command, matrix, self.primarySourceMatrixOrigin,
            transpose ? k : rows, transpose ? rows : k, MPSMatrixNumeric),
        MPSVectorBind(self, command, vector, self.secondarySourceMatrixOrigin.x, k, MPSMatrixNumeric, YES),
        MPSVectorBind(self, command, result, self.resultMatrixOrigin.x, rows, MPSMatrixFloat, NO),
    };
    encodeProduct(self, command, _config, views, self.batchStart, self.batchSize);
    MPSMatrixConsume((id[]){matrix, vector}, 2);
}
#else
- (instancetype)initWithDevice:(id<MTLDevice>)device transpose:(BOOL)transpose
                           rows:(NSUInteger)rows columns:(NSUInteger)columns alpha:(double)alpha beta:(double)beta {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device rows:(NSUInteger)rows columns:(NSUInteger)columns {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inputMatrix:(MPSMatrix *)inputMatrix
                   inputVector:(MPSVector *)inputVector resultVector:(MPSVector *)resultVector {
    MPSMatrixRequiresDevice();
}
#endif
@end
