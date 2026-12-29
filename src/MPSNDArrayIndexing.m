// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSNDArrayGather.h>
#import <MetalPerformanceShaders/MPSNDArrayStridedSlice.h>
#import <MetalPerformanceShaders/MPSNDArrayIdentity.h>
#import "MPSNDArrayKernelInternal.h"
#import <Metal/stubs.h>

#if __OBJC2__
@interface MPSNDArrayIdentity ()
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
@end

static void checkCopyTypes(MPSDataType source, MPSDataType destination) {
    if (source != destination && (!MPSNDArrayCanConvertType(source) || !MPSNDArrayCanConvertType(destination))) {
        [NSException raise:NSGenericException format:@"MPSNDArray copy conversion from 0x%x to 0x%x is unavailable",
            (unsigned)source, (unsigned)destination];
    }
}

static void recordState(MPSNDArrayGradientState *state, NSArray<MPSNDArray *> *sources,
                        MPSNDArray *destination, MPSNDArrayKernelPass pass) {
    MPSNDArrayRecordedGradient settings = {.pass = pass, .sourceCount = sources.count, .destination = destination.mpsLayout};
    for (NSUInteger i = 0; i < sources.count; i++) {
        settings.sources[i] = sources[i].mpsLayout;
    }
    [state mpsRecordGradient:settings];
}

static void checkRecordedShape(MPSNDArray *array, MPSNDArrayLayout recorded) {
    MPSNDArrayCheckShape(array, [MPSNDArrayDescriptor descriptorWithDataType:array.dataType
        dimensionCount:recorded.rank dimensionSizes:recorded.lengths]);
}

static BOOL isGatherIndexType(MPSDataType type) {
    NSUInteger width = type & 0xffff;
    return (type & ~(MPSDataTypeSignedBit | 0xffffu)) == 0 && width >= 2 && width <= 64 && !(width & (width - 1));
}

@implementation MPSNDArrayGather
@synthesize axis = _axis;

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _axis = (NSUInteger)[coder decodeInt64ForKey:@"ndarray.gatherAxis"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:(int64_t)_axis forKey:@"ndarray.gatherAxis"];
}

- (void)mpsCopySettingsToKernel:(MPSNDArrayMultiaryBase *)copy {
    [super mpsCopySettingsToKernel:copy];
    ((MPSNDArrayGather *)copy).axis = self.axis;
}

- (MPSNDArrayDescriptor *)destinationArrayDescriptorForSourceArrays:(NSArray<MPSNDArray *> *)sources sourceState:(MPSState *)state {
    [self mpsCheckSources:sources];
    // GUESS: Reject invalid axes and accept signed or unsigned integer indices.
    if (sources.count != 2 || _axis >= sources[0].numberOfDimensions || sources[1].numberOfDimensions != 1 ||
        !isGatherIndexType(sources[1].dataType)) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray gather requires a valid axis and a one-dimensional integer index array"];
    }
    MPSNDArrayLayout shape = sources[0].mpsLayout;
    shape.lengths[_axis] = [sources[1] lengthOfDimension:0];
    // QUIRK: a gather keeps the element type of its primary source. Evidence: black box on macOS
    // 27.3, arm64 (tier 2). Test: mps-ndarray.
    return [MPSNDArrayDescriptor descriptorWithDataType:sources[0].dataType dimensionCount:shape.rank dimensionSizes:shape.lengths];
}

- (Class)mpsResultStateClass {
    return [MPSNDArrayGatherGradientState class];
}

- (void)mpsRecordState:(MPSNDArrayGradientState *)state sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    MPSNDArrayCheckShape(destination, [self destinationArrayDescriptorForSourceArrays:sources sourceState:nil]);
    recordState(state, sources, destination, (MPSNDArrayKernelPass){.operation = MPSNDArrayKernelGather, .axis = (uint32_t)_axis});
}

- (void)mpsEncodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                        sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    MPSNDArrayCheckShape(destination, [self destinationArrayDescriptorForSourceArrays:sources sourceState:nil]);
    checkCopyTypes(sources[0].dataType, destination.dataType);
    MPSNDArray *inputs[MPSNDArrayKernelInputCount] = {sources[0], sources[1]};
    MPSNDArrayEncodePass(self, commandBuffer, encoder, inputs, destination,
        (MPSNDArrayKernelPass){.operation = MPSNDArrayKernelGather, .axis = (uint32_t)_axis}, NO);
}
@end

@implementation MPSNDArrayGatherGradient
- (void)mpsEncodeGradientToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sources:(NSArray<MPSNDArray *> *)sources
                  gradient:(MPSNDArray *)gradient state:(MPSNDArrayGradientState *)state destination:(MPSNDArray *)destination {
    MPSNDArrayRecordedGradient settings = [state mpsRecordedGradient];
    if (settings.pass.operation != MPSNDArrayKernelGather || sources.count != settings.sourceCount || !gradient ||
        !isGatherIndexType(sources[1].dataType)) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray gather gradient requires gather state and an integer index array"];
    }
    checkRecordedShape(sources[0], settings.sources[0]);
    checkRecordedShape(sources[1], settings.sources[1]);
    checkRecordedShape(gradient, settings.destination);
    if (!(gradient.dataType == MPSDataTypeFloat32 || gradient.dataType == MPSDataTypeFloat16 ||
          gradient.dataType == MPSDataTypeBFloat16) || !MPSNDArrayCanConvertType(destination.dataType)) {
        [NSException raise:NSGenericException format:@"MPSNDArray gather gradient requires floating-point incoming gradients and a scalar destination"];
    }
    settings.pass.operation = MPSNDArrayKernelGatherGradient;
    MPSNDArray *inputs[MPSNDArrayKernelInputCount] = {sources[0], sources[1], gradient};
    MPSNDArrayEncodePass(self, commandBuffer, nil, inputs, destination, settings.pass, NO);
}
@end

@implementation MPSNDArrayStridedSlice {
    MPSNDArrayOffsets _sliceStrides;
    BOOL _setStrides;
}

- (MPSNDArrayOffsets)strides {
    // QUIRK: reads as all zero until set. Observed on macOS 27.3, arm64 (tier 2). Test: mps_ndarray.
    // GUESS: a slice whose strides were never set takes every element.
    return _sliceStrides;
}

- (void)setStrides:(MPSNDArrayOffsets)strides {
    _sliceStrides = strides;
    _setStrides = YES;
}

- (MPSNDArrayOffsets)stridesForSourceIndex:(NSUInteger)index {
    MPSNDArrayOffsets unit = [super stridesForSourceIndex:index];
    return _setStrides ? _sliceStrides : unit;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _setStrides = [coder decodeBoolForKey:@"ndarray.sliceHasStrides"];
        if (_setStrides) {
            for (NSUInteger d = 0; d < MPSNDArrayMaxDimensions; d++) {
                _sliceStrides.dimensions[d] = (NSInteger)[coder decodeInt64ForKey:
                    [NSString stringWithFormat:@"ndarray.sliceStride.%lu", (unsigned long)d]];
            }
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeBool:_setStrides forKey:@"ndarray.sliceHasStrides"];
    if (_setStrides) {
        for (NSUInteger d = 0; d < MPSNDArrayMaxDimensions; d++) {
            [coder encodeInt64:_sliceStrides.dimensions[d] forKey:
                [NSString stringWithFormat:@"ndarray.sliceStride.%lu", (unsigned long)d]];
        }
    }
}

- (void)mpsCopySettingsToKernel:(MPSNDArrayMultiaryBase *)copy {
    [super mpsCopySettingsToKernel:copy];
    if (_setStrides) {
        if (_setStrides) {
            ((MPSNDArrayStridedSlice *)copy).strides = _sliceStrides;
        }
    }
}

- (MPSNDArrayKernelPass)mpsSlicePassForSource:(MPSNDArray *)source {
    MPSNDArrayOffsets strides = _setStrides ? _sliceStrides : [super strides];
    MPSNDArrayKernelPass pass = {.operation = MPSNDArrayKernelSlice};
    for (NSUInteger d = 0; d < source.numberOfDimensions; d++) {
        NSInteger stride = strides.dimensions[d];
        // GUESS: Zero stride is invalid. Magnitudes beyond the source length need only one in-range step.
        if (!stride) {
            [NSException raise:NSInvalidArgumentException format:@"An MPSNDArray slice stride cannot be zero"];
        }
        NSInteger length = (NSInteger)MIN(INT32_MAX, MAX(1, [source lengthOfDimension:d]));
        pass.step[d] = (int32_t)MAX(-length, MIN(stride, length));
    }
    return pass;
}

- (MPSNDArrayDescriptor *)destinationArrayDescriptorForSourceArrays:(NSArray<MPSNDArray *> *)sources sourceState:(MPSState *)state {
    [self mpsCheckSources:sources];
    if (sources.count != 1) {
        [NSException raise:NSInvalidArgumentException format:@"An MPSNDArray strided slice needs one source"];
    }
    MPSNDArray *source = sources[0];
    MPSNDArrayKernelPass pass = [self mpsSlicePassForSource:source];
    MPSNDArrayLayout shape = source.mpsLayout;
    // GUESS: Infer the largest in-bounds slice when the caller provides no destination.
    for (NSUInteger d = 0; d < shape.rank; d++) {
        NSUInteger step = (NSUInteger)abs(pass.step[d]);
        NSUInteger length = shape.lengths[d];
        shape.lengths[d] = length / step + (length % step != 0);
    }
    return [MPSNDArrayDescriptor descriptorWithDataType:source.dataType dimensionCount:shape.rank dimensionSizes:shape.lengths];
}

- (Class)mpsResultStateClass {
    return [MPSNDArrayGradientState class];
}

- (void)mpsRecordState:(MPSNDArrayGradientState *)state sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    if (sources.count != 1 || sources[0].numberOfDimensions != destination.numberOfDimensions) {
        [NSException raise:NSInvalidArgumentException format:@"An MPSNDArray strided slice needs a destination of the source rank"];
    }
    recordState(state, sources, destination, [self mpsSlicePassForSource:sources[0]]);
}

- (void)mpsEncodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                        sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    if (sources.count != 1 || sources[0].numberOfDimensions != destination.numberOfDimensions) {
        [NSException raise:NSInvalidArgumentException format:@"An MPSNDArray strided slice needs a destination of the source rank"];
    }
    checkCopyTypes(sources[0].dataType, destination.dataType);
    MPSNDArray *inputs[MPSNDArrayKernelInputCount] = {sources[0]};
    MPSNDArrayEncodePass(self, commandBuffer, encoder, inputs, destination, [self mpsSlicePassForSource:sources[0]], NO);
}
@end

@implementation MPSNDArrayStridedSliceGradient
- (void)mpsEncodeGradientToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sources:(NSArray<MPSNDArray *> *)sources
                  gradient:(MPSNDArray *)gradient state:(MPSNDArrayGradientState *)state destination:(MPSNDArray *)destination {
    MPSNDArrayRecordedGradient settings = [state mpsRecordedGradient];
    if (settings.pass.operation != MPSNDArrayKernelSlice || sources.count != settings.sourceCount || !gradient) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray strided slice gradient requires strided slice state"];
    }
    checkRecordedShape(sources[0], settings.sources[0]);
    checkRecordedShape(gradient, settings.destination);
    checkCopyTypes(gradient.dataType, destination.dataType);
    settings.pass.operation = MPSNDArrayKernelSliceGradient;
    MPSNDArray *inputs[MPSNDArrayKernelInputCount] = {sources[0], nil, gradient};
    MPSNDArrayEncodePass(self, commandBuffer, nil, inputs, destination, settings.pass, NO);
}
@end

@implementation MPSNDArrayIdentity
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}

- (void)mpsEncodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                        sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    if (!(sources.count == 1 && MPSNDArrayElementCount(sources[0].mpsLayout) == MPSNDArrayElementCount(destination.mpsLayout))) {
        [NSException raise:NSInvalidArgumentException format:@"MPSNDArray identity requires equal element counts"];
    }
    checkCopyTypes(sources[0].dataType, destination.dataType);
    MPSNDArray *inputs[MPSNDArrayKernelInputCount] = {sources[0]};
    MPSNDArrayEncodePass(self, commandBuffer, encoder, inputs, destination, (MPSNDArrayKernelPass){0}, NO);
}

- (MPSNDArray *)reshapeWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    shape:(MPSShape *)shape destinationArray:(MPSNDArray *)destination {
    return [self reshapeWithCommandEncoder:nil commandBuffer:commandBuffer sourceArray:source shape:shape destinationArray:destination];
}

- (MPSNDArray *)reshapeWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    dimensionCount:(NSUInteger)rank dimensionSizes:(NSUInteger *)sizes destinationArray:(MPSNDArray *)destination {
    return [self reshapeWithCommandEncoder:nil commandBuffer:commandBuffer sourceArray:source
        dimensionCount:rank dimensionSizes:sizes destinationArray:destination];
}

- (MPSNDArray *)reshapeWithCommandEncoder:(id<MTLComputeCommandEncoder>)encoder commandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceArray:(MPSNDArray *)source shape:(MPSShape *)shape destinationArray:(MPSNDArray *)destination {
    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:source.dataType shape:shape];
    return [self mpsReshapeWithEncoder:encoder commandBuffer:commandBuffer source:source descriptor:descriptor destination:destination];
}

- (MPSNDArray *)reshapeWithCommandEncoder:(id<MTLComputeCommandEncoder>)encoder commandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceArray:(MPSNDArray *)source dimensionCount:(NSUInteger)rank dimensionSizes:(NSUInteger *)sizes
    destinationArray:(MPSNDArray *)destination {
    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:source.dataType dimensionCount:rank dimensionSizes:sizes];
    return [self mpsReshapeWithEncoder:encoder commandBuffer:commandBuffer source:source descriptor:descriptor destination:destination];
}

- (MPSNDArray *)mpsReshapeWithEncoder:(id<MTLComputeCommandEncoder>)encoder commandBuffer:(id<MTLCommandBuffer>)commandBuffer
    source:(MPSNDArray *)source descriptor:(MPSNDArrayDescriptor *)descriptor destination:(MPSNDArray *)destination {
    [self mpsCheckSources:@[source]];
    NSUInteger count = 1;
    for (NSUInteger d = 0; d < descriptor.numberOfDimensions; d++) {
        count *= [descriptor lengthOfDimension:d];
    }
    // GUESS: A reshape with a mismatched element count fails without consuming a read.
    if (count != MPSNDArrayElementCount(source.mpsLayout)) {
        return nil;
    }
    if (!destination) {
        return [source mpsReshapeViewWithDescriptor:descriptor commandBuffer:commandBuffer];
    }
    MPSNDArrayCheckShape(destination, descriptor);
    [self encodeToCommandEncoder:encoder commandBuffer:commandBuffer sourceArrays:@[source] destinationArray:destination];
    return destination;
}
@end

#else
@implementation MPSNDArrayGather
@end
@implementation MPSNDArrayGatherGradient
@end
@implementation MPSNDArrayStridedSlice
@end
@implementation MPSNDArrayStridedSliceGradient
@end
@implementation MPSNDArrayIdentity
@end
#endif
