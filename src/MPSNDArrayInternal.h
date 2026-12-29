// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSNDArray.h>

enum { MPSNDArrayMaxDimensions = 16 };

typedef struct {
    NSUInteger rank;
    NSUInteger lengths[MPSNDArrayMaxDimensions];
    NSUInteger strides[MPSNDArrayMaxDimensions];
    NSUInteger bitOffset;
} MPSNDArrayLayout;

#if __OBJC2__

@interface MPSNDArray (MPSNDArrayStorage)
- (MPSNDArrayLayout)mpsLayout;
- (id<MTLBuffer>)mpsBuffer;
- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;
- (void)mpsConsumeRead;
@end

__attribute__((visibility("hidden"))) void MPSNDArrayCopy(id<MTLCommandBuffer> commandBuffer, id<MTLBuffer> source, id<MTLBuffer> destination,
                    MPSDataType sourceType, MPSDataType destinationType, MPSNDArrayLayout sourceLayout,
                    MPSNDArrayLayout destinationLayout);

__attribute__((visibility("hidden"))) void MPSNDArrayTransferBuffer(MPSNDArray *array, id<MTLCommandBuffer> commandBuffer, id<MTLBuffer> buffer,
                              MPSDataType type, NSUInteger offset, const NSInteger *rowStrides, BOOL exporting);
__attribute__((visibility("hidden"))) void MPSNDArrayTransferImages(MPSNDArray *array, id<MTLCommandBuffer> commandBuffer,
                              MPSImageBatch *images, MPSImageCoordinate offset, BOOL exporting);

#endif
