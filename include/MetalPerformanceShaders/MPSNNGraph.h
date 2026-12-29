// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNNGraph_h
#define MPSNNGraph_h

#import <MetalPerformanceShaders/MPSNNGraphNodes.h>
#import <MetalPerformanceShaders/MPSCommandBuffer.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^MPSNNGraphCompletionHandler)(MPSImage * _Nullable result,
    NSError * _Nullable error);

API_AVAILABLE(macos(10.13), ios(11.0), macCatalyst(13.0), tvos(11.0))
@interface MPSNNGraph : MPSKernel

- (nullable instancetype)initWithDevice:(id<MTLDevice>)device resultImage:(MPSNNImageNode *)resultImage
    resultImageIsNeeded:(BOOL)resultIsNeeded NS_DESIGNATED_INITIALIZER;
+ (nullable instancetype)graphWithDevice:(id<MTLDevice>)device resultImage:(MPSNNImageNode *)resultImage
    resultImageIsNeeded:(BOOL)resultIsNeeded;
- (nullable instancetype)initWithDevice:(id<MTLDevice>)device
    resultImages:(NSArray<MPSNNImageNode *> *)resultImages resultsAreNeeded:(BOOL * _Nullable)areResultsNeeded
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0));
+ (nullable instancetype)graphWithDevice:(id<MTLDevice>)device
    resultImages:(NSArray<MPSNNImageNode *> *)resultImages resultsAreNeeded:(BOOL * _Nullable)areResultsNeeded
    API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0));
- (nullable instancetype)initWithDevice:(id<MTLDevice>)device resultImage:(MPSNNImageNode *)resultImage
    API_DEPRECATED("Use the form with an explicit result requirement.", macos(10.13, 10.13.4), ios(11.0, 11.3), tvos(11.0, 11.3));
+ (nullable instancetype)graphWithDevice:(id<MTLDevice>)device resultImage:(MPSNNImageNode *)resultImage
    API_DEPRECATED("Use the form with an explicit result requirement.", macos(10.13, 10.13.4), ios(11.0, 11.3), tvos(11.0, 11.3));
- (nullable instancetype)initWithCoder:(NSCoder *)aDecoder device:(id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
@property (nonatomic, readonly, copy) NSArray<id<MPSHandle>> *sourceImageHandles;
@property (nonatomic, readonly, copy, nullable) NSArray<id<MPSHandle>> *sourceStateHandles;
@property (nonatomic, readonly, copy, nullable) NSArray<id<MPSHandle>> *intermediateImageHandles;
@property (nonatomic, readonly, copy, nullable) NSArray<id<MPSHandle>> *resultStateHandles;
@property (nonatomic, readonly, nullable) id<MPSHandle> resultHandle;
@property (nonatomic) BOOL outputStateIsTemporary;
@property (nonatomic, retain) id<MPSImageAllocator> destinationImageAllocator;
@property (nonatomic) MPSImageFeatureChannelFormat format;
@property (nonatomic, readonly) BOOL resultImageIsNeeded;
- (void)reloadFromDataSources;
- (MPSImage * _Nullable)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImage *> *)sourceImages sourceStates:(NSArray<MPSState *> * _Nullable)sourceStates
    intermediateImages:(NSMutableArray<MPSImage *> * _Nullable)intermediateImages
    destinationStates:(NSMutableArray<MPSState *> * _Nullable)destinationStates;
- (MPSImageBatch * _Nullable)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImageBatch *> *)sourceImages
    sourceStates:(NSArray<MPSStateBatch *> * _Nullable)sourceStates
    intermediateImages:(NSMutableArray<MPSImageBatch *> * _Nullable)intermediateImages
    destinationStates:(NSMutableArray<MPSStateBatch *> * _Nullable)destinationStates
    API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3));
- (MPSImage * _Nullable)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImage *> *)sourceImages;
- (MPSImageBatch * _Nullable)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(NSArray<MPSImageBatch *> *)sourceImages
    sourceStates:(NSArray<MPSStateBatch *> * _Nullable)sourceStates;
- (MPSImage *)executeAsyncWithSourceImages:(NSArray<MPSImage *> *)sourceImages
    completionHandler:(MPSNNGraphCompletionHandler)handler;
- (NSUInteger)readCountForSourceImageAtIndex:(NSUInteger)index
    API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1));
- (NSUInteger)readCountForSourceStateAtIndex:(NSUInteger)index
    API_AVAILABLE(macos(10.14.1), ios(12.1), macCatalyst(13.0), tvos(12.1));

@end

NS_ASSUME_NONNULL_END

#endif
