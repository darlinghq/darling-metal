// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNKernel_h
#define MPSCNNKernel_h

#import <MetalPerformanceShaders/MPSKernel.h>
#import <MetalPerformanceShaders/MPSNeuralNetworkTypes.h>
#import <MetalPerformanceShaders/MPSNNGradientState.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNKernel : MPSKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
@property (nonatomic) MPSOffset offset;
@property (nonatomic) MTLRegion clipRect;
@property (nonatomic) NSUInteger destinationFeatureChannelOffset;
@property (nonatomic) NSUInteger sourceFeatureChannelOffset;
@property (nonatomic) NSUInteger sourceFeatureChannelMaxCount;
@property (nonatomic) MPSImageEdgeMode edgeMode;
@property (nonatomic, readonly) NSUInteger kernelWidth;
@property (nonatomic, readonly) NSUInteger kernelHeight;
@property (nonatomic, readonly) NSUInteger strideInPixelsX;
@property (nonatomic, readonly) NSUInteger strideInPixelsY;
@property (nonatomic, readonly) NSUInteger dilationRateX;
@property (nonatomic, readonly) NSUInteger dilationRateY;
@property (nonatomic, readonly) BOOL isBackwards API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
@property (nonatomic, readonly) BOOL isStateModified API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, retain) id<MPSNNPadding> padding API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
@property (nonatomic, retain) id<MPSImageAllocator> destinationImageAllocator API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
    destinationImage:(MPSImage *)destinationImage;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
    destinationState:(MPSState *)destinationState destinationImage:(MPSImage *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImages destinationImages:(MPSImageBatch *)destinationImages API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImages
    destinationStates:(MPSStateBatch * _Nullable)destinationStates
    destinationImages:(MPSImageBatch *)destinationImages API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImage *)sourceImage API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImage *)sourceImage destinationState:(MPSState * _Nullable *)outState
    destinationStateIsTemporary:(BOOL)isTemporary API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImages API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImages
    destinationStates:(MPSStateBatch * _Nullable *)outStates
    destinationStateIsTemporary:(BOOL)isTemporary API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSState * _Nullable)resultStateForSourceImage:(MPSImage *)sourceImage
    sourceStates:(NSArray <MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSStateBatch * _Nullable)resultStateBatchForSourceImage:(MPSImageBatch *)sourceImage
    sourceStates:(NSArray<MPSStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSState * _Nullable)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImage *)sourceImage sourceStates:(NSArray <MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSStateBatch * _Nullable)temporaryResultStateBatchForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImage:(MPSImageBatch *)sourceImage
    sourceStates:(NSArray <MPSStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (BOOL)isResultStateReusedAcrossBatch API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (BOOL)appendBatchBarrier API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)sourceImages
    sourceStates:(NSArray<MPSState *> * _Nullable)sourceStates API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (NSUInteger)encodingStorageSizeForSourceImage:(MPSImage *)sourceImage
    sourceStates:(NSArray <MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage * _Nullable)destinationImage API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));
- (NSUInteger)batchEncodingStorageSizeForSourceImage:(MPSImageBatch *)sourceImage
    sourceStates:(NSArray<MPSStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch * _Nullable)destinationImage API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNBinaryKernel : MPSKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
@property (nonatomic) MPSOffset primaryOffset;
@property (nonatomic) MPSOffset secondaryOffset;
@property (nonatomic) MTLRegion clipRect;
@property (nonatomic) NSUInteger destinationFeatureChannelOffset;
@property (nonatomic) NSUInteger primarySourceFeatureChannelOffset API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic) NSUInteger secondarySourceFeatureChannelOffset API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic) NSUInteger primarySourceFeatureChannelMaxCount;
@property (nonatomic) NSUInteger secondarySourceFeatureChannelMaxCount;
@property (nonatomic) MPSImageEdgeMode primaryEdgeMode;
@property (nonatomic) MPSImageEdgeMode secondaryEdgeMode;
@property (nonatomic, readonly) NSUInteger primaryKernelWidth API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, readonly) NSUInteger primaryKernelHeight API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, readonly) NSUInteger secondaryKernelWidth API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, readonly) NSUInteger secondaryKernelHeight API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic) NSUInteger primaryStrideInPixelsX API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic) NSUInteger primaryStrideInPixelsY API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic) NSUInteger secondaryStrideInPixelsX API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic) NSUInteger secondaryStrideInPixelsY API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, readonly) NSUInteger primaryDilationRateX API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, readonly) NSUInteger primaryDilationRateY API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, readonly) NSUInteger secondaryDilationRateX API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, readonly) NSUInteger secondaryDilationRateY API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, readonly) BOOL isBackwards;
@property (nonatomic, readonly) BOOL isStateModified API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@property (nonatomic, retain) id<MPSNNPadding> padding;
@property (nonatomic, retain) id<MPSImageAllocator> destinationImageAllocator;

- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImage:(MPSImage *)primaryImage secondaryImage:(MPSImage *)secondaryImage
    destinationImage:(MPSImage *)destinationImage;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImages:(MPSImageBatch *)primaryImages secondaryImages:(MPSImageBatch *)secondaryImages
    destinationImages:(MPSImageBatch *)destinationImages API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImage:(MPSImage *)primaryImage secondaryImage:(MPSImage *)secondaryImage;
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImages:(MPSImageBatch *)primaryImage secondaryImages:(MPSImageBatch *)secondaryImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImage:(MPSImage *)primaryImage secondaryImage:(MPSImage *)secondaryImage
    destinationState:(MPSState * _Nullable *)outState destinationStateIsTemporary:(BOOL)isTemporary API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImages:(MPSImageBatch *)primaryImages secondaryImages:(MPSImageBatch *)secondaryImages
    destinationStates:(MPSStateBatch * _Nullable *)outState
    destinationStateIsTemporary:(BOOL)isTemporary API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSState * _Nullable)resultStateForPrimaryImage:(MPSImage *)primaryImage
    secondaryImage:(MPSImage *)secondaryImage
    sourceStates:(NSArray <MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSStateBatch * _Nullable)resultStateBatchForPrimaryImage:(MPSImageBatch *)primaryImage
    secondaryImage:(MPSImageBatch *)secondaryImage
    sourceStates:(NSArray <MPSStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSState * _Nullable)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImage:(MPSImage *)primaryImage secondaryImage:(MPSImage *)secondaryImage
    sourceStates:(NSArray <MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSStateBatch * _Nullable)temporaryResultStateBatchForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primaryImage:(MPSImageBatch *)primaryImage secondaryImage:(MPSImageBatch *)secondaryImage
    sourceStates:(NSArray <MPSStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch *)destinationImage API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (BOOL)isResultStateReusedAcrossBatch API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (BOOL)appendBatchBarrier API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)sourceImages
    sourceStates:(NSArray<MPSState *> * _Nullable)sourceStates;
- (NSUInteger)encodingStorageSizeForPrimaryImage:(MPSImage *)primaryImage
    secondaryImage:(MPSImage *)secondaryImage
    sourceStates:(NSArray <MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage * _Nullable)destinationImage API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));
- (NSUInteger)batchEncodingStorageSizeForPrimaryImage:(MPSImageBatch *)primaryImage
    secondaryImage:(MPSImageBatch *)secondaryImage
    sourceStates:(NSArray<MPSStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch * _Nullable)destinationImage API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNGradientKernel : MPSCNNBinaryKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
@property (nonatomic) NSInteger kernelOffsetX;
@property (nonatomic) NSInteger kernelOffsetY;

- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradient:(MPSImage *)sourceGradient sourceImage:(MPSImage *)sourceImage
    gradientState:(MPSState *)gradientState;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradient:(MPSImage *)sourceGradient sourceImage:(MPSImage *)sourceImage
    gradientState:(MPSState *)gradientState destinationGradient:(MPSImage *)destinationGradient;
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradients:(MPSImageBatch *)sourceGradients sourceImages:(MPSImageBatch *)sourceImages
    gradientStates:(MPSStateBatch *)gradientStates;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradients:(MPSImageBatch *)sourceGradients sourceImages:(MPSImageBatch *)sourceImages
    gradientStates:(MPSStateBatch *)gradientStates
    destinationGradients:(MPSImageBatch *)destinationGradients;

@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSCNNMultiaryKernel : MPSKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device
    sourceCount:(NSUInteger)sourceCount NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
@property (nonatomic, readonly) NSUInteger sourceCount;
@property (nonatomic) MTLRegion clipRect;
@property (nonatomic) NSUInteger destinationFeatureChannelOffset;
@property (nonatomic, readonly) BOOL isBackwards;
@property (nonatomic, readonly) BOOL isStateModified;
@property (nonatomic, retain) id<MPSNNPadding> padding;
@property (nonatomic, retain) id<MPSImageAllocator> destinationImageAllocator;

- (MPSOffset)offsetAtIndex:(NSUInteger)index;
- (void)setOffset:(MPSOffset)offset atIndex:(NSUInteger)index;
- (NSUInteger)sourceFeatureChannelOffsetAtIndex:(NSUInteger)index;
- (void)setSourceFeatureChannelOffset:(NSUInteger)offset atIndex:(NSUInteger)index;
- (NSUInteger)sourceFeatureChannelMaxCountAtIndex:(NSUInteger)index;
- (void)setSourceFeatureChannelMaxCount:(NSUInteger)count atIndex:(NSUInteger)index;
- (MPSImageEdgeMode)edgeModeAtIndex:(NSUInteger)index;
- (void)setEdgeMode:(MPSImageEdgeMode)edgeMode atIndex:(NSUInteger)index;
- (NSUInteger)kernelWidthAtIndex:(NSUInteger)index;
- (void)setKernelWidth:(NSUInteger)width atIndex:(NSUInteger)index;
- (NSUInteger)kernelHeightAtIndex:(NSUInteger)index;
- (void)setKernelHeight:(NSUInteger)height atIndex:(NSUInteger)index;
- (NSUInteger)strideInPixelsXatIndex:(NSUInteger)index;
- (void)setStrideInPixelsX:(NSUInteger)stride atIndex:(NSUInteger)index;
- (NSUInteger)strideInPixelsYatIndex:(NSUInteger)index;
- (void)setStrideInPixelsY:(NSUInteger)stride atIndex:(NSUInteger)index;
- (NSUInteger)dilationRateXatIndex:(NSUInteger)index;
- (void)setDilationRateX:(NSUInteger)dilationRate atIndex:(NSUInteger)index;
- (NSUInteger)dilationRateYatIndex:(NSUInteger)index;
- (void)setDilationRateY:(NSUInteger)dilationRate atIndex:(NSUInteger)index;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImage *> *)sourceImages destinationImage:(MPSImage *)destinationImage;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImageBatch *> *)sourceImages
    destinationImages:(MPSImageBatch *)destinationImages;
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImage *> *)sourceImages;
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImageBatch *> *)sourceImageBatches;
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImage *> *)sourceImages destinationState:(MPSState * _Nullable *)outState
    destinationStateIsTemporary:(BOOL)isTemporary;
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImageBatch *> *)sourceImageBatches
    destinationStates:(MPSStateBatch * _Nullable *)outState
    destinationStateIsTemporary:(BOOL)isTemporary;
- (BOOL)isResultStateReusedAcrossBatch;
- (BOOL)appendBatchBarrier;
- (MPSState * _Nullable)resultStateForSourceImages:(NSArray<MPSImage *> *)sourceImages
    sourceStates:(NSArray <MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage;
- (MPSStateBatch * _Nullable)resultStateBatchForSourceImages:(NSArray<MPSImageBatch *> *)sourceImages
    sourceStates:(NSArray<MPSStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch *)destinationImage;
- (MPSState * _Nullable)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray <MPSImage *> *)sourceImage
    sourceStates:(NSArray <MPSState *> * _Nullable)sourceStates
    destinationImage:(MPSImage *)destinationImage;
- (MPSStateBatch * _Nullable)temporaryResultStateBatchForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray <MPSImageBatch *> *)sourceImage
    sourceStates:(NSArray <MPSStateBatch *> * _Nullable)sourceStates
    destinationImage:(MPSImageBatch *)destinationImage;
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)sourceImages
    sourceStates:(NSArray<MPSState *> * _Nullable)sourceStates;

@end

NS_ASSUME_NONNULL_END
#endif
