// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNNReshape_h
#define MPSNNReshape_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReshape : MPSCNNKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
    reshapedWidth:(NSUInteger)reshapedWidth reshapedHeight:(NSUInteger)reshapedHeight
    reshapedFeatureChannels:(NSUInteger)reshapedFeatureChannels API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0))
    NS_SWIFT_NAME(encode(commandBuffer:sourceImage:reshapedWidth:reshapedHeight:reshapedFeatureChannels:));
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
    destinationState:(MPSState * _Nullable *)outState destinationStateIsTemporary:(BOOL)isTemporary
    reshapedWidth:(NSUInteger)reshapedWidth reshapedHeight:(NSUInteger)reshapedHeight
    reshapedFeatureChannels:(NSUInteger)reshapedFeatureChannels API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0))
    NS_SWIFT_NAME(encode(commandBuffer:sourceImage:destinationState:destinationStateIsTemporary:reshapedWidth:reshapedHeight:reshapedFeatureChannels:));
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImages
    reshapedWidth:(NSUInteger)reshapedWidth reshapedHeight:(NSUInteger)reshapedHeight
    reshapedFeatureChannels:(NSUInteger)reshapedFeatureChannels API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0))
    NS_SWIFT_NAME(encodeBatch(commandBuffer:sourceImages:reshapedWidth:reshapedHeight:reshapedFeatureChannels:));
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImages
    destinationStates:(MPSStateBatch * _Nullable *)outStates destinationStateIsTemporary:(BOOL)isTemporary
    reshapedWidth:(NSUInteger)reshapedWidth reshapedHeight:(NSUInteger)reshapedHeight
    reshapedFeatureChannels:(NSUInteger)reshapedFeatureChannels API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0))
    NS_SWIFT_NAME(encodeBatch(commandBuffer:sourceImages:destinationStates:destinationStateIsTemporary:reshapedWidth:reshapedHeight:reshapedFeatureChannels:));

@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNReshapeGradient : MPSCNNGradientKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNPad : MPSCNNKernel

@property (nonatomic) MPSImageCoordinate paddingSizeBefore;
@property (nonatomic) MPSImageCoordinate paddingSizeAfter;
@property (nonatomic) float fillValue;

- (instancetype)initWithDevice:(id<MTLDevice>)device;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    paddingSizeBefore:(MPSImageCoordinate)paddingSizeBefore paddingSizeAfter:(MPSImageCoordinate)paddingSizeAfter;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    paddingSizeBefore:(MPSImageCoordinate)paddingSizeBefore paddingSizeAfter:(MPSImageCoordinate)paddingSizeAfter
    fillValueArray:(nullable NSData *)fillValueArray NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1))
@interface MPSNNPadGradient : MPSCNNGradientKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END

#endif
