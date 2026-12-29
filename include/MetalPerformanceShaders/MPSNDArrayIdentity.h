// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNDArrayIdentity_h
#define MPSNDArrayIdentity_h

#import <MetalPerformanceShaders/MPSNDArrayKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(15.0), ios(18.0), macCatalyst(18.0), tvos(18.0), visionos(2.0))
@interface MPSNDArrayIdentity : MPSNDArrayUnaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable MPSNDArray *)reshapeWithCommandBuffer:(nullable id<MTLCommandBuffer>)commandBuffer
    sourceArray:(MPSNDArray *)source shape:(MPSShape *)shape destinationArray:(nullable MPSNDArray *)destination;
- (nullable MPSNDArray *)reshapeWithCommandBuffer:(nullable id<MTLCommandBuffer>)commandBuffer
    sourceArray:(MPSNDArray *)source dimensionCount:(NSUInteger)rank dimensionSizes:(NSUInteger *)sizes
    destinationArray:(nullable MPSNDArray *)destination;
- (nullable MPSNDArray *)reshapeWithCommandEncoder:(nullable id<MTLComputeCommandEncoder>)encoder
    commandBuffer:(nullable id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    shape:(MPSShape *)shape destinationArray:(nullable MPSNDArray *)destination;
- (nullable MPSNDArray *)reshapeWithCommandEncoder:(nullable id<MTLComputeCommandEncoder>)encoder
    commandBuffer:(nullable id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    dimensionCount:(NSUInteger)rank dimensionSizes:(NSUInteger *)sizes destinationArray:(nullable MPSNDArray *)destination;
@end

NS_ASSUME_NONNULL_END

#endif
