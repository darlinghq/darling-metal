// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImageCopy_h
#define MPSImageCopy_h

#import <MetalPerformanceShaders/MPSImage.h>
#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSImageCopyToMatrix : MPSKernel

@property (nonatomic) MTLOrigin destinationMatrixOrigin;
@property (nonatomic) NSUInteger destinationMatrixBatchIndex;
@property (nonatomic, readonly) MPSDataLayout dataLayout;

- (instancetype)initWithDevice:(id<MTLDevice>)device dataLayout:(MPSDataLayout)dataLayout NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                  sourceImage:(MPSImage *)sourceImage
            destinationMatrix:(MPSMatrix *)destinationMatrix
    NS_SWIFT_NAME(encode(commandBuffer:sourceImage:destinationMatrix:));
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                        sourceImages:(MPSImageBatch *)sourceImages
                   destinationMatrix:(MPSMatrix *)destinationMatrix
    NS_SWIFT_NAME(encodeBatch(commandBuffer:sourceImages:destinationMatrix:))
    API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));

@end

API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0))
@interface MPSMatrixCopyToImage : MPSKernel

@property (nonatomic) MTLOrigin sourceMatrixOrigin;
@property (nonatomic) NSUInteger sourceMatrixBatchIndex;
@property (nonatomic, readonly) MPSDataLayout dataLayout;

- (instancetype)initWithDevice:(id<MTLDevice>)device dataLayout:(MPSDataLayout)dataLayout NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                 sourceMatrix:(MPSMatrix *)sourceMatrix
             destinationImage:(MPSImage *)destinationImage
    NS_SWIFT_NAME(encode(commandBuffer:sourceMatrix:destinationImage:));
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                        sourceMatrix:(MPSMatrix *)sourceMatrix
                   destinationImages:(MPSImageBatch *)destinationImages
    NS_SWIFT_NAME(encodeBatch(commandBuffer:sourceMatrix:destinationImages:))
    API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));

@end

NS_ASSUME_NONNULL_END
#endif
