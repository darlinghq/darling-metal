// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSMatrixCompute.h"

#if __OBJC2__

void MPSMatrixRequire(BOOL condition, NSString *reason) {
    if (!condition) {
        [NSException raise:NSInvalidArgumentException format:@"%@", reason];
    }
}

uint32_t MPSMatrixUInt(NSUInteger value) {
    MPSMatrixRequire(value <= UINT32_MAX, @"MPS matrix dimensions exceed the compute kernel's index range");
    return (uint32_t)value;
}

NSUInteger MPSMatrixExtent(NSUInteger extent, NSUInteger origin) {
    MPSMatrixRequire(origin <= extent, @"MPS matrix origin is outside the resource");
    return extent - origin;
}

static NSUInteger elementBytes(MPSDataType type, unsigned types) {
    switch (type) {
        case MPSDataTypeFloat16:
        case MPSDataTypeFloat32:
            if (types & (MPSMatrixFloat | MPSMatrixNumeric)) return (type & 0xffff) / 8;
            break;
        case MPSDataTypeUInt32:
            if (types & MPSMatrixIndex) return 4;
            /* fall through */
        case MPSDataTypeInt32:
            if (types & MPSMatrixNumeric) return 4;
            break;
        case MPSDataTypeInt8:
        case MPSDataTypeInt16:
        case MPSDataTypeUInt8:
        case MPSDataTypeUInt16:
            if (types & MPSMatrixNumeric) return (type & 0xffff) / 8;
            break;
        default:
            break;
    }
    [NSException raise:NSInvalidArgumentException format:@"Unsupported MPS matrix element data type %u", (unsigned)type];
    return 0;
}

static MPSMatrixBinding binding(id<MTLBuffer> buffer, NSUInteger offset, NSUInteger rows, NSUInteger columns,
    NSUInteger stride, NSUInteger batchStride, NSUInteger batches, MPSDataType type, NSUInteger bytes) {
    NSUInteger span = rows && columns ?
        MPSCheckedAdd(MPSCheckedMultiply(rows - 1, stride), MPSCheckedMultiply(columns, bytes)) : 0;
    NSUInteger last = batches ? MPSCheckedAdd(offset, MPSCheckedMultiply(batches - 1, batchStride)) : offset;
    MPSMatrixRequire(!span || MPSCheckedAdd(last, span) <= buffer.length, @"MPS matrix region exceeds the Metal buffer");
    // The byte index is relative to the bound region of one batch.
    MPSMatrixUInt(span);
    return (MPSMatrixBinding){buffer, offset, batchStride, batches, {MPSMatrixUInt(stride), (uint32_t)type}, span};
}

MPSMatrixBinding MPSMatrixBind(MPSKernel *kernel, id<MTLCommandBuffer> command,
    MPSMatrix *matrix, MTLOrigin origin, NSUInteger rows, NSUInteger columns, unsigned types) {
    MPSMatrixRequire(matrix && kernel.device == command.device && matrix.device == kernel.device,
        @"MPS matrices and command buffer must belong to the kernel device");
    [matrix mpsCheckCommandBuffer:command];
    NSUInteger bytes = elementBytes(matrix.dataType, types);
    MPSMatrixRequire(origin.z == 0 && rows <= MPSMatrixExtent(matrix.rows, origin.x) &&
        columns <= MPSMatrixExtent(matrix.columns, origin.y), @"MPS matrix region exceeds the descriptor");
    NSUInteger offset = MPSCheckedAdd(matrix.offset,
        MPSCheckedAdd(MPSCheckedMultiply(origin.x, matrix.rowBytes), MPSCheckedMultiply(origin.y, bytes)));
    return binding(matrix.data, offset, rows, columns, matrix.rowBytes, matrix.matrixBytes, matrix.matrices,
        matrix.dataType, bytes);
}

MPSMatrixBinding MPSVectorBind(MPSKernel *kernel, id<MTLCommandBuffer> command,
    MPSVector *vector, NSUInteger origin, NSUInteger length, unsigned types, BOOL broadcast) {
    if (!vector) return (MPSMatrixBinding){0};
    MPSMatrixRequire(kernel.device == command.device && vector.device == kernel.device,
        @"MPS vectors and command buffer must belong to the kernel device");
    [vector mpsCheckCommandBuffer:command];
    NSUInteger bytes = elementBytes(vector.dataType, types);
    MPSMatrixRequire(length <= MPSMatrixExtent(vector.length, origin), @"MPS vector region exceeds the descriptor");
    NSUInteger offset = MPSCheckedAdd(vector.offset, MPSCheckedMultiply(origin, bytes));
    MPSMatrixBinding result = binding(vector.data, offset, 1, length, vector.vectorBytes, vector.vectorBytes,
        vector.vectors, vector.dataType, bytes);
    if (broadcast && vector.vectors == 1) {
        result.batches = 0;
        result.batchStride = 0;
    }
    return result;
}

NSUInteger MPSMatrixBatchCount(NSUInteger start, NSUInteger size, const MPSMatrixBinding *bindings, NSUInteger count) {
    NSUInteger end = NSUIntegerMax;
    for (NSUInteger i = 0; i < count; ++i) {
        if (bindings[i].batches) end = MIN(end, bindings[i].batches);
    }
    MPSMatrixRequire(end != NSUIntegerMax && start <= end, @"MPS batch start exceeds the available matrices");
    if (size == NSUIntegerMax) return end - start;
    MPSMatrixRequire(size <= end - start, @"MPS batch range exceeds the available matrices");
    return size;
}

BOOL MPSMatrixDisjoint(MPSMatrixBinding first, MPSMatrixBinding second, NSUInteger start, NSUInteger batches) {
    if (!batches || !first.span || !second.span || first.buffer != second.buffer) return YES;
    NSUInteger last = start + batches - 1;
    return first.offset + last * first.batchStride + first.span <= second.offset + start * second.batchStride ||
        second.offset + last * second.batchStride + second.span <= first.offset + start * first.batchStride;
}

BOOL MPSMatrixExactOrDisjoint(MPSMatrixBinding first, MPSMatrixBinding second, NSUInteger start, NSUInteger batches) {
    return MPSMatrixDisjoint(first, second, start, batches) ||
        (first.offset == second.offset && first.batchStride == second.batchStride &&
         first.layout.type == second.layout.type && first.layout.stride == second.layout.stride && first.span == second.span);
}

MPSMatrixBinding MPSMatrixScratch(MPSKernel *kernel, NSUInteger rows, NSUInteger columns) {
    NSUInteger rowBytes = MPSCheckedMultiply(columns, sizeof(float));
    NSUInteger size = MPSCheckedMultiply(rows, rowBytes);
    MPSMatrixUInt(size);
    id<MTLBuffer> buffer = [[kernel.device newBufferWithLength:MAX(size, sizeof(float))
        options:MTLResourceStorageModePrivate] autorelease];
    if (!buffer) {
        [NSException raise:NSMallocException format:@"Could not allocate MPS matrix workspace"];
    }
    return (MPSMatrixBinding){buffer, 0, 0, 0, {(uint32_t)rowBytes, MPSDataTypeFloat32}};
}

id<MTLComputePipelineState> MPSMatrixPipeline(MPSKernel *kernel, NSString *source, NSString *name) {
    return [MPSImageNewPipeline(kernel.device, source, name) autorelease];
}

void MPSMatrixDispatch(MPSKernel *kernel, id<MTLCommandBuffer> command, id<MTLComputePipelineState> pipeline,
    MPSMatrixPass pass, const MPSMatrixBinding *bindings, NSUInteger count, NSUInteger start, NSUInteger batches,
    NSUInteger width, NSUInteger height) {
    if (!width || !height || !batches) return;
    MTLSize grid = MTLSizeMake(MPSMatrixUInt(width), MPSMatrixUInt(height), 1);
    MTLSize group = MTLSizeMake(MIN(grid.width, MAX(pipeline.threadExecutionWidth, 1)), 1, 1);
    id<MTLBuffer> indirect = MPSPreparePredicateDispatch(command, grid, group);
    NSMutableArray *resources = [NSMutableArray arrayWithObject:pipeline];
    for (NSUInteger i = 0; i < count; ++i) {
        pass.layout[i] = bindings[i].layout;
        if (bindings[i].buffer) [resources addObject:bindings[i].buffer];
    }
    MPSImageKeepAlive(command, resources);
    id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Could not create an MPS matrix compute encoder"];
    }
    if (kernel.options & MPSKernelOptionsInsertDebugGroups) {
        [encoder pushDebugGroup:kernel.label ?: NSStringFromClass(kernel.class)];
    }
    [encoder setComputePipelineState:pipeline];
    [encoder setBytes:&pass length:sizeof(pass) atIndex:8];
    for (NSUInteger batch = start; batch < start + batches; ++batch) {
        for (NSUInteger i = 0; i < count; ++i) {
            NSUInteger offset = bindings[i].offset + batch * bindings[i].batchStride;
            NSUInteger index = i < 8 ? i : i + 1;
            if (bindings[i].buffer) {
                [encoder setBuffer:bindings[i].buffer offset:offset atIndex:index];
            } else {
                // Optional bindings are never dereferenced without their layout type.
                const uint32_t unused = 0;
                [encoder setBytes:&unused length:sizeof(unused) atIndex:index];
            }
        }
        MPSDispatchThreads(encoder, grid, group, indirect);
    }
    if (kernel.options & MPSKernelOptionsInsertDebugGroups) [encoder popDebugGroup];
    [encoder endEncoding];
}

void MPSMatrixConsume(id const *resources, NSUInteger count) {
    for (NSUInteger i = 0; i < count; ++i) {
        if (!resources[i]) continue;
        NSUInteger first = 0;
        while (resources[first] != resources[i]) ++first;
        if (first == i) [resources[i] mpsConsumeRead];
    }
}

// Keyed fields of Darling archives.
void MPSMatrixEncodeConfiguration(NSCoder *coder, MPSMatrixConfiguration config) {
    [coder encodeInt64:config.rows forKey:@"rows"];
    [coder encodeInt64:config.columns forKey:@"columns"];
    [coder encodeInt64:config.interior forKey:@"interior"];
    [coder encodeInt64:config.index forKey:@"index"];
    [coder encodeInt64:config.flags forKey:@"flags"];
    [coder encodeInt64:config.neuron forKey:@"neuron"];
    [coder encodeDouble:config.alpha forKey:@"alpha"];
    [coder encodeDouble:config.beta forKey:@"beta"];
    [coder encodeFloat:config.a forKey:@"neuron.a"];
    [coder encodeFloat:config.b forKey:@"neuron.b"];
    [coder encodeFloat:config.c forKey:@"neuron.c"];
}

MPSMatrixConfiguration MPSMatrixDecodeConfiguration(NSCoder *coder) {
    return (MPSMatrixConfiguration){
        .rows = [coder decodeInt64ForKey:@"rows"], .columns = [coder decodeInt64ForKey:@"columns"],
        .interior = [coder decodeInt64ForKey:@"interior"], .index = [coder decodeInt64ForKey:@"index"],
        .flags = [coder decodeInt64ForKey:@"flags"], .neuron = [coder decodeInt64ForKey:@"neuron"],
        .alpha = [coder decodeDoubleForKey:@"alpha"], .beta = [coder decodeDoubleForKey:@"beta"],
        .a = [coder decodeFloatForKey:@"neuron.a"], .b = [coder decodeFloatForKey:@"neuron.b"],
        .c = [coder decodeFloatForKey:@"neuron.c"],
    };
}

void MPSMatrixSetNeuron(MPSMatrixConfiguration *config, MPSCNNNeuronType type,
    float a, float b, float c, BOOL prelu) {
    MPSMatrixRequire(type >= MPSCNNNeuronTypeNone && type < MPSCNNNeuronTypeCount &&
        (type != MPSCNNNeuronTypePReLU || prelu), @"This MPS matrix kernel requires a supported neuron type");
    config->neuron = type;
    config->a = a;
    config->b = b;
    config->c = c;
}

MPSMatrixPass MPSMatrixMakePass(MPSMatrixConfiguration config) {
    return (MPSMatrixPass){
        .rows = MPSMatrixUInt(config.rows), .columns = MPSMatrixUInt(config.columns),
        .interior = MPSMatrixUInt(config.interior), .flags = config.flags, .index = MPSMatrixUInt(config.index),
        .neuron = config.neuron, .alpha = config.alpha, .beta = config.beta,
        .a = config.a, .b = config.b, .c = config.c,
    };
}

#endif
