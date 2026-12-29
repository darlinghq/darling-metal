// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#pragma once

#import <MetalPerformanceShaders/MPSNDArrayKernel.h>
#import <MetalPerformanceShaders/MPSNDArrayGradientState.h>
#import "MPSNDArrayInternal.h"
#import "MPSNDArrayKernelLayout.h"

#if __OBJC2__
#define MPSNDARRAY_PRIVATE __attribute__((visibility("hidden")))

MPSNDARRAY_PRIVATE NSUInteger MPSNDArrayElementCount(MPSNDArrayLayout layout);
MPSNDARRAY_PRIVATE BOOL MPSNDArrayPackKernelLayout(MPSNDArrayKernelLayout *output, MPSNDArrayLayout layout,
                                                   NSUInteger width, NSUInteger bufferLength);
MPSNDARRAY_PRIVATE BOOL MPSNDArrayKernelNeedsSerialWrites(MPSNDArrayLayout layout, NSUInteger width);
MPSNDARRAY_PRIVATE BOOL MPSNDArrayCanConvertType(MPSDataType type);

MPSNDARRAY_PRIVATE void MPSNDArrayCheckShape(MPSNDArray *array, MPSNDArrayDescriptor *descriptor);
MPSNDARRAY_PRIVATE MPSNDArrayDescriptor *MPSNDArrayDescriptorForArray(MPSNDArray *array, MPSDataType type);
MPSNDARRAY_PRIVATE void MPSNDArrayEncodePass(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer,
    id<MTLComputeCommandEncoder> encoder, MPSNDArray *const *inputs, MPSNDArray *destination,
    MPSNDArrayKernelPass pass, BOOL arithmetic);

@interface MPSNDArray (MPSNDArrayKernelView)
- (MPSNDArray *)mpsReshapeViewWithDescriptor:(MPSNDArrayDescriptor *)descriptor
                              commandBuffer:(id<MTLCommandBuffer>)commandBuffer;
- (MPSNDArray *)mpsReadOwner;
@end

@interface MPSNDArrayMultiaryBase (MPSNDArraySubclass)
- (NSUInteger)mpsSourceCount;
- (void)mpsCheckSources:(NSArray<MPSNDArray *> *)sources;
- (MPSNDArray *)mpsAllocateDestination:(MPSNDArrayDescriptor *)descriptor commandBuffer:(id<MTLCommandBuffer>)commandBuffer;
- (void)mpsCopySettingsToKernel:(MPSNDArrayMultiaryBase *)copy;
@end

@interface MPSNDArrayMultiaryKernel (MPSNDArraySubclass)
- (Class)mpsResultStateClass;
- (void)mpsRecordState:(MPSNDArrayGradientState *)state sources:(NSArray<MPSNDArray *> *)sources
           destination:(MPSNDArray *)destination;
- (void)mpsEncodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer encoder:(id<MTLComputeCommandEncoder>)encoder
                        sources:(NSArray<MPSNDArray *> *)sources destination:(MPSNDArray *)destination;
@end

@interface MPSNDArrayMultiaryGradientKernel (MPSNDArraySubclass)
- (void)mpsEncodeGradientToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sources:(NSArray<MPSNDArray *> *)sources
                  gradient:(MPSNDArray *)gradient state:(MPSNDArrayGradientState *)state destination:(MPSNDArray *)destination;
@end

typedef struct {
    MPSNDArrayKernelPass pass;
    NSUInteger sourceCount;
    MPSNDArrayLayout sources[2];
    MPSNDArrayLayout destination;
} MPSNDArrayRecordedGradient;

@interface MPSNDArrayGradientState (MPSNDArraySettings)
- (void)mpsRecordGradient:(MPSNDArrayRecordedGradient)settings;
- (MPSNDArrayRecordedGradient)mpsRecordedGradient;
- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;
@end
#endif
