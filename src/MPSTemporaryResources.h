// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/Metal.h>

__attribute__((visibility("hidden"))) NSUInteger MPSCheckedMultiply(NSUInteger left, NSUInteger right);
__attribute__((visibility("hidden"))) NSUInteger MPSCheckedAdd(NSUInteger left, NSUInteger right);

#if __OBJC2__

@interface MPSTemporaryResource : NSObject
@property (nonatomic) NSUInteger readCount;
@property (nonatomic, readonly) id<MTLResource> resource;
- (void)checkCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;
@end

@protocol MPSHeapProvider;
// the storage record of one command buffer, moved on by commitAndContinue
@class MPSTemporaryCache;
__attribute__((visibility("hidden"))) MPSTemporaryCache *MPSTemporaryCacheForCommandBuffer(id<MTLCommandBuffer> commandBuffer);
// The command buffer holds the object until it completes, so the object outlives the caller's autorelease pool.
__attribute__((visibility("hidden"))) void MPSKeepUntilCompleted(id<MTLCommandBuffer> commandBuffer, id object);
__attribute__((visibility("hidden"))) void MPSContinueTemporaryResources(id<MTLCommandBuffer> old, id<MTLCommandBuffer> next);
__attribute__((visibility("hidden"))) id<MTLCommandBuffer> MPSActiveTemporaryCommandBuffer(MPSTemporaryCache *cache);
__attribute__((visibility("hidden"))) id<MPSHeapProvider> MPSGetHeapProvider(id<MTLCommandBuffer> commandBuffer);
__attribute__((visibility("hidden"))) void MPSSetHeapProvider(id<MTLCommandBuffer> commandBuffer, id<MPSHeapProvider> provider);
__attribute__((visibility("hidden"))) MPSTemporaryResource *MPSAcquireTemporaryTexture(id<MTLCommandBuffer> commandBuffer, MTLTextureDescriptor *descriptor);
__attribute__((visibility("hidden"))) MPSTemporaryResource *MPSAcquireTemporaryBuffer(id<MTLCommandBuffer> commandBuffer, NSUInteger length);
__attribute__((visibility("hidden"))) void MPSPrefetchTemporaryHeap(id<MTLCommandBuffer> commandBuffer, NSUInteger size);
__attribute__((visibility("hidden"))) id<MTLCommandBuffer> MPSPhysicalCommandBuffer(id<MTLCommandBuffer> commandBuffer);
__attribute__((visibility("hidden"))) NSUInteger MPSAdjustReadCount(NSUInteger count, NSInteger amount);
__attribute__((visibility("hidden"))) void MPSSynchronizeResource(id<MTLResource> resource, id<MTLCommandBuffer> commandBuffer);

#endif
