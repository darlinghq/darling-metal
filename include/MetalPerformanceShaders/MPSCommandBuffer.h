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

@interface MPSCommandBuffer : NSObject <MTLCommandBuffer> {
    id<MTLCommandBuffer> _commandBuffer;
    id<MTLCommandBuffer> _rootCommandBuffer;
}

@property (nonatomic, readonly, retain) id<MTLCommandBuffer> commandBuffer;
@property (nonatomic, readonly, retain) id<MTLCommandBuffer> rootCommandBuffer;

+ (instancetype)commandBufferFromCommandQueue:(id<MTLCommandQueue>)commandQueue;
- (instancetype)initWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;

- (void)commitAndContinue;
- (void)prefetchHeapForWorkloadSize:(size_t)size;

@end

NS_ASSUME_NONNULL_END

#endif // MPSCommandBuffer_h
