// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSNDArrayKernelInternal.h"
#import <MetalPerformanceShaders/MPSNDArrayGather.h>
#import "MPSTemporaryResources.h"
#import <Metal/stubs.h>

#if __OBJC2__
@interface MPSNDArrayMultiaryBase () {
    NSUInteger _sourceCount;
}
@end

@interface MPSNDArrayMultiaryKernel ()
- (void)mpsEncodeForward:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                 sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination;
@end

@interface MPSNDArrayMultiaryGradientKernel () {
    NSUInteger _sourceGradientIndex;
}
@end

@interface MPSNDArrayGradientState () {
    MPSNDArrayRecordedGradient _settings;
    BOOL _recorded;
}
@end

static void checkSourceIndex(NSUInteger index, NSUInteger count) {
    // GUESS: Reject indices outside the configured range instead of reporting geometry for a missing source.
    if (index >= count) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray source index is out of range"];
    }
}

static void checkCommandBuffer(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer) {
    if (!commandBuffer || commandBuffer.device != kernel.device || commandBuffer.status >= MTLCommandBufferStatusCommitted) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray kernel requires an uncommitted command buffer on its device"];
    }
}

@implementation MPSNDArrayGradientState
- (void)mpsRecordGradient:(MPSNDArrayRecordedGradient)settings {
    _settings = settings;
    _recorded = YES;
}

- (MPSNDArrayRecordedGradient)mpsRecordedGradient {
    if (!_recorded) {
        [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray gradient state has no recorded forward operation"];
    }
    return _settings;
}
@end

@implementation MPSNDArrayGatherGradientState
@end

@implementation MPSNDArrayMultiaryBase
@synthesize destinationArrayAllocator = _destinationArrayAllocator;

- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)count {
    if ((self = [super initWithDevice:device])) {
        _sourceCount = count;
        // QUIRK: the default destination allocator gives temporary arrays. Undocumented; observed on macOS 27.3,
        // arm64 (tier 2). Test: mps_measured.
        _destinationArrayAllocator = [[MPSTemporaryNDArray defaultAllocator] retain];
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        // Darling's archive holds only the configuration and the allocator identity.
        if (![coder containsValueForKey:@"ndarray.sourceCount"]) {
            [coder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError
                userInfo:@{NSLocalizedDescriptionKey:@"Unknown MPSNDArray kernel archive format"}]];
            [self release];
            return nil;
        }
        _sourceCount = (NSUInteger)[coder decodeInt64ForKey:@"ndarray.sourceCount"];
        NSInteger allocator = [coder decodeIntegerForKey:@"ndarray.allocator"];
        if (allocator == 2) {
            NSString *name = [coder decodeObjectOfClass:[NSString class] forKey:@"ndarray.allocatorClass"];
            Class type = name ? NSClassFromString(name) : Nil;
            if (![type conformsToProtocol:@protocol(MPSNDArrayAllocator)] ||
                ![type conformsToProtocol:@protocol(NSSecureCoding)] || ![type supportsSecureCoding]) {
                [coder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError
                    userInfo:@{NSLocalizedDescriptionKey:@"Invalid MPSNDArray allocator class"}]];
                [self release];
                return nil;
            }
            _destinationArrayAllocator = [[coder decodeObjectOfClass:type forKey:@"ndarray.customAllocator"] retain];
            if (!_destinationArrayAllocator) {
                [self release];
                return nil;
            }
        } else {
            _destinationArrayAllocator = [(allocator == 1 ? [MPSNDArray defaultAllocator] :
                [MPSTemporaryNDArray defaultAllocator]) retain];
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:(int64_t)_sourceCount forKey:@"ndarray.sourceCount"];
    id allocator = self.destinationArrayAllocator;
    if (allocator == [MPSTemporaryNDArray defaultAllocator]) {
        [coder encodeInteger:0 forKey:@"ndarray.allocator"];
    } else if (allocator == [MPSNDArray defaultAllocator]) {
        [coder encodeInteger:1 forKey:@"ndarray.allocator"];
    } else {
        if (![allocator conformsToProtocol:@protocol(NSSecureCoding)] || ![[allocator class] supportsSecureCoding]) {
            [NSException raise:NSInvalidArgumentException format:@"Archiving a custom MPSNDArray allocator requires NSSecureCoding"];
        }
        [coder encodeInteger:2 forKey:@"ndarray.allocator"];
        [coder encodeObject:NSStringFromClass([allocator class]) forKey:@"ndarray.allocatorClass"];
        [coder encodeObject:allocator forKey:@"ndarray.customAllocator"];
    }
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSNDArrayMultiaryBase *copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device
                                                                     sourceCount:_sourceCount];
    if (copy) {
        copy.label = self.label;
        copy.options = self.options;
        copy.destinationArrayAllocator = self.destinationArrayAllocator;
        [self mpsCopySettingsToKernel:copy];
    }
    return (id)copy;
}

- (void)mpsCopySettingsToKernel:(MPSNDArrayMultiaryBase *)copy {
}

- (void)dealloc {
    [_destinationArrayAllocator release];
    [super dealloc];
}

- (NSUInteger)mpsSourceCount {
    return _sourceCount;
}

- (void)mpsCheckSources:(NSArray<MPSNDArray *> *)sources {
    if (sources.count > _sourceCount) {
        [NSException raise:NSInvalidArgumentException format:@"Too many sources for this MPSNDArray kernel"];
    }
    for (MPSNDArray *source in sources) {
        if (![source isKindOfClass:[MPSNDArray class]] || source.device != self.device) {
            [NSException raise:NSInvalidArgumentException format:@"The MPSNDArray sources and kernel must use the same device"];
        }
    }
}

- (MPSNDArrayOffsets)offsetsAtSourceIndex:(NSUInteger)index {
    checkSourceIndex(index, _sourceCount);
    return (MPSNDArrayOffsets){0};
}

- (MPSImageEdgeMode)edgeModeAtSourceIndex:(NSUInteger)index {
    checkSourceIndex(index, _sourceCount);
    return MPSImageEdgeModeZero;
}

- (MPSNDArraySizes)kernelSizesForSourceIndex:(NSUInteger)index {
    checkSourceIndex(index, _sourceCount);
    MPSNDArraySizes sizes;
    for (NSUInteger d = 0; d < MPSNDArrayMaxDimensions; d++) {
        sizes.dimensions[d] = 1;
    }
    return sizes;
}

- (MPSNDArrayOffsets)stridesForSourceIndex:(NSUInteger)index {
    checkSourceIndex(index, _sourceCount);
    MPSNDArrayOffsets strides;
    for (NSUInteger d = 0; d < MPSNDArrayMaxDimensions; d++) {
        strides.dimensions[d] = 1;
    }
    return strides;
}

- (MPSNDArraySizes)dilationRatesForSourceIndex:(NSUInteger)index {
    return [self kernelSizesForSourceIndex:index];
}

- (MPSState *)resultStateForSourceArrays:(NSArray<MPSNDArray *> *)sources sourceStates:(NSArray<MPSState *> *)states
                       destinationArray:(MPSNDArray *)destination {
    return nil;
}

- (MPSNDArrayDescriptor *)destinationArrayDescriptorForSourceArrays:(NSArray<MPSNDArray *> *)sources sourceState:(MPSState *)state {
    [self mpsCheckSources:sources];
    MPSNDArray *first = sources.firstObject;
    if (!first) {
        [NSException raise:NSInvalidArgumentException format:@"An MPSNDArray result descriptor requires a source array"];
    }
    // GUESS: Preserve the first source's data type in the absence of a kernel-specific rule.
    return MPSNDArrayDescriptorForArray(first, first.dataType);
}

- (MPSNDArray *)mpsAllocateDestination:(MPSNDArrayDescriptor *)descriptor commandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    checkCommandBuffer(self, commandBuffer);
    MPSNDArray *destination = [self.destinationArrayAllocator arrayForCommandBuffer:commandBuffer
                                                                   arrayDescriptor:descriptor kernel:self];
    if (!destination) {
        [NSException raise:NSGenericException format:@"The MPSNDArray destination allocator failed"];
    }
    [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> completed) {
        (void)[destination class];
    }];
    return destination;
}
@end

@implementation MPSNDArrayMultiaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)count {
    return [super initWithDevice:device sourceCount:count];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}

- (Class)mpsResultStateClass {
    return Nil;
}

- (void)mpsRecordState:(MPSNDArrayGradientState *)state sources:(NSArray<MPSNDArray *> *)sources
           destination:(MPSNDArray *)destination {
}

- (MPSState *)resultStateForSourceArrays:(NSArray<MPSNDArray *> *)sources sourceStates:(NSArray<MPSState *> *)states
                       destinationArray:(MPSNDArray *)destination {
    Class stateClass = [self mpsResultStateClass];
    if (!stateClass) {
        return nil;
    }
    [self mpsCheckSources:sources];
    MPSNDArrayGradientState *state = [[[stateClass alloc] initWithResources:@[]] autorelease];
    [self mpsRecordState:state sources:sources destination:destination];
    return state;
}

- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources {
    return [self encodeToCommandBuffer:commandBuffer sourceArrays:sources resultState:NULL outputStateIsTemporary:NO];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources
            destinationArray:(MPSNDArray *)destination {
    [self encodeToCommandBuffer:commandBuffer sourceArrays:sources resultState:nil destinationArray:destination];
}

- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources
    resultState:(MPSState **)outState outputStateIsTemporary:(BOOL)temporary {
    MPSNDArrayDescriptor *descriptor = [self destinationArrayDescriptorForSourceArrays:sources sourceState:nil];
    MPSNDArray *destination = [self mpsAllocateDestination:descriptor commandBuffer:commandBuffer];
    MPSState *state = nil;
    @try {
        Class stateClass = [self mpsResultStateClass];
        if (outState && stateClass) {
            state = temporary ? [stateClass temporaryStateWithCommandBuffer:commandBuffer bufferSize:sizeof(MPSNDArrayRecordedGradient)] :
                [self resultStateForSourceArrays:sources sourceStates:nil destinationArray:destination];
        }
        [self encodeToCommandBuffer:commandBuffer sourceArrays:sources resultState:state destinationArray:destination];
    } @catch (NSException *exception) {
        if ([destination isKindOfClass:[MPSTemporaryNDArray class]]) {
            ((MPSTemporaryNDArray *)destination).readCount = 0;
        }
        if (state.isTemporary) {
            state.readCount = 0;
        }
        @throw;
    }
    if (outState) {
        *outState = state;
    }
    return destination;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources
                  resultState:(MPSState *)state destinationArray:(MPSNDArray *)destination {
    if (state) {
        Class stateClass = [self mpsResultStateClass];
        if (!stateClass || ![state isKindOfClass:stateClass] || (state.isTemporary && !state.readCount)) {
            [NSException raise:NSInvalidArgumentException format:@"Invalid MPSNDArray forward gradient state"];
        }
        [(MPSNDArrayGradientState *)state mpsCheckCommandBuffer:commandBuffer];
    }
    [self mpsEncodeForward:commandBuffer encoder:nil sources:sources destination:destination];
    if (state) {
        [self mpsRecordState:(MPSNDArrayGradientState *)state sources:sources destination:destination];
    }
}

- (void)encodeToCommandEncoder:(id<MTLComputeCommandEncoder>)encoder commandBuffer:(id<MTLCommandBuffer>)commandBuffer
                  sourceArrays:(NSArray<MPSNDArray *> *)sources destinationArray:(MPSNDArray *)destination {
    // GUESS: A nil encoder requests the usual command-buffer encoding path.
    [self mpsEncodeForward:commandBuffer encoder:encoder sources:sources destination:destination];
}

- (void)mpsEncodeForward:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                 sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    checkCommandBuffer(self, commandBuffer);
    [self mpsCheckSources:sources];
    [self mpsEncodeToCommandBuffer:commandBuffer encoder:encoder sources:sources destination:destination];
}

- (void)mpsEncodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                        sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination {
    [NSException raise:NSGenericException format:@"%@ requires a concrete MPSNDArray forward operation", self.class];
}
@end

@implementation MPSNDArrayMultiaryGradientKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)count sourceGradientIndex:(NSUInteger)index {
    if (index >= count) {
        [self release];
        checkSourceIndex(index, count);
        return nil;
    }
    if ((self = [super initWithDevice:device sourceCount:count])) {
        _sourceGradientIndex = index;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _sourceGradientIndex = (NSUInteger)[coder decodeInt64ForKey:@"ndarray.gradientIndex"];
        checkSourceIndex(_sourceGradientIndex, self.mpsSourceCount);
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:(int64_t)_sourceGradientIndex forKey:@"ndarray.gradientIndex"];
}

- (void)mpsCopySettingsToKernel:(MPSNDArrayMultiaryBase *)copy {
    [super mpsCopySettingsToKernel:copy];
    ((MPSNDArrayMultiaryGradientKernel *)copy)->_sourceGradientIndex = _sourceGradientIndex;
}

- (MPSNDArrayDescriptor *)destinationArrayDescriptorForSourceArrays:(NSArray<MPSNDArray *> *)sources sourceState:(MPSState *)state {
    [self mpsCheckSources:sources];
    checkSourceIndex(_sourceGradientIndex, sources.count);
    MPSNDArray *source = sources[_sourceGradientIndex];
    return MPSNDArrayDescriptorForArray(source, source.dataType);
}

- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state {
    MPSNDArrayDescriptor *descriptor = [self destinationArrayDescriptorForSourceArrays:sources sourceState:state];
    MPSNDArray *destination = [self mpsAllocateDestination:descriptor commandBuffer:commandBuffer];
    @try {
        [self encodeToCommandBuffer:commandBuffer sourceArrays:sources sourceGradient:gradient
            gradientState:state destinationArray:destination];
    } @catch (NSException *exception) {
        if ([destination isKindOfClass:[MPSTemporaryNDArray class]]) {
            ((MPSTemporaryNDArray *)destination).readCount = 0;
        }
        @throw;
    }
    return destination;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state destinationArray:(MPSNDArray *)destination {
    checkCommandBuffer(self, commandBuffer);
    [self mpsCheckSources:sources];
    if (![state isKindOfClass:[MPSNDArrayGradientState class]] || (state.isTemporary && !state.readCount)) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid or exhausted MPSNDArray gradient state"];
    }
    [(MPSNDArrayGradientState *)state mpsCheckCommandBuffer:commandBuffer];
    MPSNDArrayCheckShape(destination, [self destinationArrayDescriptorForSourceArrays:sources sourceState:state]);
    [self mpsEncodeGradientToCommandBuffer:commandBuffer sources:sources gradient:gradient
        state:(MPSNDArrayGradientState *)state destination:destination];
    if (state.isTemporary) {
        state.readCount = MPSAdjustReadCount(state.readCount, -1);
    }
}

- (void)mpsEncodeGradientToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sources:(NSArray<MPSNDArray *> *)sources
                  gradient:(MPSNDArray *)gradient state:(MPSNDArrayGradientState *)state destination:(MPSNDArray *)destination {
    [NSException raise:NSGenericException format:@"%@ requires a concrete MPSNDArray gradient operation", self.class];
}
@end

@implementation MPSNDArrayUnaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device sourceCount:1];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}

- (MPSNDArrayOffsets)offsets {
    return [self offsetsAtSourceIndex:0];
}

- (MPSImageEdgeMode)edgeMode {
    return [self edgeModeAtSourceIndex:0];
}

- (MPSNDArraySizes)kernelSizes {
    return [self kernelSizesForSourceIndex:0];
}

- (MPSNDArrayOffsets)strides {
    return [self stridesForSourceIndex:0];
}

- (MPSNDArraySizes)dilationRates {
    return [self dilationRatesForSourceIndex:0];
}

- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source {
    return [self encodeToCommandBuffer:commandBuffer sourceArrays:@[source]];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
            destinationArray:(MPSNDArray *)destination {
    [self encodeToCommandBuffer:commandBuffer sourceArrays:@[source] destinationArray:destination];
}

- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    resultState:(MPSState **)state outputStateIsTemporary:(BOOL)temporary {
    return [self encodeToCommandBuffer:commandBuffer sourceArrays:@[source] resultState:state outputStateIsTemporary:temporary];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    resultState:(MPSState *)state destinationArray:(MPSNDArray *)destination {
    [self encodeToCommandBuffer:commandBuffer sourceArrays:@[source] resultState:state destinationArray:destination];
}
@end

@implementation MPSNDArrayBinaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device sourceCount:2];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}

- (MPSNDArrayOffsets)primaryOffsets {
    return [self offsetsAtSourceIndex:0];
}

- (MPSImageEdgeMode)primaryEdgeMode {
    return [self edgeModeAtSourceIndex:0];
}

- (MPSNDArraySizes)primaryKernelSizes {
    return [self kernelSizesForSourceIndex:0];
}

- (MPSNDArrayOffsets)primaryStrides {
    return [self stridesForSourceIndex:0];
}

- (MPSNDArraySizes)primaryDilationRates {
    return [self dilationRatesForSourceIndex:0];
}

- (MPSNDArrayOffsets)secondaryOffsets {
    return [self offsetsAtSourceIndex:1];
}

- (MPSImageEdgeMode)secondaryEdgeMode {
    return [self edgeModeAtSourceIndex:1];
}

- (MPSNDArraySizes)secondaryKernelSizes {
    return [self kernelSizesForSourceIndex:1];
}

- (MPSNDArrayOffsets)secondaryStrides {
    return [self stridesForSourceIndex:1];
}

- (MPSNDArraySizes)secondaryDilationRates {
    return [self dilationRatesForSourceIndex:1];
}

- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary {
    return [self encodeToCommandBuffer:commandBuffer sourceArrays:@[primary, secondary]];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
            destinationArray:(MPSNDArray *)destination {
    [self encodeToCommandBuffer:commandBuffer sourceArrays:@[primary, secondary] destinationArray:destination];
}

- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    resultState:(MPSState **)state outputStateIsTemporary:(BOOL)temporary {
    return [self encodeToCommandBuffer:commandBuffer sourceArrays:@[primary, secondary] resultState:state outputStateIsTemporary:temporary];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    resultState:(MPSState *)state destinationArray:(MPSNDArray *)destination {
    [self encodeToCommandBuffer:commandBuffer sourceArrays:@[primary, secondary] resultState:state destinationArray:destination];
}
@end

@implementation MPSNDArrayUnaryGradientKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device sourceCount:1 sourceGradientIndex:0];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}

- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state {
    return [self encodeToCommandBuffer:commandBuffer sourceArrays:@[source] sourceGradient:gradient gradientState:state];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state destinationArray:(MPSNDArray *)destination {
    [self encodeToCommandBuffer:commandBuffer sourceArrays:@[source] sourceGradient:gradient gradientState:state
        destinationArray:destination];
}
@end

@implementation MPSNDArrayBinaryPrimaryGradientKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device sourceCount:2 sourceGradientIndex:0];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}

- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state {
    return [self encodeToCommandBuffer:commandBuffer sourceArrays:@[primary, secondary] sourceGradient:gradient gradientState:state];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state destinationArray:(MPSNDArray *)destination {
    [self encodeToCommandBuffer:commandBuffer sourceArrays:@[primary, secondary] sourceGradient:gradient gradientState:state
        destinationArray:destination];
}
@end

@implementation MPSNDArrayBinarySecondaryGradientKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device sourceCount:2 sourceGradientIndex:1];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}

- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state {
    return [self encodeToCommandBuffer:commandBuffer sourceArrays:@[primary, secondary] sourceGradient:gradient gradientState:state];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state destinationArray:(MPSNDArray *)destination {
    [self encodeToCommandBuffer:commandBuffer sourceArrays:@[primary, secondary] sourceGradient:gradient gradientState:state
        destinationArray:destination];
}
@end

#else
@implementation MPSNDArrayGradientState
@end
@implementation MPSNDArrayGatherGradientState
@end
@implementation MPSNDArrayMultiaryBase
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    return nil;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)count {
    [self release];
    return nil;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    [coder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderValueNotFoundError
        userInfo:@{NSLocalizedDescriptionKey:@"MPS NDArray kernels require a 64-bit Metal device"}]];
    [self release];
    return nil;
}
@end
@implementation MPSNDArrayMultiaryKernel
@end
@implementation MPSNDArrayMultiaryGradientKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)count sourceGradientIndex:(NSUInteger)index {
    [self release];
    return nil;
}
@end
@implementation MPSNDArrayUnaryKernel
@end
@implementation MPSNDArrayBinaryKernel
@end
@implementation MPSNDArrayUnaryGradientKernel
@end
@implementation MPSNDArrayBinaryPrimaryGradientKernel
@end
@implementation MPSNDArrayBinarySecondaryGradientKernel
@end
#endif
