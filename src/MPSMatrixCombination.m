// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSMatrixCompute.h"

#if __OBJC2__
static NSString *const combination = @""
#include "mps/matrix-compute.metal.inc"
#include "mps/neurons.metal.inc"
#include "mps/matrix-combination.metal.inc"
;

typedef struct {
    MPSMatrixBinding bindings[6];
    MPSMatrixPass parameters;
    NSUInteger batches;
} CombinationPass;

typedef struct {
    MPSMatrixBinding view;
    NSUInteger rows, batches;
} CopyRegion;

typedef struct {
    CombinationPass pass;
    CopyRegion sourceRegion, destinationRegion;
} CopyPass;

static NSUInteger copyRowOffset(CopyRegion region, NSUInteger row) {
    return region.view.offset + row / region.rows * region.view.batchStride + row % region.rows * region.view.layout.stride;
}

static BOOL copyRegionsOverlap(CopyRegion first, CopyRegion second) {
    if (first.view.buffer != second.view.buffer || !first.rows || !second.rows) return NO;
    NSUInteger firstLength = first.view.span - (first.rows - 1) * first.view.layout.stride;
    NSUInteger secondLength = second.view.span - (second.rows - 1) * second.view.layout.stride;
    NSUInteger firstCount = first.rows * first.batches, secondCount = second.rows * second.batches;
    if (!firstCount || !secondCount) return NO;
    if (copyRowOffset(first, firstCount - 1) + firstLength <= second.view.offset ||
        copyRowOffset(second, secondCount - 1) + secondLength <= first.view.offset) return NO;
    NSUInteger i = 0, j = 0;
    while (i < firstCount && j < secondCount) {
        NSUInteger a = copyRowOffset(first, i), b = copyRowOffset(second, j);
        if (a + firstLength <= b) ++i;
        else if (b + secondLength <= a) ++j;
        else return YES;
    }
    return NO;
}

@interface MPSMatrixCopyDescriptor ()
- (NSUInteger)mpsCount;
- (void)mpsGetOperation:(NSUInteger)index source:(MPSMatrix **)source destination:(MPSMatrix **)destination
              offsets:(MPSMatrixCopyOffsets *)offsets vector:(MPSVector **)vector byteOffset:(NSUInteger *)byteOffset;
@end
#endif

@implementation MPSMatrixCopyDescriptor {
#if __OBJC2__
    id<MTLDevice> _device;
    NSMutableArray *_sources, *_destinations;
    NSMutableData *_offsets;
    NSMutableIndexSet *_explicitOffsets;
    MPSVector *_offsetVector;
    NSUInteger _byteOffset;
#endif
}
#if __OBJC2__
+ (instancetype)descriptorWithSourceMatrix:(MPSMatrix *)source destinationMatrix:(MPSMatrix *)destination
                                    offsets:(MPSMatrixCopyOffsets)offsets {
    MPSMatrixCopyDescriptor *descriptor = [[[self alloc] initWithDevice:source.device count:1] autorelease];
    [descriptor setCopyOperationAtIndex:0 sourceMatrix:source destinationMatrix:destination offsets:offsets];
    return descriptor;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device count:(NSUInteger)count {
    if ((self = [super init])) {
        _device = [device retain];
        _sources = [[NSMutableArray alloc] initWithCapacity:count];
        _destinations = [[NSMutableArray alloc] initWithCapacity:count];
        _offsets = [[NSMutableData alloc] initWithLength:MPSCheckedMultiply(count, sizeof(MPSMatrixCopyOffsets))];
        for (NSUInteger i = 0; i < count; ++i) {
            [_sources addObject:[NSNull null]];
            [_destinations addObject:[NSNull null]];
        }
    }
    return self;
}

- (instancetype)initWithSourceMatrices:(NSArray<MPSMatrix *> *)sources destinationMatrices:(NSArray<MPSMatrix *> *)destinations
                          offsetVector:(MPSVector *)offsets offset:(NSUInteger)byteOffset {
    MPSMatrixRequire(sources.count == destinations.count && byteOffset % sizeof(MPSMatrixCopyOffsets) == 0,
        @"MPS copy descriptor requires matching matrix lists and a 16-byte aligned offset");
    MPSMatrixRequire(!offsets || offsets.dataType == MPSDataTypeUInt32, @"MPS copy offsets must be UInt32");
    if ((self = [super init])) {
        _device = [sources.firstObject.device retain];
        _sources = [sources mutableCopy];
        _destinations = [destinations mutableCopy];
        _offsets = [[NSMutableData alloc] initWithLength:MPSCheckedMultiply(sources.count, sizeof(MPSMatrixCopyOffsets))];
        _explicitOffsets = [[NSMutableIndexSet alloc] init];
        _offsetVector = [offsets retain];
        _byteOffset = byteOffset;
    }
    return self;
}

- (void)setCopyOperationAtIndex:(NSUInteger)index sourceMatrix:(MPSMatrix *)source
              destinationMatrix:(MPSMatrix *)destination offsets:(MPSMatrixCopyOffsets)offsets {
    MPSMatrixRequire(index < _sources.count && source.device == _device && destination.device == _device,
        @"MPS copy operation index or device does not match the descriptor");
    [_sources replaceObjectAtIndex:index withObject:source];
    [_destinations replaceObjectAtIndex:index withObject:destination];
    ((MPSMatrixCopyOffsets *)_offsets.mutableBytes)[index] = offsets;
    [_explicitOffsets addIndex:index];
}

- (NSUInteger)mpsCount {
    return _sources.count;
}

- (void)mpsGetOperation:(NSUInteger)index source:(MPSMatrix **)source destination:(MPSMatrix **)destination
              offsets:(MPSMatrixCopyOffsets *)offsets vector:(MPSVector **)vector byteOffset:(NSUInteger *)byteOffset {
    id input = [_sources objectAtIndex:index], output = [_destinations objectAtIndex:index];
    MPSMatrixRequire(input != [NSNull null] && output != [NSNull null], @"MPS copy operation is missing a source or destination");
    *source = input;
    *destination = output;
    *offsets = ((const MPSMatrixCopyOffsets *)_offsets.bytes)[index];
    *vector = [_explicitOffsets containsIndex:index] ? nil : _offsetVector;
    *byteOffset = MPSCheckedAdd(_byteOffset, MPSCheckedMultiply(index, sizeof(MPSMatrixCopyOffsets)));
}

- (void)dealloc {
    [_device release];
    [_sources release];
    [_destinations release];
    [_offsets release];
    [_explicitOffsets release];
    [_offsetVector release];
    [super dealloc];
}
#else
+ (instancetype)descriptorWithSourceMatrix:(MPSMatrix *)sourceMatrix destinationMatrix:(MPSMatrix *)destinationMatrix
                                    offsets:(MPSMatrixCopyOffsets)offsets {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device count:(NSUInteger)count {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithSourceMatrices:(NSArray<MPSMatrix *> *)sourceMatrices
                   destinationMatrices:(NSArray<MPSMatrix *> *)destinationMatrices
                          offsetVector:(nullable MPSVector *)offsets offset:(NSUInteger)byteOffset {
    MPSMatrixRequiresDevice();
}

- (void)setCopyOperationAtIndex:(NSUInteger)index sourceMatrix:(MPSMatrix *)sourceMatrix
              destinationMatrix:(MPSMatrix *)destinationMatrix offsets:(MPSMatrixCopyOffsets)offsets {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixCopy {
#if __OBJC2__
    MPSMatrixConfiguration _config;
#endif
}
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device copyRows:0 copyColumns:0 sourcesAreTransposed:NO destinationsAreTransposed:NO];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device copyRows:(NSUInteger)rows copyColumns:(NSUInteger)columns
          sourcesAreTransposed:(BOOL)sourceTranspose destinationsAreTransposed:(BOOL)destinationTranspose {
    if ((self = [super initWithDevice:device])) {
        _config = (MPSMatrixConfiguration){.rows = rows, .columns = columns,
            .flags = (sourceTranspose ? 1u : 0u) | (destinationTranspose ? 2u : 0u)};
    }
    return self;
}

MPS_MATRIX_CONFIG_CODING

- (NSUInteger)copyRows { return _config.rows; }
- (NSUInteger)copyColumns { return _config.columns; }
- (BOOL)sourcesAreTransposed { return (_config.flags & 1u) != 0; }
- (BOOL)destinationsAreTransposed { return (_config.flags & 2u) != 0; }

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command copyDescriptor:(MPSMatrixCopyDescriptor *)descriptor {
    [self encodeToCommandBuffer:command copyDescriptor:descriptor rowPermuteIndices:nil rowPermuteOffset:0
        columnPermuteIndices:nil columnPermuteOffset:0];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command copyDescriptor:(MPSMatrixCopyDescriptor *)descriptor
             rowPermuteIndices:(MPSVector *)rowIndices rowPermuteOffset:(NSUInteger)rowOffset
          columnPermuteIndices:(MPSVector *)columnIndices columnPermuteOffset:(NSUInteger)columnOffset {
    MPSMatrixRequire(descriptor != nil, @"An MPS matrix copy requires a descriptor");
    NSUInteger count = [descriptor mpsCount];
    if (!count || !_config.rows || !_config.columns) return;
    id<MTLComputePipelineState> pipeline = MPSMatrixPipeline(self, combination, @"mps_matrix_copy");
    NSMutableArray *reads = [NSMutableArray array];
    NSMutableData *plan = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(CopyPass))];
    CopyPass *passes = plan.mutableBytes;
    MTLOrigin zero = MTLOriginMake(0, 0, 0);
    for (NSUInteger operation = 0; operation < count; ++operation) {
        MPSMatrix *source, *destination;
        MPSVector *vector;
        MPSMatrixCopyOffsets offsets;
        NSUInteger byteOffset;
        [descriptor mpsGetOperation:operation source:&source destination:&destination offsets:&offsets
            vector:&vector byteOffset:&byteOffset];
        BOOL st = self.sourcesAreTransposed, dt = self.destinationsAreTransposed;
        if (!vector) {
            NSUInteger sr = MPSMatrixExtent(source.rows, offsets.sourceRowOffset);
            NSUInteger sc = MPSMatrixExtent(source.columns, offsets.sourceColumnOffset);
            NSUInteger dr = MPSMatrixExtent(destination.rows, offsets.destinationRowOffset);
            NSUInteger dc = MPSMatrixExtent(destination.columns, offsets.destinationColumnOffset);
            MPSMatrixRequire(_config.rows <= (st ? sc : sr) && _config.columns <= (st ? sr : sc) &&
                (rowIndices || (dt ? _config.columns : _config.rows) <= dr) &&
                (columnIndices || (dt ? _config.rows : _config.columns) <= dc),
                @"MPS copy region exceeds the matrix descriptor");
        }
        CombinationPass pass = {.bindings = {
            MPSMatrixBind(self, command, source, zero, source.rows, source.columns, MPSMatrixNumeric),
            MPSMatrixBind(self, command, destination, zero, destination.rows, destination.columns, MPSMatrixNumeric),
            MPSVectorBind(self, command, vector, byteOffset / sizeof(uint32_t), 4, MPSMatrixIndex, YES),
            MPSVectorBind(self, command, rowIndices, rowOffset, dt ? _config.columns : _config.rows, MPSMatrixIndex, YES),
            MPSVectorBind(self, command, columnIndices, columnOffset, dt ? _config.rows : _config.columns, MPSMatrixIndex, YES),
        }, .parameters = MPSMatrixMakePass(_config)};
        pass.parameters.interior = MPSMatrixUInt(source.rows);
        pass.parameters.index = MPSMatrixUInt(source.columns);
        pass.parameters.layout[6] = (MPSMatrixLayout){offsets.sourceRowOffset, offsets.sourceColumnOffset};
        pass.parameters.layout[7] = (MPSMatrixLayout){offsets.destinationRowOffset, offsets.destinationColumnOffset};
        pass.parameters.layout[8] = (MPSMatrixLayout){MPSMatrixUInt(destination.rows), MPSMatrixUInt(destination.columns)};
        pass.batches = MPSMatrixBatchCount(0, NSUIntegerMax, pass.bindings, 5);
        CopyRegion sourceRegion = {0}, destinationRegion = {0};
        // GPU-provided coordinates can change before execution. Apply the alias contract
        // to the regions we can determine during encoding.
        if (!vector) {
            NSUInteger sourceRows = st ? _config.columns : _config.rows;
            NSUInteger destinationRows = dt ? _config.columns : _config.rows;
            sourceRegion = (CopyRegion){
                MPSMatrixBind(self, command, source, MTLOriginMake(offsets.sourceRowOffset, offsets.sourceColumnOffset, 0),
                    sourceRows, st ? _config.rows : _config.columns, MPSMatrixNumeric),
                sourceRows, pass.batches,
            };
            if (!rowIndices && !columnIndices) {
                destinationRegion = (CopyRegion){
                    MPSMatrixBind(self, command, destination,
                        MTLOriginMake(offsets.destinationRowOffset, offsets.destinationColumnOffset, 0),
                        destinationRows, dt ? _config.rows : _config.columns, MPSMatrixNumeric),
                    destinationRows, pass.batches,
                };
            }
        }
        MPSMatrixRequire(!copyRegionsOverlap(sourceRegion, destinationRegion),
            @"MPS copy source and destination storage must not overlap");
        for (NSUInteger prior = 0; prior < operation; ++prior) {
            MPSMatrixRequire(!copyRegionsOverlap(passes[prior].sourceRegion, destinationRegion) &&
                !copyRegionsOverlap(passes[prior].destinationRegion, sourceRegion) &&
                !copyRegionsOverlap(passes[prior].destinationRegion, destinationRegion),
                @"MPS copy operations cannot share writable storage");
        }
        passes[operation] = (CopyPass){pass, sourceRegion, destinationRegion};
        if (![reads containsObject:source]) [reads addObject:source];
        if (vector && ![reads containsObject:vector]) [reads addObject:vector];
    }
    for (NSUInteger operation = 0; operation < count; ++operation) {
        const CombinationPass *pass = &passes[operation].pass;
        for (NSUInteger batch = 0; batch < pass->batches; ++batch) {
            MPSMatrixDispatch(self, command, pipeline, pass->parameters, pass->bindings, 5, batch, 1, 1, 1);
        }
    }
    for (id resource in reads) [resource mpsConsumeRead];
    MPSMatrixConsume((id[]){rowIndices, columnIndices}, 2);
}
#else
MPS_MATRIX_UNAVAILABLE_GETTER(NSUInteger, copyRows)
MPS_MATRIX_UNAVAILABLE_GETTER(NSUInteger, copyColumns)
MPS_MATRIX_UNAVAILABLE_GETTER(BOOL, sourcesAreTransposed)
MPS_MATRIX_UNAVAILABLE_GETTER(BOOL, destinationsAreTransposed)

- (instancetype)initWithDevice:(id<MTLDevice>)device copyRows:(NSUInteger)copyRows copyColumns:(NSUInteger)copyColumns
          sourcesAreTransposed:(BOOL)sourcesAreTransposed destinationsAreTransposed:(BOOL)destinationsAreTransposed
    {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer copyDescriptor:(MPSMatrixCopyDescriptor *)copyDescriptor {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer copyDescriptor:(MPSMatrixCopyDescriptor *)copyDescriptor
             rowPermuteIndices:(nullable MPSVector *)rowPermuteIndices rowPermuteOffset:(NSUInteger)rowPermuteOffset
          columnPermuteIndices:(nullable MPSVector *)columnPermuteIndices columnPermuteOffset:(NSUInteger)columnPermuteOffset {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixSum {
#if __OBJC2__
    MPSMatrixConfiguration _config;
    MTLOrigin _resultMatrixOrigin;
#endif
}
#if __OBJC2__
@synthesize resultMatrixOrigin = _resultMatrixOrigin;

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device count:0 rows:0 columns:0 transpose:NO];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device count:(NSUInteger)count rows:(NSUInteger)rows
                        columns:(NSUInteger)columns transpose:(BOOL)transpose {
    if ((self = [super initWithDevice:device])) {
        _config = (MPSMatrixConfiguration){.rows = rows, .columns = columns, .interior = count, .flags = transpose ? 1u : 0u};
    }
    return self;
}

- (NSUInteger)rows { return _config.rows; }
- (NSUInteger)columns { return _config.columns; }
- (NSUInteger)count { return _config.interior; }
- (BOOL)transpose { return (_config.flags & 1u) != 0; }

MPS_MATRIX_NEURON(NO)

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _config = MPSMatrixDecodeConfiguration(coder);
        _resultMatrixOrigin = MPSMatrixDecodeOrigin(coder, @"resultMatrixOrigin");
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    MPSMatrixEncodeConfiguration(coder, _config);
    MPSMatrixEncodeOrigin(coder, _resultMatrixOrigin, @"resultMatrixOrigin");
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSMatrixSum *copy = [super copyWithZone:zone device:device];
    if (copy) {
        copy->_config = _config;
        copy.resultMatrixOrigin = _resultMatrixOrigin;
    }
    return copy;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command sourceMatrices:(NSArray<MPSMatrix *> *)sources
                  resultMatrix:(MPSMatrix *)result scaleVector:(MPSVector *)scales offsetVector:(MPSVector *)offsets
                     biasVector:(MPSVector *)bias startIndex:(NSUInteger)startIndex {
    MPSMatrixRequire(!scales || scales.dataType == MPSDataTypeFloat32, @"MPS matrix sum requires Float32 scales");
    // QUIRK: nil scale and offset vectors mean unit scales and zero offsets. Evidence: black box on
    // macOS 27.3, arm64 (tier 2). Test: mps-matrix.
    MPSMatrixRequire(startIndex <= sources.count && self.count <= sources.count - startIndex,
        @"MPS matrix sum range exceeds its source list");
    if (!self.count || !self.rows || !self.columns) return;
    MPSMatrixBinding dest = MPSMatrixBind(self, command, result, _resultMatrixOrigin, self.rows, self.columns, MPSMatrixFloat);
    MPSMatrixBinding biasView = MPSVectorBind(self, command, bias, 0, self.columns, MPSMatrixFloat, YES);
    MPSMatrixBinding work = MPSMatrixScratch(self, self.rows, self.columns);
    id<MTLComputePipelineState> pipeline = MPSMatrixPipeline(self, combination, @"mps_matrix_sum");
    MTLOrigin zero = MTLOriginMake(0, 0, 0);
    NSMutableArray *reads = [NSMutableArray arrayWithCapacity:self.count];
    NSMutableData *plan = [NSMutableData dataWithLength:MPSCheckedMultiply(self.count, sizeof(CombinationPass))];
    CombinationPass *passes = plan.mutableBytes;
    NSUInteger requiredRows = self.transpose ? self.columns : self.rows;
    NSUInteger requiredColumns = self.transpose ? self.rows : self.columns;
    for (NSUInteger i = 0; i < self.count; ++i) {
        NSUInteger index = startIndex + i;
        MPSMatrix *input = [sources objectAtIndex:index];
        MPSMatrixRequire(requiredRows <= input.rows && requiredColumns <= input.columns,
            @"MPS matrix sum source extent is too small");
        MPSMatrixBinding source = MPSMatrixBind(self, command, input, zero, input.rows, input.columns, MPSMatrixFloat);
        CombinationPass pass = {.bindings = {
            source, dest,
            MPSVectorBind(self, command, scales, index, 1, MPSMatrixFloat, YES),
            MPSVectorBind(self, command, offsets, MPSCheckedMultiply(index, 2), 2, MPSMatrixIndex, YES),
            biasView, work,
        }, .parameters = MPSMatrixMakePass(_config)};
        MPSMatrixBatchCount(0, dest.batches, pass.bindings, 5);
        pass.parameters.interior = MPSMatrixUInt(input.rows);
        pass.parameters.index = MPSMatrixUInt(input.columns);
        if (!i) pass.parameters.flags |= 2;
        if (i + 1 == self.count) pass.parameters.flags |= 4;
        passes[i] = pass;
        if (![reads containsObject:input]) [reads addObject:input];
    }
    for (NSUInteger batch = 0; batch < dest.batches; ++batch) {
        for (NSUInteger i = 0; i < self.count; ++i) {
            const CombinationPass *pass = &passes[i];
            MPSMatrixDispatch(self, command, pipeline, pass->parameters, pass->bindings, 6, batch, 1, self.columns, self.rows);
        }
    }
    for (MPSMatrix *input in reads) [input mpsConsumeRead];
    MPSMatrixConsume((id[]){scales, offsets, bias}, 3);
}
#else
MPS_MATRIX_UNAVAILABLE_GETTER(NSUInteger, rows)
MPS_MATRIX_UNAVAILABLE_GETTER(NSUInteger, columns)
MPS_MATRIX_UNAVAILABLE_GETTER(NSUInteger, count)
MPS_MATRIX_UNAVAILABLE_GETTER(BOOL, transpose)
MPS_MATRIX_UNAVAILABLE_PROPERTY(MTLOrigin, resultMatrixOrigin, setResultMatrixOrigin)
MPS_MATRIX_UNAVAILABLE_GETTER(float, neuronParameterA)
MPS_MATRIX_UNAVAILABLE_GETTER(float, neuronParameterB)
MPS_MATRIX_UNAVAILABLE_GETTER(float, neuronParameterC)

- (instancetype)initWithDevice:(id<MTLDevice>)device count:(NSUInteger)count rows:(NSUInteger)rows columns:(NSUInteger)columns
                      transpose:(BOOL)transpose {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)a parameterB:(float)b parameterC:(float)c {
    MPSMatrixRequiresDevice();
}

- (MPSCNNNeuronType)neuronType {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrices:(NSArray<MPSMatrix *> *)sourceMatrices
                  resultMatrix:(MPSMatrix *)resultMatrix scaleVector:(nullable MPSVector *)scaleVector
                  offsetVector:(nullable MPSVector *)offsetVector biasVector:(nullable MPSVector *)biasVector
                    startIndex:(NSUInteger)startIndex {
    MPSMatrixRequiresDevice();
}
#endif
@end
