// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MPSCommandBuffer: a Metal command buffer that MPS work is encoded into. It stands for the command
// buffer it wraps (every MTLCommandBuffer message goes to it) and can commit the work encoded so
// far and carry on in a fresh command buffer from the same queue.

#ifndef MPSCommandBuffer_h
#define MPSCommandBuffer_h

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSPredicate;

@protocol MPSHeapProvider <NSObject>
- (nullable id<MTLHeap>)newHeapWithDescriptor:(MTLHeapDescriptor *)descriptor;
@optional
- (void)retireHeap:(id<MTLHeap>)heap cacheDelay:(double)seconds;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSCommandBuffer : NSObject <MTLCommandBuffer> {
    id<MTLCommandBuffer> _commandBuffer;
    MPSPredicate *_predicate;
    id<MPSHeapProvider> _heapProvider;
}

@property (nonatomic, readonly, retain) id<MTLCommandBuffer> commandBuffer;
@property (nonatomic, readonly, retain) id<MTLCommandBuffer> rootCommandBuffer;

@property (nonatomic, retain, nullable) MPSPredicate *predicate;
@property (nonatomic, retain, nullable) id<MPSHeapProvider> heapProvider;

+ (instancetype)commandBufferWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;
+ (instancetype)commandBufferFromCommandQueue:(id<MTLCommandQueue>)commandQueue;
- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer NS_DESIGNATED_INITIALIZER;

- (void)commitAndContinue;
- (void)prefetchHeapForWorkloadSize:(size_t)size;

@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSPredicate : NSObject {
    id<MTLBuffer> _predicateBuffer;
    NSUInteger _predicateOffset;
}
@property (nonatomic, readonly, retain) id<MTLBuffer> predicateBuffer;
@property (nonatomic, readonly) NSUInteger predicateOffset;
+ (instancetype)predicateWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset;
- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
@end

NS_ASSUME_NONNULL_END

#endif // MPSCommandBuffer_h
